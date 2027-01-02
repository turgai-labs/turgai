import DiscoverableActors
import Distributed
import DistributedCluster
import EventSourcing
import TurgaiCalls
import TurgaiEssentials
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A space's types and the objects made there by name, the way an Erlang node holds its modules
/// and a supervisor its top processes. There's one for each space, reached by the space's id: only
/// what's in the space reaches it, and nothing in it reaches another space's. It makes those
/// objects, gives a type's new code to them, and starts them again after a restart: each restores
/// itself from its own journal. An object code makes is its maker's, which holds it: a type's new
/// code reaches it through its maker, as down a tree, and nothing here knows it.
///
/// It's where a type is checked before it runs: its Swift reads against the types it uses, and
/// its objects start with their checks holding. An object also checks every message when it
/// arrives: that it's of the type the call was made through, and that its arguments are of their
/// types.
@EventSourced
@VirtualActor
public distributed actor DynamicObjects {
    public typealias ActorSystem = ClusterSystem
    public typealias Event = DynamicObjectsEvent
    public typealias State = DynamicObjectsState

    /// Whose they are: the space, and what reaches it, wherever and whenever it runs.
    public var state = DynamicObjectsState()

    public let snapshotting: Snapshotting<DynamicObjectsEvent, DynamicObjectsState> = .every(
        numberOfEvents: 50,
        retention: .keepLast(2)
    )
    /// The space whose they are: given, never kept in its state.
    private let home: SpaceAddress
    /// What reaches its space, which it tells what changed of them.
    private let spaceReference: StoredReference
    /// References to its objects, resolved once each.
    private var resolved: [ObjectIdentity: DynamicObject] = [:]
    /// Each type's code as the checker read it, read again only when the type's code is another.
    private var checked: [BehaviorID: CheckedScript] = [:]

    /// It sleeps whenever no one uses it: the types and objects are in its journal, and what it
    /// resolved and checked is read again.
    public func shouldDeactivate() async -> Bool { true }

    /// The types and objects of the space that owns it, as its id says. Its space it asks its
    /// node's `spaces` for.
    public init(actorSystem: ClusterSystem, id: VirtualActorID, spaces: Spaces) async throws {
        guard let owned = id.owned, owned.kind == "objects" else { throw NotAnObject(id: id) }
        self.actorSystem = actorSystem
        self.home = owned.space
        self.spaceReference = try await spaces.space(at: owned.space, on: actorSystem)
        try await actorSystem.journal.register(actor: self, with: Self.persistenceID(for: home))
    }

    /// The types and objects of `space`, made by name there, which `spaceReference` reaches.
    package static func of(reachedBy spaceReference: StoredReference, on system: ClusterSystem) async throws
        -> DynamicObjects
    {
        try await system.virtualActors.getActor(identifiedBy: actorID(for: try spaceReference.space(on: system)))
    }

    static func actorID(for space: SpaceAddress) -> VirtualActorID {
        .owned(by: space, "objects", "made")
    }

    private static let persistencePrefix = "turgai-objects-"

    public static func persistenceID(for space: SpaceAddress) -> String {
        persistencePrefix + space.name
    }

    /// The space whose registry's journal is `persistenceID`: none for another's journal.
    public static func space(persistedAs persistenceID: String) -> SpaceAddress? {
        guard persistenceID.hasPrefix(persistencePrefix), persistenceID.count > persistencePrefix.count else {
            return nil
        }
        return SpaceAddress(String(persistenceID.dropFirst(persistencePrefix.count)))
    }

    /// The call it's handling: every call is on someone's behalf.
    private func caller() throws -> Reached {
        try Reached.current(at: .virtual(Self.actorID(for: home)))
    }

    // MARK: Objects

    /// Creates an object named `name`, running a new type, a named type, or the type of an object
    /// here, shared from then on.
    /// - Parameters:
    ///   - name: What it's called: its id is the name's handle.
    ///   - description: What it was made for, as it's listed.
    ///   - spec: Where its type comes from.
    ///   - start: Values it holds instead of its type's starting ones, where given.
    public distributed func create(
        name: String, description: String? = nil, spec: Spec, start: [String: JSONValue] = [:]
    ) async throws
        -> ObjectIdentity
    {
        guard try object(named: name) == nil, state.type(named: name) == nil else {
            throw DynamicObjectsError.nameTaken(name)
        }
        // Its id is its name, as tools and code write it: stored, unique here, never another's.
        let identity = ObjectIdentity(rawValue: ObjectNames.handle(for: name))
        let id: BehaviorID
        switch spec {
        case .new(let source):
            try await check(source, as: identity)
            id = .new()
            try await emit(event: .typeWritten(id, source))
        case .sameAs(let object):
            // Only an object of this space: another space's isn't reached from here.
            if DynamicObject.space(of: object.id) != home, let other = DynamicObject.identity(of: object.id) {
                throw DynamicObjectsError.unknownObject(other)
            }
            let shared = try await object.identity
            guard let entry = state.entries.first(where: { $0.identity == shared }) else {
                throw DynamicObjectsError.unknownObject(shared)
            }
            id = entry.type
        case .type(let name):
            guard let shared = state.type(named: name) else { throw DynamicObjectsError.unknownType(name) }
            id = shared
        }
        guard let code = state.types[id] else { throw DynamicObjectsError.unknownType(id.rawValue) }
        // One that's there already, made by name or named by code, is changed, not made again.
        let existing = try await DynamicObject.identified(by: identity, reachedBy: spaceReference, on: actorSystem)
        do {
            let code = try await existing.source
            throw DynamicObjectsError.exists(identity.rawValue, type: code.type)
        } catch is NotAllowed {
            // It's there, but not the caller's to see: another's, or what another object holds.
            throw DynamicObjectsError.nameTaken(name)
        } catch is DynamicObjectError {
            // Not made yet, or removed, whose name is free.
        }
        guard !state.identities.contains(identity),
            try await ObjectNames.object(named: identity.rawValue, in: home, using: actorSystem) == nil
        else { throw DynamicObjectsError.nameTaken(name) }
        let made = try await DynamicObject.identified(by: identity, reachedBy: spaceReference, on: actorSystem)
        try await made.adopt(id, code: code)
        try await made.describe(name: name, description: description)
        if !start.isEmpty { try await made.set(values: start) }
        let access = try await made.access
        let place = try await made.madeIn
        try await emit(
            event: .added(identity, type: id, description: description, access: access, in: place))
        await tellSpace()
        return identity
    }

    /// The types here no object runs yet, each one's spec by the type its code declares: what an
    /// object made with `Type()` will be.
    public distributed func unmadeTypes() throws -> [String: ObjectDescription] {
        let running = Set(state.entries.map(\.type))
        var specs: [String: ObjectDescription] = [:]
        for (_, type) in state.typeNames where !running.contains(type) {
            guard let source = state.types[type] else { continue }
            specs[source.type] = try checked(type, source).spec(description: nil)
        }
        return specs
    }

    /// The type whose actor is `type`, with its code as it is now: what an object made with
    /// `Type()` runs.
    public distributed func type(declaring type: ObjectTypeName) throws -> ObjectType {
        guard let id = state.type(declaring: type), let code = state.types[id] else {
            throw DynamicObjectsError.unknownType(type.rawValue)
        }
        return ObjectType(id: id, code: code)
    }

    // MARK: Built-in objects

    /// `code`, type `id`'s, as the checker reads it: read again only when it's other code than
    /// last time.
    private func checked(_ id: BehaviorID, _ code: Script) throws(CodeProblem) -> CheckedScript {
        if let read = checked[id], read.script == code { return read }
        let read = try CheckedScript(code)
        checked[id] = read
        return read
    }

    // MARK: Listing

    /// The objects made here by name that the call may read, as they're listed and found: each as
    /// its type and what it was made for say, without asking the objects.
    public distributed func held() async throws -> [ObjectEntry] {
        let reader = try caller()
        var held: [ObjectEntry] = []
        for entry in state.entries where entry.access.allows(reader, .read) {
            guard let code = state.types[entry.type] else { continue }
            let spec = try checked(entry.type, code).spec(description: entry.description)
            let object = try await object(entry.identity)
            held.append(
                ObjectEntry(
                    id: .virtual(DynamicObject.actorID(for: entry.identity, in: home)),
                    object: try DiscoverableObject.resolve(id: object.id, using: actorSystem), type: spec.type,
                    description: spec.description,
                    actions: spec.actions.map { ObjectCatalog.signature($0.key, input: $0.value.input) }.sorted(),
                    events: spec.events.keys.sorted(), conforms: spec.conforms))
        }
        return held
    }

    /// Who may read and write the object `identity`, as its listing has it: none for one it doesn't
    /// have.
    public distributed func access(of identity: ObjectIdentity) -> Access? {
        state.entries.first { $0.identity == identity }?.access
    }

    /// The object `identity` changed who may read and write it: its listing follows, read from the
    /// object itself, which is what's true.
    distributed func accessChanged(_ identity: ObjectIdentity) async throws {
        guard state.identities.contains(identity) else { return }
        let access = try await object(identity).access
        try await emit(event: .accessChanged(identity, access))
        await tellSpace()
        // Whoever waited to use it, and may now, is told.
        do {
            try await space().accessChanged(of: identity, to: access)
        } catch {
            actorSystem.log.warning(
                "Its space wasn't told an object's access changed",
                metadata: ["space": "\(home)", "object": "\(identity)", "error": "\(error)"])
        }
    }

    /// The object made here under `name`, by its name or its handle, among those the call may read:
    /// its id is its name's handle.
    public distributed func object(named name: String) throws -> ObjectIdentity? {
        let reader = try caller()
        let handle = ObjectNames.handle(for: name)
        return state.entries.first { $0.identity.rawValue == handle && $0.access.allows(reader, .read) }?.identity
    }

    /// The object made here as `identity`.
    public distributed func held(_ identity: ObjectIdentity) async throws -> DynamicObject {
        try await object(identity)
    }

    /// Which of the objects made here the actor `id` is, if it's one of them.
    public distributed func identity(of id: ClusterSystem.ActorID) -> ObjectIdentity? {
        guard DynamicObject.space(of: id) == home else { return nil }
        return DynamicObject.identity(of: id).flatMap { state.identities.contains($0) ? $0 : nil }
    }

    /// The other objects made here running the same type as the object `identity`, by name: those
    /// the call may read.
    public distributed func sharing(_ identity: ObjectIdentity) async throws -> [String] {
        guard let entry = state.entries.first(where: { $0.identity == identity }) else {
            throw DynamicObjectsError.unknownObject(identity)
        }
        let reader = try caller()
        var names: [String] = []
        for other in state.entries
        where other.type == entry.type && other.identity != identity && other.access.allows(reader, .read) {
            if let name = try await object(other.identity).name { names.append(name) }
        }
        return names
    }

    /// Changes an object's type, which changes every object sharing it: an object made here by
    /// name, or one code named by its id.
    public distributed func update(_ identity: ObjectIdentity, source: Script) async throws {
        if let entry = state.entries.first(where: { $0.identity == identity }) {
            try await rewrite(entry.type, as: source)
            return
        }
        let named = try await DynamicObject.identified(by: identity, reachedBy: spaceReference, on: actorSystem)
        let type: BehaviorID
        do {
            type = try await named.type
        } catch DynamicObjectError.noCode {
            throw DynamicObjectsError.unknownObject(identity)
        } catch DynamicObjectError.removed {
            throw DynamicObjectsError.unknownObject(identity)
        }
        try await rewrite(type, as: source)
        // It may be held by nothing made here by name, so it's told itself too.
        _ = try await named.typeChanged(type, code: source, reached: [])
    }

    /// The object with `identity`, made here by name or named by code with its id, if there's one.
    public distributed func existing(_ identity: ObjectIdentity) async throws -> DynamicObject? {
        let object = try await DynamicObject.identified(by: identity, reachedBy: spaceReference, on: actorSystem)
        // One that isn't made, or is gone, isn't there.
        do {
            _ = try await object.source
            return object
        } catch DynamicObjectError.noCode {
            return nil
        } catch DynamicObjectError.removed {
            return nil
        }
    }

    /// Defines a type: one with a name and no object, which objects can share. Defined again, it
    /// changes, and so does every object sharing it.
    public distributed func defineType(_ name: String, source: Script) async throws {
        if let id = state.type(named: name) {
            try await rewrite(id, as: source)
            return
        }
        guard try object(named: name) == nil else { throw DynamicObjectsError.nameTaken(name) }
        // No object is of it yet: its code is checked as each object adopts it.
        try await check(source, as: nil)
        let id = BehaviorID.new()
        try await emit(event: .typeWritten(id, source))
        try await emit(event: .typeNamed(name, id))
        await tellSpace()
    }

    /// Gives the type `id` a new version, checked as a new one is: each object made here that the
    /// call may write is given it, runs it if it's of the type, and passes it on to the objects it
    /// holds, as down a tree.
    private func rewrite(_ id: BehaviorID, as source: Script) async throws {
        guard state.types[id] != nil else { throw DynamicObjectsError.unknownType(id.rawValue) }
        let writer = try caller()
        try await check(source, as: state.entries.first { $0.type == id }?.identity)
        try await emit(event: .typeWritten(id, source))
        var reached: Set<ObjectIdentity> = []
        for entry in state.entries where entry.access.allows(writer, .write) {
            reached = try await object(entry.identity).typeChanged(id, code: source, reached: reached)
        }
        // Whoever follows is told again now its objects run it: what they read then, a page it
        // made one among it, is what the new code says.
        await tellSpace()
    }

    /// Removes one of these objects for good.
    public distributed func remove(_ identity: ObjectIdentity) async throws {
        guard state.identities.contains(identity) else { throw DynamicObjectsError.unknownObject(identity) }
        try await object(identity).remove()
        try await emit(event: .removed(identity))
        await tellSpace()
        // Whatever waited to use it waits no more.
        do {
            try await space().removed(identity)
        } catch {
            actorSystem.log.warning(
                "Its space wasn't told an object was removed",
                metadata: ["space": "\(home)", "object": "\(identity)", "error": "\(error)"])
        }
    }

    /// The object held here as `identity`: a reference, resolved once.
    private func object(_ identity: ObjectIdentity) async throws -> DynamicObject {
        if let object = resolved[identity] { return object }
        guard state.entries.contains(where: { $0.identity == identity }) else {
            throw DynamicObjectsError.unknownObject(identity)
        }
        let object = try await DynamicObject.identified(by: identity, reachedBy: spaceReference, on: actorSystem)
        resolved[identity] = object
        return object
    }

    /// Every object held here, by identity, oldest first.
    public distributed var identities: [ObjectIdentity] { state.identities }

    // MARK: Following its changes

    /// Tells its space, through what reaches it, that its objects changed: it tells those of its
    /// people who follow them.
    private func space() throws -> some SpaceReference {
        try $SpaceReference.resolve(id: try spaceReference.id(on: actorSystem), using: actorSystem)
    }

    private func tellSpace() async {
        do {
            try await space().changed(.objects)
        } catch {
            actorSystem.log.warning(
                "Its space wasn't told its objects changed",
                metadata: ["space": "\(home)", "error": "\(error)"])
        }
    }

    public func handleEvent(_ event: DynamicObjectsEvent) {
        state.apply(event)
    }

    // MARK: Checks

    /// What's wrong with a type's own code before it runs: its Swift reads, the object `identity`
    /// starts with its checks holding, and what it reads of itself it declares. Other objects
    /// aren't read: each checks the messages it's sent, when they arrive.
    private func check(_ source: Script, as identity: ObjectIdentity?) async throws {
        if let identity { _ = try await ScriptInstance.starts(source, as: identity) }
        let problems = source.selfProblems
        if !problems.isEmpty { throw CodeProblem(problems.map(\.description).joined(separator: "\n")) }
    }
}

