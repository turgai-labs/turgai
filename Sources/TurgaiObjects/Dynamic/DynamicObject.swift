import AttributedCalls
import DiscoverableActors
import Distributed
import DistributedCluster
import DoppelRuntime
import DurableWorkflows
import EventSourcing
import Foundation
import RunningActors
import ScopedEffect
import TurgaiCalls
import TurgaiTimers
import VirtualActors

import enum Mosaic.PieceEvent
import struct Mosaic.PiecePath
import enum Mosaic.Widget

/// An object that runs Swift a model wrote, its ``Script``, the way an Erlang process runs a
/// module: a name, the code it runs, and its own fields. Its code runs as a live instance of its
/// actor, on this actor: it handles one message at a time, and messages interleave only where one
/// waits on another object, as Swift actors do. To other objects and to models, it's an object
/// like any other: each message its code takes is one of its actions.
///
/// It's a virtual actor keyed by its ``ObjectIdentity``: whoever has a reference to it can always
/// reach it, and it starts on demand, on any node. Its code and what it holds are its own,
/// journaled, so it comes back after a restart as it was: a restart only restores, and makes
/// nothing. The objects it holds are its own too: a new version of a type's code reaches them
/// through it, as down a tree.
@EventSourced
@VirtualActor
public distributed actor DynamicObject: DiscoverableActor, AccessControlled {
    public typealias ActorSystem = ClusterSystem
    public typealias Dependency = Config
    public typealias Event = DynamicObjectEvent
    public typealias State = DynamicObjectState

    public var state = DynamicObjectState.unmade

    /// Every call it handles is an event: replayed from its latest snapshot, not its whole life.
    public let snapshotting: Snapshotting<DynamicObjectEvent, DynamicObjectState> = .every(
        numberOfEvents: 50,
        retention: .keepLast(2)
    )
    /// Which object it is, kept across restarts.
    private let own: ObjectIdentity
    /// The space it's in, whose every caller is: given, never kept in its state.
    private let home: SpaceAddress
    /// What reaches its space.
    private let spaceReference: StoredReference
    /// Its code: stopped, or running as an instance started from what's journaled. It stops when
    /// its code changes or a message fails, as an Erlang process restarts from its last state.
    private var process = Process.stopped(generation: 0)
    /// Its subscribers, to the events the code it runs announces: replaced with each new code, so
    /// subscribers find theirs ended, and subscribe again.
    /// Who's subscribed to its events, and whoever observes what it holds: one for its whole life,
    /// offering the events its code announces now.
    private let hub = _DiscoveryEventHub(events: [])
    /// What it follows: by the `@Subscribed` field holding each, the object it held and the task
    /// following it.
    private var followers: [String: Follower] = [:]
    /// The fields whose objects it follows now, subscribed. One it follows that isn't yet waits: to
    /// reach it, or for what it asked to read it.
    private var subscribed: Set<String> = []
    /// The fields whose objects it asked to read and wasn't allowed: it follows them no more,
    /// until a field holds another, or something it may read changes.
    private var denied: [String: ObjectReference] = [:]
    /// The calls its own work makes that wait on what they asked its space, each by its own id,
    /// with the request: each goes on as that request ends.
    private var waitingCalls: [UUID: (request: AccessRequestID, answer: CheckedContinuation<RequestEnd, Never>)] =
        [:]
    /// The fields whose objects ended, as removed: it follows them no more, until a field holds
    /// another.
    private var ended: [String: ObjectReference] = [:]

    /// The schedules its `Schedule` fields are due by, as they're kept durably now, by field.
    private var scheduled: [String: Schedule] = [:]
    /// The timers its `Timer` fields are due at, as they're kept durably now, by field.
    private var timed: [String: TurgaiTimers.Timer] = [:]
    /// What it shows as a page, as it was worked out after it last changed, and when: none until
    /// it's asked for since.
    private var rendering: (at: Date, worked: Task<PageRender, Never>)?
    /// What its buttons do on the layout it shows, as that was worked out, by each one's place:
    /// none until it's worked out, and none once it's let go of, or its code stopped.
    private var pressable: (version: Int, actions: [ScriptInstance.ActionKey: DoppelFunction])?
    /// How long what it shows as a page is kept without a change: what its code reads besides what it
    /// holds, such as the date, is read again after it.
    private static let renderKept: TimeInterval = 5 * 60
    /// Keeping its schedules as its fields say, one change after another.
    private var rescheduling: Task<Void, Never>?
    /// Its code as the checker read it, once for each code it runs.
    private var checked: CheckedScript?

    /// An object followed: the one the field held, and the task following it.
    private struct Follower: Sendable {
        let source: ObjectReference
        /// The methods its code had to handle events with, when it started following.
        let handlers: Set<String>
        let task: Task<Void, Never>
    }

    /// What it follows ends with it.
    deinit {
        for follower in followers.values { follower.task.cancel() }
    }

    /// An object's code, as it runs on this actor. Each start is a generation: a task belongs to
    /// the instance that started it, and is gone with it.
    private enum Process {
        case stopped(generation: Int)
        case running(ScriptInstance, generation: Int, tasks: [Int: Task<Void, Never>])

        var generation: Int {
            switch self {
            case .stopped(let generation), .running(_, let generation, _): generation
            }
        }
    }

    /// Which object it is, and the space it's in.
    public struct Config: Codable, Hashable, Sendable {
        /// What reaches its space, which it tells what changed of it, wherever and whenever it runs.
        public let spaceReference: StoredReference
        public let identity: ObjectIdentity
    }

    public init(actorSystem: ClusterSystem, dependency: Config) async throws {
        self.actorSystem = actorSystem
        self.own = dependency.identity
        self.home = try dependency.spaceReference.space(on: actorSystem)
        self.spaceReference = dependency.spaceReference
        do {
            try await actorSystem.journal.register(
                actor: self, with: Self.persistenceID(for: dependency.identity, in: home))
        } catch {
            // Whoever called it only hears that the call failed: why is said here.
            actorSystem.log.warning(
                "Object not started",
                metadata: ["space": "\(home)", "object": "\(dependency.identity)", "error": "\(error)"])
            throw error
        }
        rehub()
        refollow()
        // It's on this node now: its space knows where it is.
        do {
            try await $SpaceReference.resolve(id: try spaceReference.id(on: actorSystem), using: actorSystem)
                .joined(own, on: actorSystem.cluster.node)
        } catch {
            actorSystem.log.warning(
                "An object didn't join its space",
                metadata: ["space": "\(home)", "object": "\(own)", "error": "\(error)"])
        }
    }

    /// How an object that kept work running is brought back as a node starts: its kept work is its
    /// own, as a reminder is its actor's, so it's reached as itself, and its space says then what
    /// it may do.
    public static let recovery = RunningActors.Recovery.of(
        DynamicObject.self, dependency: Config.self, keptFor: Config.self
    ) { object, config, _ in
        let space = try config.spaceReference.space(on: object.actorSystem)
        try await Call.asWork(of: actorID(for: config.identity, in: space)) {
            try await object.recovered()
        }
    }

    /// The object `identity` of `space`, by its id: a reference that reaches it wherever and
    /// whenever it runs. Finding it isn't using it: each call is put to its space.
    public static func identified(
        by identity: ObjectIdentity,
        reachedBy spaceReference: StoredReference,
        on system: ClusterSystem
    ) async throws -> DynamicObject {
        try await system.virtualActors.getActor(
            identifiedBy: actorID(for: identity, in: try spaceReference.space(on: system)),
            dependency: Config(spaceReference: spaceReference, identity: identity))
    }

    /// Its virtual actor's id: its space's, then its identity there.
    public static func actorID(for identity: ObjectIdentity, in space: SpaceAddress) -> VirtualActorID {
        .owned(by: space, actorKind, identity.rawValue)
    }

    /// The actor the made object `identity` of `space` is, as calls reach it: the same across
    /// restarts.
    public static func callActor(for identity: ObjectIdentity, in space: SpaceAddress) -> CallActor {
        .virtual(actorID(for: identity, in: space))
    }

    /// Its id, as objects are known, and calls through it: its virtual actor's.
    private var objectID: ObjectID { .virtual(Self.actorID(for: own, in: home)) }

    private static let actorKind = "object"

    /// The space and identity of the made object a virtual actor id is: none for another kind of
    /// actor.
    private static func made(_ virtual: VirtualActorID) -> (space: SpaceAddress, identity: ObjectIdentity)? {
        guard let owned = virtual.owned, owned.kind == actorKind else { return nil }
        return (owned.space, ObjectIdentity(rawValue: owned.name))
    }

    /// The identity of the object a reference with `id` is to: `nil` for a reference to another
    /// kind of actor. A reference kept from before a restart, or made on another node, is another
    /// ID with the same identity.
    public static func identity(of id: ClusterSystem.ActorID) -> ObjectIdentity? {
        id.virtualActorID.flatMap(made)?.identity
    }

    /// The space of the made object a reference with `id` is to: `nil` for another kind of actor.
    public static func space(of id: ClusterSystem.ActorID) -> SpaceAddress? {
        id.virtualActorID.flatMap(made)?.space
    }

    /// The identity of the made object whose virtual actor is `id`: `nil` for another kind of actor.
    public static func identity(of id: VirtualActorID) -> ObjectIdentity? {
        made(id)?.identity
    }

    /// The identity of the made object `objectID` is, if it's one.
    static func identity(of objectID: ObjectID) -> ObjectIdentity? {
        guard case .virtual(let id) = objectID else { return nil }
        return made(id)?.identity
    }

    static func persistenceID(for identity: ObjectIdentity, in space: SpaceAddress) -> String {
        "turgai-object-\(space.name)/\(identity.rawValue)"
    }

    /// The object whose journal is `persistenceID`, and its space: none for another's journal.
    public static func object(persistedAs persistenceID: String) -> (space: SpaceAddress, identity: ObjectIdentity)? {
        let prefix = "turgai-object-"
        guard persistenceID.hasPrefix(prefix) else { return nil }
        let rest = persistenceID.dropFirst(prefix.count)
        guard let slash = rest.firstIndex(of: "/"), slash != rest.startIndex, rest.index(after: slash) != rest.endIndex
        else { return nil }
        return (
            SpaceAddress(String(rest[..<slash])), ObjectIdentity(rawValue: String(rest[rest.index(after: slash)...]))
        )
    }

    /// Which object this is: its own, kept across restarts, unlike its actor ID.
    public distributed var identity: ObjectIdentity { own }

    public func handleEvent(_ event: DynamicObjectEvent) {
        state = state.applying(event)
        // What it shows as a page is worked out again once its code or what it holds changed.
        switch event {
        case .handled, .set, .adopted, .removed:
            rendering = nil
            pressable = nil
        case .shared, .described, .failed, .announced: break
        }
        // Whoever observes what it holds is told it changed; removed, every subscription ends.
        // Replayed, there's no one subscribed yet.
        switch event {
        case .handled, .set, .adopted: hub.propertiesChanged()
        case .removed: hub.end(.actorEnded)
        case .shared, .described, .failed, .announced: break
        }
    }

    // MARK: Lifecycle

    /// The object with `id`, of the type whose actor is `type`, as code names it with `Type(id:)`:
    /// the one there is, a built-in one checked in under it, or one made now running its type's
    /// code. The same id is the same object, whoever names it; one of another type is refused.
    static func make(
        _ type: ObjectTypeName,
        id identity: ObjectIdentity,
        reachedBy spaceReference: StoredReference,
        on system: ClusterSystem
    ) async throws
        -> ActorReference
    {
        let object = try await identified(by: identity, reachedBy: spaceReference, on: system)
        // What it runs already, when it's made: none before it is. One that's gone stays gone: the
        // code naming it is told.
        let made: Script?
        do {
            made = try await object.source
        } catch DynamicObjectError.noCode {
            made = nil
        } catch DynamicObjectError.removed {
            throw CodeProblem("`\(identity)`, a `\(type)`, was removed: it isn't here any more.")
        }
        if let existing = made {
            guard existing.type == type.rawValue else {
                throw CodeProblem("`\(identity)` is a `\(existing.type)`, not a `\(type)`.")
            }
        } else if let builtIn = try await ObjectNames.object(
            named: identity.rawValue, in: try spaceReference.space(on: system), using: system)
        {
            // A built-in object, the one of its kind, is reached as it checked in.
            guard builtIn.description.type == type.rawValue else {
                throw CodeProblem("`\(identity)` is a `\(builtIn.description.type)`, not a `\(type)`.")
            }
            return try ActorReference(builtIn.object)
        } else {
            let declared = try await DynamicObjects.of(reachedBy: spaceReference, on: system).type(
                declaring: type)
            try await object.adopt(declared.id, code: declared.code)
        }
        return try ActorReference(object)
    }

    /// Runs `code` of the type `type` from its next message on, once it isn't handling one: the
    /// way a new module reaches an Erlang process. What it holds stays its own; data new to it
    /// starts as the code has it, and the objects its `init()` makes there are made now.
    distributed func adopt(_ type: BehaviorID, code: Script) async throws {
        let held = try state.held
        let chain = try caller()
        var starts = try await ScriptInstance.starts(code, as: own)
        // What its code makes as it starts is made by a call from it, so it holds what it makes.
        for (field, value) in starts where held[field] == nil {
            starts[field] = try await Self.making(value, reachedBy: spaceReference, on: actorSystem)
        }
        try await emit(event: try state.adopting(type, code, starts: starts, by: chain))
        stop()
        rehub()
        refollow()
    }

    /// The new version `code` of the type `type`: it runs it, if it's of that type, and passes it
    /// on to the objects it holds, which pass it on to theirs. `reached` are the objects it has
    /// reached already, so objects holding each other each take it once.
    distributed func typeChanged(_ type: BehaviorID, code: Script, reached: Set<ObjectIdentity>) async throws -> Set<
        ObjectIdentity
    > {
        var reached = reached
        guard reached.insert(own).inserted, case .live(let live) = state else { return reached }
        if live.type == type { try await adopt(type, code: code) }
        // It passes the code on to what it holds itself: only it may change what its code made.
        _ = try caller()
        for value in try state.live.fields.values {
            for held in ObjectReference.all(in: value) {
                guard case .actor(let reference, _) = held,
                    let identity = Self.identity(of: try reference.actorID(using: actorSystem)),
                    !reached.contains(identity)
                else { continue }
                let object = try Self.resolve(id: try reference.actorID(using: actorSystem), using: actorSystem)
                reached = try await object.typeChanged(type, code: code, reached: reached)
            }
        }
        return reached
    }

    /// Gives it its name and what it was made for, once: what an object made by name has.
    distributed func describe(name: String, description: String?) async throws {
        try await emit(event: try state.live.describing(name: name, description: description, by: try caller()))
    }

    /// Sets values of its own data, for it alone: other objects of its type keep theirs.
    public distributed func set(values: [String: JSONValue]) async throws {
        try await emit(event: try state.live.setting(values, by: try caller()))
        stop()
        refollow()
    }

    /// Starts it if it isn't running: being called is what starts a virtual actor, and starting
    /// follows what it subscribes to again.
    distributed func start() {}

    /// Brought back after a restart, as it was running: started again, so it follows again, and
    /// its code's tasks run.
    public distributed func recovered() async throws {
        _ = try await running()
    }

    /// It stops once nothing of its own runs, it follows nothing, and nothing's subscribed to it: a
    /// message starts it again.
    public func shouldDeactivate() async -> Bool {
        guard followers.isEmpty, hub.isEmpty, waitingCalls.isEmpty else { return false }
        if case .running(_, _, let tasks) = process, !tasks.isEmpty { return false }
        return true
    }

    /// Ends the object for good: it answers nothing from now on, and the next idle sweep stops
    /// it, which takes it out of the catalog.
    distributed func remove() async throws {
        try await emit(event: try state.removing(by: try caller()))
        stop()
        rehub()
        refollow()
        // Its schedules and timers end with it: every one kept for it, whatever its fields hold now
        // and whether or not this activation kept them.
        if workflows != nil {
            let keeper = TimerKeeper(on: actorSystem)
            let virtual = Self.actorID(for: own, in: home)
            let kept = try await keeper.schedules(of: virtual) + keeper.timers(of: virtual)
            for one in kept { try await keeper.cancel(one.firing.id) }
            if !kept.isEmpty { await tellTasksChanged() }
        }
    }

    /// Its `property`'s schedule or timer is due: its code's `on<Property>Fired(at:)` handles it as
    /// its own doing, as an event it follows is handled.
    distributed func fired(_ property: String) async throws {
        let handler = Schedule.handler(for: property)
        let at = JSONValue.string(Date.now.ISO8601Format())
        let origin = Origin.event(Delivery(message: handler, arguments: ["at": at], at: Date()), from: property)
        _ = try await asItsOwn {
            try await delivering(handler, [at], origin: origin)
        }
    }

    /// Its stable reference: the one to know it by.
    public distributed var stableReference: DynamicObject {
        get async throws { try await reference() }
    }

    /// Its own reference, which keeps reaching it after it restarts: what it passes on as `self`.
    private func reference() async throws -> DynamicObject {
        try await Self.identified(by: own, reachedBy: spaceReference, on: actorSystem)
    }

    /// `value` with each object its code's `init()` makes, not made yet, made now.
    private static func making(
        _ value: JSONValue, reachedBy spaceReference: StoredReference, on system: ClusterSystem
    ) async throws -> JSONValue {
        if case .unmade(let type, let id)? = ObjectReference(value) {
            return try ObjectReference.actor(
                try await make(type, id: id, reachedBy: spaceReference, on: system), type: type.rawValue
            ).json
        }
        switch value {
        case .object(let members):
            var made: [String: JSONValue] = [:]
            for (key, member) in members { made[key] = try await making(member, reachedBy: spaceReference, on: system) }
            return .object(made)
        case .array(let items):
            var made: [JSONValue] = []
            for item in items { made.append(try await making(item, reachedBy: spaceReference, on: system)) }
            return .array(made)
        default:
            return value
        }
    }

    // MARK: DiscoverableActor
    //
    // Every requirement is implemented `async`: a sync implementation can be bypassed by the
    // library's async `invoke` overloads (https://github.com/swiftlang/swift/issues/92795).

    /// Its code, for changing it.
    public distributed var source: Script {
        get throws { try state.live.code }
    }

    /// The type it runs.
    public distributed var type: BehaviorID {
        get throws { try state.live.type }
    }

    /// The conversation it was made in, when it was made in one.
    public distributed var madeIn: ConversationAddress? {
        get throws { try state.live.madeIn }
    }

    /// Who may read it and who may write it.
    public distributed var access: Access {
        get throws { try state.live.access }
    }

    /// Gives `audience` `level` of access, or takes all of it away: only a call on behalf of
    /// someone who may write it does.
    public distributed func share(with audience: Audience, _ level: AccessLevel?) async throws {
        try await emit(event: try state.live.sharing(with: audience, level, by: try caller()))
        // Who it's listed to follows who may read it.
        try await DynamicObjects.of(reachedBy: spaceReference, on: actorSystem).accessChanged(own)
        // An object it's shared with is told it's allowed, and follows it if it couldn't before.
        if level != nil, case .actor(.virtual(let id)) = audience {
            // Only one that asks for itself is told: what isn't a party asks for nothing.
            do {
                await Self.allowed(try Party(id), reachedBy: spaceReference, on: actorSystem)
            } catch {
                actorSystem.log.debug("Shared with what asks for nothing", metadata: ["audience": "\(id)"])
            }
        }
    }

    // MARK: Who may call it

    /// Who may read it and who may write it, for a call through `chain`: one not made yet is the
    /// caller's to make.
    public distributed func access(for chain: CallChain) -> Access {
        state.access(for: chain)
    }

    /// The call it's handling: every call is on someone's behalf.
    private func caller() throws -> Reached {
        try Reached.current(at: objectID.callActor)
    }

    /// What it's called, when it was made by name.
    public distributed var name: String? {
        get throws { try state.live.name }
    }

    /// Whether its code is working, and why not when it isn't.
    public distributed var health: Health {
        get throws { try state.live.health }
    }

    /// The fields it holds objects in that it should follow but doesn't, as it may not read them.
    public distributed var notFollowing: [NotFollowing] {
        (followers.keys.filter { !subscribed.contains($0) }.map { NotFollowing(field: $0, why: .waiting) }
            + denied.keys.map { NotFollowing(field: $0, why: .notAllowed) })
            .sorted { $0.field < $1.field }
    }

    /// What happened to it lately, newest first.
    public distributed var recent: [Happening] {
        get throws { try state.live.recent }
    }

    /// What it shows of itself, for a person to read: what it is, what it holds now, what it
    /// takes, publishes and announces, and its Swift; while it's failing, why, with its Swift. An
    /// object its code made, which it holds, is shown with what that holds; any other, by its name.
    public distributed var card: Card {
        get async throws {
            let object = try state.live
            let description = try checked(object.code).spec(description: object.description, holding: object.fields)
            if case .failing(let failure) = object.health {
                return try Card(description, values: [:], failure: failure, code: object.code.code)
            }
            var values: [String: JSONValue] = [:]
            for name in description.properties.keys {
                if let value = object.fields[name] { values[name] = try await shown(value) }
            }
            return try Card(description, values: values, code: object.code.code)
        }
    }

    /// `value` as its card shows it: each object in it by its name, or, one its code made, with what
    /// that holds.
    private func shown(_ value: JSONValue) async throws -> JSONValue {
        if let reference = ObjectReference(value) {
            switch reference {
            case .named(let name, _):
                return .string(name)
            case .actor(let actor, _):
                let object = try actor.resolve(using: actorSystem)
                guard let virtual = object.id.virtualActorID else { return value }
                // One made by code is its holder's: shown as what it is and holds.
                if Self.identity(of: object.id) != nil,
                    try await DynamicObjects.of(reachedBy: spaceReference, on: actorSystem).identity(
                        of: object.id) == nil
                {
                    return .string(try await Card.inside(object))
                }
                return .string(ObjectID.virtual(virtual).description)
            case .itself, .unmade:
                return value
            }
        }
        switch value {
        case .array(let elements):
            var shown: [JSONValue] = []
            for element in elements { shown.append(try await self.shown(element)) }
            return .array(shown)
        case .object(let members):
            var shown: [String: JSONValue] = [:]
            for (key, member) in members { shown[key] = try await self.shown(member) }
            return .object(shown)
        default:
            return value
        }
    }

    public distributed func describe() async throws -> ObjectDescription {
        let object = try state.live
        return try checked(object.code).spec(description: object.description, holding: object.fields)
    }

    static func schema(of value: JSONValue) -> [String: JSONValue] {
        if ObjectReference(value) != nil { return ["x-actor-reference": true] }
        switch value {
        case .array: return ["type": "array"]
        case .string: return ["type": "string"]
        case .bool: return ["type": "boolean"]
        case .integer, .unsignedInteger: return ["type": "integer"]
        case .number: return ["type": "number"]
        case .object: return ["type": "object"]
        case .null: return [:]
        }
    }

    /// What it shows as a page: worked out once after each change of its code or of what it holds,
    /// as it's first asked for, then the same for everyone who asks until it changes again, or for
    /// five minutes at most. Those asking while it's worked out wait for it. None when it doesn't
    /// conform to `Page`.
    public distributed func page() async throws -> PageRender {
        guard try await describe().conforms.contains(Page.name) else { return .notAPage }
        if let rendering, Date.now.timeIntervalSince(rendering.at) < Self.renderKept {
            return await rendering.worked.value
        }
        pressable = nil
        let worked = Task { await render() }
        rendering = (Date.now, worked)
        return await worked.value
    }

    /// What it shows as a page now, run as its code says: its layout, a widget that can be drawn,
    /// and its preview, when it gives one that can be; or why it can't be shown, said once here.
    private func render() async -> PageRender {
        let started = ContinuousClock.now
        defer {
            let took = ContinuousClock.now - started
            actorSystem.log.info(
                "Page rendered",
                metadata: [
                    "space": "\(home)", "object": "\(own)",
                    "milliseconds":
                        "\(took.components.seconds * 1000 + took.components.attoseconds / 1_000_000_000_000_000)",
                ])
        }
        do {
            let instance = try await running()
            let showing = try await instance.showing("layout")
            let layout: Layout = try showing.shown.decode()
            _ = try Widget(layout)
            var preview: Preview?
            if try await describe().conforms.contains(Previewed.name) {
                // A preview that doesn't show leaves the page as it is, shown without one.
                do {
                    // A preview is looked at, not used: it has nothing to press.
                    let previewed = try await instance.showing("preview").shown.decode(Preview.self)
                    _ = try Widget(previewed.layout)
                    preview = previewed
                } catch {
                    actorSystem.log.warning(
                        "A page's preview not shown",
                        metadata: ["space": "\(home)", "object": "\(own)", "error": "\(error)"])
                }
            }
            let version = try Page.version(of: layout)
            pressable = (version, showing.actions)
            return .shown(LayoutShown(layout: layout, version: version), preview: preview)
        } catch {
            actorSystem.log.warning(
                "Page not shown", metadata: ["space": "\(home)", "object": "\(own)", "error": "\(error)"])
            return .failed(String(describing: error))
        }
    }

    /// Its property `name` as Swift reads it: what a stored one holds, or what a computed one's
    /// getter gives, run as its code says.
    public distributed func read(property name: String) async throws -> JSONValue {
        if let value = try state.live.fields[name] { return value }
        return try await running().read(name)
    }

    /// Following one that isn't made yet, or was removed, says so: what it announces is its code's.
    public distributed func _subscribe(_ subscriber: UUID, to event: String) async throws {
        _ = try state.live
        try hub.subscribe(subscriber, to: event)
    }

    public distributed func _nextEvent(for subscriber: UUID) async throws -> _EventDelivery {
        await hub.next(for: subscriber)
    }

    public distributed func _unsubscribe(_ subscriber: UUID) async throws {
        hub.unsubscribe(subscriber)
    }

    /// Offers the events its code announces now, after its code changed: whoever subscribed to one
    /// it still announces goes on. One that isn't living offers nothing more; removed, its
    /// subscriptions ended as it was.
    private func rehub() {
        guard case .live(let object) = state else { return }
        do {
            hub.offer(Set(try shape(of: object.code).events.map(\.name)))
        } catch {
            actorSystem.log.warning(
                "An object's events weren't read from its code", metadata: ["object": "\(own)", "error": "\(error)"])
            hub.offer([])
        }
    }

    // MARK: Messages

    /// Handles a message the way its code says: its method runs on its instance, what it holds
    /// that changed is journaled, and its reply comes back.
    @discardableResult
    public distributed func invoke(_ action: String, arguments: JSONValue, through type: String?) async throws
        -> JSONValue
    {
        try await respond(action, arguments: arguments, through: type).reply
    }

    /// Handles a message as ``invoke(_:arguments:)`` does, with what its code printed, in the chain
    /// of calls it came through. A message that fails is journaled with why, and stops its code,
    /// to start again from what's journaled.
    /// It runs only as its type: a call made through another type isn't for it. One made through a
    /// protocol, `any Shop.RefundManager`, is for any object taking the message.
    public distributed func respond(
        _ action: String, arguments: JSONValue, through type: String? = nil
    ) async throws -> ObjectReply {
        let code = try state.live.code
        if let type, !type.hasPrefix("any "), type != code.type {
            throw DynamicObjectError.notA(type, isA: code.type)
        }
        return try await handling(
            action, arguments: arguments, origin: .message(Delivery(message: action, arguments: arguments, at: Date())))
    }

    /// `event`, done to the piece at `path` of the layout it shows by whoever has it open: what its
    /// code said happens runs, as a message does, given what was typed, switched or chosen, its
    /// changes journaled and its events announced. Not taken once that layout is replaced,
    /// `version` no longer the one shown, since the piece may be gone or do something else; nor
    /// when the piece has nothing for that event.
    /// - Returns: Whether it was taken.
    public distributed func act(_ event: PieceEvent, at path: PiecePath, on version: Int) async throws -> Bool {
        guard case .shown(let shown, _) = try await page(), shown.version == version,
            let (place, piece) = try shown.layout.piece(at: path), let pressable, pressable.version == version,
            let use = Self.use(of: piece, by: event),
            let action = pressable.actions[ScriptInstance.ActionKey(place: place, name: use.handler)]
        else { return false }
        _ = try await handling(use.origin) { try await $0.run(action, with: use.arguments) }
        return true
    }

    /// What `event` calls of `piece`'s: its handler, given what it's given, and what it's journaled
    /// as. None for an event that isn't the piece's own, as a press of a field.
    private static func use(of piece: Widget, by event: PieceEvent) -> (
        handler: String, arguments: [Portable], origin: Origin
    )? {
        let now = Date()
        switch (piece, event) {
        case (.button(let button), .pressed):
            return ("action", [], .pressed(button: button.label.rawValue, at: now))
        case (.textField(let field), .editing(let text)):
            return ("onEditing", [.string(text)], .used(piece: field.id.rawValue, how: "editing", at: now))
        case (.textField(let field), .submitted(let text)):
            return ("onSubmit", [.string(text)], .used(piece: field.id.rawValue, how: "submitted", at: now))
        case (.toggle(let toggle), .switched(let on)):
            return (
                "onChange", [.bool(on)],
                .used(piece: toggle.id.rawValue, how: on ? "switched on" : "switched off", at: now)
            )
        case (.choice(let choice), .chose(let option)) where choice.options.contains(where: { $0.id == option }):
            return (
                "onChange", [.string(option.rawValue)],
                .used(piece: choice.id.rawValue, how: "chose \(option.rawValue)", at: now)
            )
        case (.dateField(let field), .dated(let date)):
            return (
                "onChange", [.string(date.description)],
                .used(piece: field.id.rawValue, how: "chose \(date.description)", at: now)
            )
        default:
            return nil
        }
    }

    /// Handles `action` with `arguments`, run by `origin`: a message, or an event of an object it
    /// follows.
    private func handling(_ action: String, arguments: JSONValue, origin: Origin) async throws
        -> ObjectReply
    {
        try state.live.taking(action)
        return try await handling(origin) { try await $0.handle(action, arguments: arguments) }
    }

    /// Has `handler` handle `values`, as `origin`, what came to it, gives them: called by the
    /// runtime, as its own, whether or not its code lets anyone else call it.
    private func delivering(_ handler: String, _ values: [JSONValue], origin: Origin) async throws -> ObjectReply {
        try state.live.taking(handler)
        return try await handling(origin) { try await $0.deliver(handler, values) }
    }

    /// Handles what `origin` ran, as `work` does it on its instance. What it changed is journaled,
    /// then what it announced, which its subscribers get.
    private func handling(_ origin: Origin, _ work: (ScriptInstance) async throws -> ObjectReply) async throws
        -> ObjectReply
    {
        let instance: ScriptInstance
        let reply: ObjectReply
        let after: [String: JSONValue]
        do {
            instance = try await running()
            // Its code handles the message with what the call it came in may do.
            _ = try caller()
            reply = try await work(instance)
            after = try await instance.fields()
            // A schedule it holds is one that can be due: one that can't is its code's problem.
            _ = try schedules(in: after)
        } catch let refusal as EffectDenied {
            // Its scope didn't allow what its code needed: that isn't the code failing. What the
            // message did is undone, as for any message that doesn't finish.
            stop()
            throw refusal
        } catch let refusal as NotAllowed where refusal.pending != nil {
            // What it used may not be used yet, while whoever decides is asked: undone, as above,
            // for whoever's work it is to wait.
            stop()
            throw refusal
        } catch {
            stop()
            try await emit(event: .failed(origin, problem: String(describing: error)))
            throw error
        }
        let changed = try state.live.handling(origin, holding: after)
        if let changed { try await emit(event: changed) }
        try await announce(reply.announced)
        refollow()
        return ObjectReply(
            reply: try Self.replacingSelf(in: reply.reply, with: try await me(), as: try state.live.code.type),
            printed: reply.printed,
            announced: reply.announced)
    }

    /// Journals each event it announced, then hands it to its subscribers.
    private func announce(_ announcements: [Announcement]) async throws {
        for announcement in announcements {
            try await emit(event: .announced(announcement))
            hub.announce(announcement.values, named: announcement.event)
        }
    }

    // MARK: Its code

    /// Its instance, started from what's journaled if it isn't running. Calling another object
    /// from its code is calling that object, whose reply the call returns.
    private func running() async throws -> ScriptInstance {
        if case .running(let instance, _, _) = process { return instance }
        let object = try state.live
        let code = object.code
        let me = try await me()
        // What its own work calls, it waits on while whoever decides is asked.
        let itself = try Party(Self.actorID(for: own, in: home))
        let waits = waits
        let identity = own
        let system = actorSystem
        let space = home
        let spaceReference = spaceReference
        let generation = process.generation + 1
        let starting = ContinuousClock.now
        defer {
            let took = ContinuousClock.now - starting
            system.log.info(
                "Object started",
                metadata: [
                    "space": "\(space)", "object": "\(own)",
                    "milliseconds":
                        "\(took.components.seconds * 1000 + took.components.attoseconds / 1_000_000_000_000_000)",
                ])
        }
        let started = try await ScriptInstance.start(
            code, as: own, holding: object.fields,
            reaches: { recipient, request in
                try await Self.logged("\(recipient) \(Self.written(request))", of: identity, on: system) {
                    try await Self.untilAllowed(by: itself, waiting: waits) {
                        try await Self.reaching(
                            recipient, request, me: me, selfType: code.type, reachedBy: spaceReference, using: system)
                    }
                }
            },
            // An object its code names by id is the one with that id.
            makes: { type, id in
                .actor(
                    try await DynamicObject.make(type, id: id, reachedBy: spaceReference, on: system),
                    type: type.rawValue)
            },
            // A tool's function, run here, in the chain of the call its code is handling.
            tools: { function, input in
                try await Self.logged("\(function)", of: identity, on: system) {
                    try await Self.untilAllowed(by: itself, waiting: waits) {
                        try await system.toolsAPI.call(function, with: input, on: system)
                    }
                }
            },
            schedules: { [self] id in Task { await self.whenLocal { $0.startTask(id, of: generation) } } },
            cancels: { [self] id in Task { await self.whenLocal { $0.cancelTask(id, of: generation) } } })
        // Another message may have started it while this one waited.
        if case .running(let instance, _, _) = process { return instance }
        process = .running(started, generation: generation, tasks: [:])
        return started
    }

    /// What its code reaches of `recipient`: a call's reply, or what it publishes.
    private static func reaching(
        _ recipient: ObjectReference, _ request: ScriptInstance.ObjectRequest, me: ActorReference, selfType: String,
        reachedBy spaceReference: StoredReference, using system: ClusterSystem
    ) async throws -> JSONValue {
        let callee = try await Self.recipient(recipient, me: me, reachedBy: spaceReference, using: system)
        switch (request, callee) {
        case (.call(let message, let arguments, let type), .made(let callee)):
            return try await callee.respond(
                message, arguments: try Self.replacingSelf(in: arguments, with: me, as: selfType),
                through: type
            ).reply
        case (.call(let message, let arguments, let type), .other(let callee)):
            return try await callee.invoke(
                message, arguments: try Self.replacingSelf(in: arguments, with: me, as: selfType),
                through: type)
        // What a built-in object publishes; an object made here only answers messages.
        case (.read(let name), .other(let callee)):
            return try await callee.read(property: name)
        case (.read(let name), .made(let callee)):
            return try await callee.read(property: name)
        }
    }

    /// Stops its code: the next message starts it again from what's journaled, and the tasks it
    /// started are gone with it.
    private func stop() {
        if case .running(_, _, let tasks) = process {
            for task in tasks.values { task.cancel() }
        }
        // What its stopped code waited for, it waits for no more.
        for id in waitingCalls.keys { resume(id, with: .refused) }
        process = .stopped(generation: process.generation)
        // What it showed was worked out by the code that stopped, whose buttons do nothing now.
        rendering = nil
        pressable = nil
    }

    /// Starts the task its code started as `id`, kept going by its node: it comes back with the
    /// object after a restart. What it changes is journaled; when it fails, that's journaled, and
    /// its code stops.
    private func startTask(_ id: Int, of generation: Int) {
        guard case .running(let instance, generation, var tasks) = process else { return }
        let config = Config(spaceReference: spaceReference, identity: own)
        tasks[id] = actorSystem.runningActors.keep(
            DynamicObject.self, id: Self.actorID(for: own, in: home), dependency: config, for: config
        ) { [weak self] in
            await self?.whenLocal { await $0.runTask(id, of: generation) }
        }
        process = .running(instance, generation: generation, tasks: tasks)
    }

    /// The task its code started as `id`, run on this actor, as its own doing: none once its code
    /// stopped or changed.
    private func runTask(_ id: Int, of generation: Int) async {
        guard case .running(let instance, generation, _) = process else { return }
        let origin = Origin.task(at: Date())
        do {
            // A task's starter doesn't wait on it: its calls start a chain of their own, the
            // object's own work, which may what its space says now.
            // What it needs that isn't allowed, whoever decides refuses, and asks who may allow it.
            let announced = try await asItsOwn { try await instance.runTask(id) }
            let after = try await instance.fields()
            taskEnded(id, of: generation)
            let changed = try state.live.handling(origin, holding: after)
            if let changed { try await emit(event: changed) }
            try await announce(announced)
            refollow()
        } catch is EffectDenied {
            // Not its code failing: what the task did is undone.
            taskEnded(id, of: generation)
            guard case .running(_, generation, _) = process else { return }
            stop()
        } catch {
            taskEnded(id, of: generation)
            guard case .running(_, generation, _) = process else { return }
            stop()
            do {
                try await emit(event: .failed(origin, problem: String(describing: error)))
            } catch let journaling {
                actorSystem.log.error(
                    "A dynamic object's failure wasn't kept",
                    metadata: ["object": "\(own)", "failure": "\(error)", "error": "\(journaling)"])
            }
        }
    }

    private func cancelTask(_ id: Int, of generation: Int) {
        guard case .running(_, generation, let tasks) = process else { return }
        tasks[id]?.cancel()
    }

    private func taskEnded(_ id: Int, of generation: Int) {
        guard case .running(let instance, generation, var tasks) = process else { return }
        tasks[id] = nil
        process = .running(instance, generation: generation, tasks: tasks)
    }

    // MARK: Following

    /// Follows the objects its `@Subscribed` fields hold now, each in a task of its own, kept going
    /// by its node: a field holding another object than before follows that one instead; one
    /// that's gone, or a removed object, follows nothing. After a restart, its node brings it
    /// back, and it follows again.
    private func refollow() {
        rescheduleSoon()
        guard case .live(let object) = state, let shape = try? shape(of: object.code) else {
            for follower in followers.values { follower.task.cancel() }
            // What a follow not yet subscribed may wait for, it no longer needs.
            withdraw(followers.filter { !subscribed.contains($0.key) }.map(\.value.source))
            followers = [:]
            subscribed = []
            denied = [:]
            ended = [:]
            return
        }
        var wanted: [String: ObjectReference] = [:]
        for field in shape.subscriptions {
            if let held = object.fields[field].flatMap(ObjectReference.init) { wanted[field] = held }
        }
        // A field holding another object than the one it wasn't allowed, or that ended, is
        // followed again.
        denied = denied.filter { wanted[$0.key] == $0.value }
        ended = ended.filter { wanted[$0.key] == $0.value }
        let handlers = shape.handlers
        let config = Config(spaceReference: spaceReference, identity: own)
        for (field, follower) in followers where wanted[field] != follower.source || follower.handlers != handlers {
            follower.task.cancel()
            // What it waited for to follow an object it no longer holds, it no longer needs.
            if wanted[field] != follower.source, !subscribed.contains(field) { withdraw([follower.source]) }
            followers[field] = nil
            subscribed.remove(field)
        }
        for (field, source) in wanted
        where followers[field] == nil && ended[field] != source && denied[field] != source {
            followers[field] = Follower(
                source: source, handlers: handlers,
                task: actorSystem.runningActors.keep(
                    DynamicObject.self, id: Self.actorID(for: own, in: home), dependency: config, for: config
                ) { [weak self] in
                    await self?.whenLocal { await $0.follow(field, holding: source, handlers: handlers) }
                })
        }
    }

    /// Follows the object `field` holds until that ends. One it may not read yet, it waits on
    /// what it asked to, as any call of its own does; refused, it follows it no more until
    /// something it may read changes. One that no longer offers an event it followed, it follows
    /// again for what it offers now; one that ended, as removed, it follows no more.
    private func follow(_ field: String, holding source: ObjectReference, handlers: Set<String>) async {
        // Following is its own doing, as its tasks are.
        let end: SubscriptionEnd?
        do {
            // What it asks to follow, it waits on as any call of its own does.
            let itself = try Party(Self.actorID(for: own, in: home))
            end = try await asItsOwn {
                try await Self.untilAllowed(by: itself, waiting: waits) {
                    try await following(field, holding: source, handlers: handlers)
                }
            }
        } catch is NotAllowed {
            // Not allowed: it follows no more, until something changes. Unless what it waited
            // for is gone.
            if await isGone(source) {
                end = .actorEnded
            } else {
                end = nil
                if !Task.isCancelled, followers[field]?.source == source {
                    denied[field] = source
                    actorSystem.log.notice(
                        "A dynamic object may not read what it follows",
                        metadata: ["object": "\(own)", "field": "\(field)"])
                }
            }
        } catch DynamicObjectError.removed {
            end = .actorEnded
        } catch {
            end = nil
            if !Task.isCancelled {
                actorSystem.log.warning(
                    "A dynamic object couldn't follow what it holds",
                    metadata: ["object": "\(own)", "field": "\(field)", "error": "\(error)"])
            }
        }
        guard !Task.isCancelled, followers[field]?.source == source else { return }
        followers[field] = nil
        subscribed.remove(field)
        switch end {
        case .notOffered?:
            refollow()
        case .actorEnded?:
            ended[field] = source
        case .unsubscribed?, .replaced?, .notSubscribed?, nil:
            break
        }
    }

    /// Subscribes to the events of the object `field` holds that its code has a method for, named
    /// like each, under ids of its own for each, and delivers each until one of them ends: why
    /// it ended, as the object said. Subscribing again, as after it slept, replaces what was left.
    private func following(_ field: String, holding reference: ObjectReference, handlers: Set<String>) async throws
        -> SubscriptionEnd?
    {
        _ = try state.live
        let source = try await Self.discoverable(
            reference, me: try await me(), reachedBy: spaceReference, using: actorSystem)
        let events = try await source.describe().events.keys.filter { handlers.contains(Self.handler(for: $0)) }
        guard !events.isEmpty else { return nil }
        var subscriptions: [(event: String, announcements: Announcements<JSONValue>)] = []
        for event in events {
            subscriptions.append(
                (
                    event,
                    try await source.subscribe(
                        toEventNamed: event, as: Self.subscriberID(own.rawValue, field, event))
                ))
        }
        subscribed.insert(field)
        let end = await withTaskGroup(of: SubscriptionEnd?.self) { group in
            for (event, announcements) in subscriptions {
                group.addTask {
                    do {
                        for try await values in announcements { await self.deliver(event, values: values, from: field) }
                    } catch {
                        self.actorSystem.log.info(
                            "A dynamic object's subscription failed",
                            metadata: ["event": "\(event)", "error": "\(error)"])
                    }
                    return announcements.end
                }
            }
            // One ending ends them all, to follow again together, or not at all.
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        for subscription in subscriptions { await subscription.announcements.cancel() }
        return end
    }

    /// The id an object subscribes to an event of what one of its fields holds by: the same each
    /// time, so subscribing again replaces what it left.
    static func subscriberID(_ parts: String...) -> UUID {
        // FNV-1a, twice, over the parts: an id, not a secret.
        var high: UInt64 = 0xcbf2_9ce4_8422_2325
        var low: UInt64 = 0x8422_2325_cbf2_9ce4
        for byte in parts.joined(separator: "\u{1F}").utf8 {
            high = (high ^ UInt64(byte)) &* 0x100_0000_01b3
            low = (low ^ UInt64(byte)) &* 0x100_0000_01b3 &+ 1
        }
        func bytes(_ value: UInt64) -> [UInt8] { (0..<8).map { UInt8(truncatingIfNeeded: value >> (56 - 8 * $0)) } }
        let b = bytes(high) + bytes(low)
        return UUID(
            uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15])
        )
    }

    /// An event of an object it follows, handled by its method named like it, given the event's
    /// value, as any message is: journaled, with what failed if it did.
    private func deliver(_ event: String, values: JSONValue, from field: String) async {
        let handler = Self.handler(for: event)
        let arguments: JSONValue = ["_0": values]
        let origin = Origin.event(Delivery(message: handler, arguments: arguments, at: Date()), from: field)
        // An event it follows is its own work, as a task is; journaled as it failed, if it did.
        do {
            _ = try await asItsOwn { try await delivering(handler, [values], origin: origin) }
        } catch {
            actorSystem.log.warning(
                "An event a dynamic object follows wasn't handled",
                metadata: ["object": "\(own)", "event": "\(event)", "error": "\(error)"])
        }
    }

    /// Something it may read changed, as an object is shared with it: what it wasn't allowed to
    /// follow, it asks again.
    distributed func allowed() {
        denied = [:]
        refollow()
    }

    /// What it asked its space as `request` ended, as `ended` says: every call of its own waiting
    /// on it goes on so.
    /// - Returns: Whether calls waited on it.
    distributed func answered(_ request: AccessRequestID, _ ended: RequestEnd) -> Bool {
        let waiting = waitingCalls.filter { $0.value.request == request }.map(\.key)
        for id in waiting { resume(id, with: ended) }
        return !waiting.isEmpty
    }

    /// `call`, which work makes: refused while whoever decides is asked, work that's its own waits
    /// on that request, for as long as it takes, here, and makes the call again as it ends; with
    /// the allowance, when it's allowed once; refused, it's refused. Work on someone else's behalf,
    /// as a person's turn, is refused at once: it waits its own way.
    static func untilAllowed<Value>(
        isolation: isolated (any Actor)? = #isolation, by itself: Party,
        waiting: @Sendable (PendingRequest) async -> RequestEnd, _ call: () async throws -> Value
    ) async throws -> Value {
        var once: Set<ExactRequest> = []
        while true {
            do {
                guard !once.isEmpty, let chain = CallChain.current else { return try await call() }
                return try await CallChain.$current.withValue(chain.settled(as: chain.scope.allowingOnce(once))) {
                    try await call()
                }
            } catch {
                guard CallChain.current?.scope.asker == itself, let pending = pending(in: error) else { throw error }
                switch await waiting(pending) {
                case .decideAgain: continue
                case .granted: once.insert(pending.request)
                case .refused: throw error
                }
            }
        }
    }

    /// What its code asks of another object, as a log says it: the message it calls, or the
    /// property it reads.
    private static func written(_ request: ScriptInstance.ObjectRequest) -> String {
        switch request {
        case .call(let message, _, _): message
        case .read(let property): property
        }
    }

    /// `call`, which the code of the object `own` makes, said in its node's log when it fails:
    /// what the code does with the failure, the log doesn't see.
    private static func logged<Value>(
        _ call: String, of own: ObjectIdentity, on system: ClusterSystem, _ work: () async throws -> Value
    ) async throws -> Value {
        do {
            return try await work()
        } catch {
            system.log.notice(
                "A call an object's code made failed",
                metadata: ["object": "\(own)", "call": "\(call)", "error": "\(error)"])
            throw error
        }
    }

    /// The request a refusal waits on, while whoever decides is asked.
    private static func pending(in error: any Error) -> PendingRequest? {
        switch error {
        case let refusal as NotAllowed:
            return refusal.pending
        case let denied as EffectDenied:
            do {
                return try PendingRequest(refusal: denied.refusal)
            } catch {
                return nil
            }
        default:
            return nil
        }
    }

    /// How its own work waits on what it asked: here, as it's told how it ended.
    private nonisolated var waits: @Sendable (PendingRequest) async -> RequestEnd {
        { [weak self] pending in await self?.whenLocal { await $0.wait(on: pending) } ?? .refused }
    }

    /// Waits until `pending`, which a call of its own work asked, ends: how it ended. It waits
    /// first, then asks its space whether it still waits, so an end in between isn't missed. A
    /// call that's cancelled stops waiting, refused.
    private func wait(on pending: PendingRequest) async -> RequestEnd {
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { answer in
                guard !Task.isCancelled else { return answer.resume(returning: .refused) }
                waitingCalls[id] = (pending.id, answer)
                askIfStillWaiting(pending.id, for: id)
            }
        } onCancel: { [weak self] in
            Task { await self?.whenLocal { $0.resume(id, with: .refused) } }
        }
    }

    /// Asks its space whether `request` still waits for whoever decides: when it doesn't, the call
    /// waiting as `id` decides again.
    private func askIfStillWaiting(_ request: AccessRequestID, for id: UUID) {
        let (space, system) = (spaceReference, actorSystem)
        Task { [weak self] in
            let waits: Bool
            do {
                waits = try await $SpaceReference.resolve(id: try space.id(on: system), using: system).isWaiting(
                    request)
            } catch {
                system.log.warning(
                    "An object didn't learn whether what it asked still waits",
                    metadata: ["request": "\(request)", "error": "\(error)"])
                waits = false
            }
            guard !waits else { return }
            await self?.whenLocal { $0.resume(id, with: .decideAgain) }
        }
    }

    /// The call waiting as `id` goes on, as `ended` says.
    private func resume(_ id: UUID, with ended: RequestEnd) {
        waitingCalls.removeValue(forKey: id)?.answer.resume(returning: ended)
    }

    /// Whether the object `source` is was removed: what it waited for is gone.
    private func isGone(_ source: ObjectReference) async -> Bool {
        do {
            _ = try await Self.discoverable(source, me: try await me(), reachedBy: spaceReference, using: actorSystem)
                .describe()
            return false
        } catch DynamicObjectError.removed {
            return true
        } catch {
            actorSystem.log.debug("What an object follows was read as there", metadata: ["error": "\(error)"])
            return false
        }
    }

    /// The object of its own space `source` is, as a field holds it: by its name, or by its
    /// actor. None for another space's, or for an object that isn't one made here.
    private func made(_ source: ObjectReference) -> ObjectIdentity? {
        switch source {
        case .named(let name, _):
            return ObjectIdentity(rawValue: ObjectNames.handle(for: name))
        case .actor(let reference, _):
            let id: ClusterSystem.ActorID
            do {
                id = try reference.actorID(using: actorSystem)
            } catch {
                actorSystem.log.debug("A reference an object holds isn't an actor's", metadata: ["error": "\(error)"])
                return nil
            }
            guard Self.space(of: id) == home else { return nil }
            return Self.identity(of: id)
        case .itself, .unmade:
            return nil
        }
    }

    /// What it waited to use `sources` for it no longer needs: its space withdraws what it asked.
    private func withdraw(_ sources: [ObjectReference]) {
        let identities = sources.compactMap(made)
        guard !identities.isEmpty else { return }
        let (space, system, me) = (spaceReference, actorSystem, Self.actorID(for: own, in: home))
        Task {
            for identity in identities {
                do {
                    try await CallChain.$current.withValue(nil) {
                        try await Call.asWork(of: me) {
                            let scope = try await system.objectCallDecisions.opening(try Party(me), home, system)
                            try await CallChain.$current.withValue(.start(scope, in: nil)) {
                                try await $SpaceReference.resolve(id: try space.id(on: system), using: system)
                                    .withdrawn(using: identity)
                            }
                        }
                    }
                } catch {
                    system.log.warning(
                        "What an object asked wasn't withdrawn",
                        metadata: ["object": "\(me)", "using": "\(identity)", "error": "\(error)"])
                }
            }
        }
    }

    /// Tells the made object `asker` is, when it's one, that what it asked its space as `request`
    /// ended, as `ended` says: as its own work, as anything that comes back to it is.
    /// - Returns: Whether calls of its waited on it.
    public static func answered(
        _ asker: Party, _ request: AccessRequestID, _ ended: RequestEnd,
        reachedBy spaceReference: StoredReference, on system: ClusterSystem
    ) async -> Bool {
        guard let (space, identity) = made(asker.actorID) else { return false }
        do {
            let object = try await identified(by: identity, reachedBy: spaceReference, on: system)
            return try await CallChain.$current.withValue(nil) {
                try await Call.asWork(of: actorID(for: identity, in: space)) {
                    try await object.answered(request, ended)
                }
            }
        } catch {
            system.log.debug(
                "An object wasn't told how what it asked ended",
                metadata: ["object": "\(identity)", "error": "\(error)"])
            return false
        }
    }

    /// Tells the made object `asker` is, when it's one, that something it may read changed, as
    /// something's shared with it: as its own work, as anything that comes back to it is.
    public static func allowed(_ asker: Party, reachedBy spaceReference: StoredReference, on system: ClusterSystem)
        async
    {
        guard let (space, identity) = made(asker.actorID) else { return }
        do {
            let object = try await identified(by: identity, reachedBy: spaceReference, on: system)
            // Its own work, with nothing of whoever allowed it.
            try await CallChain.$current.withValue(nil) {
                try await Call.asWork(of: actorID(for: identity, in: space)) { try await object.allowed() }
            }
        } catch {
            system.log.debug(
                "An object wasn't told it's allowed", metadata: ["object": "\(identity)", "error": "\(error)"])
        }
    }

    /// Its code's shape: read once for each code, which reading resolves with the checker.
    private func shape(of code: Script) throws(CodeProblem) -> ObjectShape {
        try checked(code).shape
    }

    /// `code` as the checker reads it: read again only when it's other code than last time.
    private func checked(_ code: Script) throws(CodeProblem) -> CheckedScript {
        if let checked, checked.script == code { return checked }
        let read = try CheckedScript(code)
        checked = read
        return read
    }

    // MARK: Schedules

    /// The durable workflows, when its node runs them.
    private var workflows: DurableWorkflowsPlugin? {
        actorSystem.settings.plugins[DurableWorkflowsPlugin.pluginKey]
    }

    /// The schedules `fields` hold, by field, each one that can be due: one that can't is refused.
    private func schedules(in fields: [String: JSONValue]) throws -> [String: Schedule] {
        guard case .live(let object) = state, let shape = try? shape(of: object.code) else { return [:] }
        var held: [String: Schedule] = [:]
        for property in shape.schedules {
            guard let value = fields[property], value != .null else { continue }
            let schedule = try value.decode(Schedule.self)
            do {
                _ = try schedule.rule()
            } catch {
                throw CodeProblem(error.description)
            }
            held[property] = schedule
        }
        return held
    }

    /// The timers `fields` hold, by field: one that isn't a timer is refused, as a schedule is.
    private func timers(in fields: [String: JSONValue]) throws -> [String: TurgaiTimers.Timer] {
        guard case .live(let object) = state, let shape = try? shape(of: object.code) else { return [:] }
        var held: [String: TurgaiTimers.Timer] = [:]
        for property in shape.timers {
            guard let value = fields[property], value != .null else { continue }
            held[property] = try value.decode(TurgaiTimers.Timer.self)
        }
        return held
    }

    /// Its space told, through what reaches it, that one of its schedules or timers was kept, changed or ended:
    /// it tells those of its people who follow its tasks.
    private func tellTasksChanged() async {
        do {
            try await $SpaceReference.resolve(id: try spaceReference.id(on: actorSystem), using: actorSystem)
                .changed(.tasks)
        } catch {
            actorSystem.log.warning(
                "A dynamic object's tasks weren't told", metadata: ["object": "\(own)", "error": "\(error)"])
        }
    }

    /// Keeps its schedules as its fields say, after whatever changed before.
    private func rescheduleSoon() {
        let before = rescheduling
        rescheduling = Task { [weak self] in
            await before?.value
            await self?.whenLocal { await $0.reschedule() }
        }
    }

    /// Each `Schedule` field it holds is due as it says, and each `Timer` field once, at its date,
    /// each set by the property's name: set when it's set, set again when it changes, and no longer
    /// due when it's `nil`, gone, or the object is. It's told when one's due, as their owner.
    private func reschedule() async {
        guard workflows != nil else { return }
        let me: DynamicObject
        do {
            me = try await reference()
        } catch {
            actorSystem.log.warning(
                "A dynamic object's schedules weren't kept", metadata: ["object": "\(own)", "error": "\(error)"])
            return
        }
        let keeper = TimerKeeper(on: actorSystem)
        let wanted: [String: Schedule]
        let wantedTimers: [String: TurgaiTimers.Timer]
        let living: Bool
        let place: ConversationAddress?
        if case .live(let object) = state {
            // What its fields hold, when it reads: one that doesn't leaves what's kept as it is,
            // rather than ending all of it.
            do {
                wanted = try schedules(in: object.fields)
                wantedTimers = try timers(in: object.fields)
            } catch {
                actorSystem.log.warning(
                    "A dynamic object's schedules and timers don't read: those kept stay",
                    metadata: ["object": "\(own)", "error": "\(error)"])
                return
            }
            living = true
            place = object.madeIn
        } else {
            wanted = [:]
            wantedTimers = [:]
            living = false
            place = nil
        }
        let about = ObjectTimerAbout(object: own, space: home, place: place)
        for (property, schedule) in wanted where scheduled[property] != schedule {
            guard living else { continue }
            do {
                // One that changed is set again, in place of the one there.
                _ = try await keeper.set(property, every: schedule, of: me, about: about)
                scheduled[property] = schedule
                await tellTasksChanged()
            } catch {
                actorSystem.log.warning(
                    "A dynamic object's schedule couldn't be kept",
                    metadata: ["object": "\(own)", "field": "\(property)", "error": "\(error)"])
            }
        }
        for property in scheduled.keys where wanted[property] == nil {
            scheduled[property] = nil
            do {
                let ended = try await keeper.cancel(property, of: me)
                if living, !ended.isEmpty { await tellTasksChanged() }
            } catch {
                actorSystem.log.warning(
                    "A dynamic object's schedule couldn't be ended",
                    metadata: ["object": "\(own)", "field": "\(property)", "error": "\(error)"])
            }
        }
        // A timer is set for each date it's set to: one that fired, or runs, is left as it is.
        for (property, timer) in wantedTimers where timed[property] != timer {
            guard living else { continue }
            do {
                if timed[property] != nil {
                    let ended = try await keeper.cancel(property, of: me)
                    if !ended.isEmpty { await tellTasksChanged() }
                }
                _ = try await keeper.set(property, at: timer, of: me, about: about)
                timed[property] = timer
                // A timer that's due already is told as it's set, and isn't one any more.
                if timer.date > Date.now {
                    await tellTasksChanged()
                }
            } catch {
                actorSystem.log.warning(
                    "A dynamic object's timer couldn't be kept",
                    metadata: ["object": "\(own)", "field": "\(property)", "error": "\(error)"])
            }
        }
        for property in timed.keys where wantedTimers[property] == nil {
            timed[property] = nil
            do {
                let ended = try await keeper.cancel(property, of: me)
                if living, !ended.isEmpty { await tellTasksChanged() }
            } catch {
                actorSystem.log.warning(
                    "A dynamic object's timer couldn't be ended",
                    metadata: ["object": "\(own)", "field": "\(property)", "error": "\(error)"])
            }
        }
    }

    /// `work`, done as its own: its tasks, the events it follows and what's due for it. Asked by
    /// it and starting from it, with what its space says it may do as the work starts, in the
    /// conversation it was made in.
    private func asItsOwn<Value>(_ work: () async throws -> Value) async throws -> Value {
        let scope = try await actorSystem.objectCallDecisions.opening(
            try Party(Self.actorID(for: own, in: home)), home, actorSystem)
        let chain = CallChain.start(scope, in: try state.live.madeIn)
        return try await Call.onOwnBehalf { try await CallChain.$current.withValue(chain, operation: work) }
    }

    /// The function that handles `event`: on and its name, `trackChanged`'s and `TrackChanged`'s
    /// `onTrackChanged`.
    public static func handler(for event: String) -> String {
        "on" + event.prefix(1).uppercased() + event.dropFirst()
    }

    /// Itself, as it's passed on: its stable reference.
    private func me() async throws -> ActorReference {
        try ActorReference(try await reference())
    }

    // MARK: Calling other objects

    /// An object a call goes to: one made here, which takes the chain of calls along, or a built-in
    /// object, which doesn't.
    private enum Callee {
        case made(DynamicObject)
        case other(DiscoverableObject)
    }

    /// Who a call goes to: a living actor, an object by its name, or itself.
    private static func recipient(
        _ recipient: ObjectReference, me: ActorReference, reachedBy spaceReference: StoredReference,
        using system: ClusterSystem
    ) async throws -> Callee {
        switch recipient {
        case .actor(let reference, _):
            return try callee(try reference.resolve(using: system), using: system)
        case .itself:
            return try callee(try me.resolve(using: system), using: system)
        case .unmade(let type, _):
            throw DynamicObjectError.noReference("a `\(type)` not made yet")
        case .named(let name, _):
            // One made by that name, or else one that checked in under it.
            if let identity = try await DynamicObjects.of(reachedBy: spaceReference, on: system).object(
                named: name)
            {
                return .made(
                    try await DynamicObject.identified(by: identity, reachedBy: spaceReference, on: system))
            }
            guard
                let found = try await ObjectNames.object(
                    named: name, in: try spaceReference.space(on: system), using: system)
            else {
                throw DynamicObjectError.noObjectNamed(name)
            }
            return .other(found.object)
        }
    }

    /// The object a reference is to, as any object is reached: to describe, and to subscribe to.
    private static func discoverable(
        _ reference: ObjectReference, me: ActorReference, reachedBy spaceReference: StoredReference,
        using system: ClusterSystem
    ) async throws -> DiscoverableObject {
        switch try await recipient(reference, me: me, reachedBy: spaceReference, using: system) {
        case .made(let object): try DiscoverableObject.resolve(id: object.id, using: system)
        case .other(let object): object
        }
    }

    /// `object` as a callee: a dynamic object, as its reference says, or any other.
    private static func callee(_ object: DiscoverableObject, using system: ClusterSystem) throws -> Callee {
        guard identity(of: object.id) != nil else { return .other(object) }
        return .made(try DynamicObject.resolve(id: object.id, using: system))
    }

    /// Itself, passed on in a value, is this object's own reference, to pass on as a reply-to.
    /// `value` with the code's own object, passing itself on, as a reference to `me`, of `type`.
    private static func replacingSelf(in value: JSONValue, with me: ActorReference, as type: String) throws -> JSONValue
    {
        if ObjectReference(value) == .itself { return try ObjectReference.actor(me, type: type).json }
        switch value {
        case .object(let members):
            return .object(try members.mapValues { try replacingSelf(in: $0, with: me, as: type) })
        case .array(let items): return .array(try items.map { try replacingSelf(in: $0, with: me, as: type) })
        default: return value
        }
    }
}