/// A type: which one, and its code as it is now.
public struct ObjectType: Codable, Sendable {
    public let id: BehaviorID
    public let code: Script
}

/// Where a new object's type comes from.
public enum Spec: Codable, Sendable, Equatable {
    /// A new type, from its source.
    case new(Script)
    /// The type another object runs, shared from then on.
    case sameAs(DynamicObject)
    /// A named type, shared from then on.
    case type(String)
}

/// What happened to an owner's types and objects, as journaled.
public enum DynamicObjectsEvent: Codable, Sendable {
    /// A type, new or changed.
    case typeWritten(BehaviorID, Script)
    /// A type named, with no object of its own.
    case typeNamed(String, BehaviorID)
    /// An object made by name, of a type, by `maker`: listed and found by the name it holds, to
    /// whoever may read it.
    case added(
        ObjectIdentity, type: BehaviorID, description: String?, access: Access, in: ConversationAddress?)
    /// Who may read and write an object changed, as the object says.
    case accessChanged(ObjectIdentity, Access)
    case removed(ObjectIdentity)
}

public struct DynamicObjectsState: Codable, Sendable {
    public struct Entry: Codable, Sendable {
        public let identity: ObjectIdentity
        public let type: BehaviorID
        /// What it was made for.
        public let description: String?
        /// Who may read and write it, as it last said: who it's listed to.
        public var access: Access
        /// The conversation it was made in, where it's started.
        public let place: ConversationAddress?
    }

    /// Each type as it is now.
    public var types: [BehaviorID: Script] = [:]
    /// The named types, with no object of their own.
    public var typeNames: [String: BehaviorID] = [:]
    /// The objects made by name, oldest first: what's listed and found here. An
    /// object that code made with `Type()` isn't one of them: it's reached through what holds it.
    public var entries: [Entry] = []

    public init() {}

    public var identities: [ObjectIdentity] { entries.map(\.identity) }

    /// The type whose actor is `type`: an object's here first, then a named one.
    func type(declaring type: ObjectTypeName) -> BehaviorID? {
        entries.lazy.map(\.type).first { types[$0]?.type == type.rawValue }
            ?? typeNames.values.first { types[$0]?.type == type.rawValue }
    }

    /// The type called `name`, by its name or its handle.
    func type(named name: String) -> BehaviorID? {
        typeNames.first { Self.key($0.key) == Self.key(name) || ObjectNames.handle(for: $0.key) == name }?.value
    }

    private static func key(_ name: String) -> String {
        name.trimmed().lowercased()
    }

    mutating func apply(_ event: DynamicObjectsEvent) {
        switch event {
        case .typeWritten(let id, let code):
            types[id] = code
        case .typeNamed(let name, let id):
            typeNames[name] = id
        case .added(let identity, let type, let description, let access, let place):
            entries.append(
                Entry(
                    identity: identity, type: type, description: description, access: access,
                    place: place))
        case .accessChanged(let identity, let access):
            if let index = entries.firstIndex(where: { $0.identity == identity }) { entries[index].access = access }
        case .removed(let identity):
            entries.removeAll { $0.identity == identity }
        }
    }
}

public enum DynamicObjectsError: Error, Codable, Equatable, Sendable, CustomStringConvertible {
    case unknownObject(ObjectIdentity)
    case nameTaken(String)
    /// An object with this id is there already, of this type.
    case exists(String, type: String)
    case unknownType(String)

    public var description: String {
        switch self {
        case .unknownObject(let identity):
            "There's no object \(identity) here."
        case .exists(let id, let type):
            "`\(id)` already exists: it's a `\(type)`. Change it with edit_object."
        case .nameTaken(let name):
            "An object or type named \(name) already exists. Change it with edit_object, or choose another name."
        case .unknownType(let name):
            "There's no object or type \(name) here."
        }
    }
}