/// A message's reply, and what the object's code printed handling it.
public struct ObjectReply: Codable, Sendable, Equatable {
    public let reply: JSONValue
    public let printed: [String]
    /// The events it announced handling it.
    public let announced: [Announcement]
}

/// Which behavior an object runs, shared with every object running the same one.
public struct BehaviorID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    static func new() -> BehaviorID {
        BehaviorID(rawValue: UUID().uuidString.lowercased())
    }
}

/// A dynamic object's own identity, given when it's created and kept across restarts.
/// The name of a protocol an object's type declares, as code writes it: `Shop.RefundManager`.
public struct ObjectProtocolName: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue }
}

/// The name of an object's type, as its code declares its actor: `Counter`.
public struct ObjectTypeName: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue }
}

public struct ObjectIdentity: RawRepresentable, Hashable, Codable, CodingKeyRepresentable, Sendable,
    CustomStringConvertible
{
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// A new, unique identity.
    public static func new() -> ObjectIdentity {
        ObjectIdentity(rawValue: UUID().uuidString.lowercased())
    }

    public var description: String { rawValue }
}

/// A dynamic object in a signature, such as an object to change, is a reference to it.
extension DynamicObject: Describable {
    public static var jsonSchema: JSONValue {
        _DiscoverySupport.actorReferenceSchema
    }
}

/// An identity in a signature is its string.
extension ObjectIdentity: Describable {
    public static var jsonSchema: JSONValue {
        ["type": "string", "description": "An object's identity."]
    }
}

/// What it sets due is its own: it's told when one is, as their owner.
extension DynamicObject: TimerOwner {
    /// Its property's schedule or timer is due: handled as its own doing. A timer, due once, isn't
    /// one any more.
    public distributed func timerFired(_ firing: Firing, run: WorkflowID) async throws {
        try await fired(firing.name)
        if case .timer = firing.due { await tellTasksChanged() }
    }
}
