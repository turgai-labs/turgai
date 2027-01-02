import AnyLanguageModel
import DiscoverableActors
import DistributedCluster
import Hail
import TurgaiCalls
import TurgaiEssentials
import TurgaiObjects
import TurgaiPeople
import Yams

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Discovery's DiscoveryJSON; AnyLanguageModel has its own `JSONValue`.
typealias DiscoveryJSON = DiscoverableActors.JSONValue

/// The objects a model has met during one turn, each by its id: an object made by name by the id
/// it was made with, a built-in object by its type, the one of its kind here, and an object an
/// action returned by the id the system has for it, which holds while it lives. No id is made up.
///
/// The model can only use objects it was given: the directory's and whatever their actions
/// return.
public actor ObjectSession {
    let actorSystem: ClusterSystem
    /// The space it's in: only its objects, and the built-in ones, are reached from it.
    let space: SpaceID
    /// The space's objects, as the space handed them to whoever this session is for.
    let spaceObjects: DynamicObjects
    /// The agents its own agent can ask: the other agents working for the same person, never
    /// itself, which it can't ask while it answers. They're described as every agent is, so none
    /// starts to be listed.
    let agents: [ObjectEntry]
    /// Its own agent, as an object: not its to ask while it answers, but what an object it writes
    /// may ask, as it asks any other.
    let itself: [ObjectEntry]
    /// The built-in objects installed in its space, offered there.
    let builtIns: [ObjectEntry]

    /// The objects met, by id.
    private var objects: [ObjectID: DiscoverableObject] = [:]
    /// The objects actions returned, by type, as written: what a tool of their type offers to
    /// choose from.
    private var returned: [ObjectTypeName: [ObjectID]] = [:]
    /// What the current result named, in order: its links are their tools.
    private var named: [Named] = []
    /// The objects made here that this session has met, by id.
    private var made: [ObjectID: DynamicObject] = [:]
    /// What the last action's object printed handling it.
    private(set) var printed: [String] = []
    /// The code of each object being written, by the handle it has or will have, until it builds:
    /// then it's the object's code, and its draft is gone. The turn's, gone when it ends.
    private var drafts: [String: Draft] = [:]

    /// An object's code being written, until it builds.
    enum Draft {
        /// A new object: what it is, and its code so far, none before any is written.
        case new(NewObject, code: String?)
        /// A change to an object: the code it started from, which it's saved over, and its code now.
        case change(base: String, code: String)

        /// Its code as it is now: a new object's, before any is written, is its empty actor.
        var code: String {
            switch self {
            case .new(let object, let code): code ?? object.empty
            case .change(_, let code): code
            }
        }
    }

    /// An object being made: what it's called, what it's for, and its actor's type.
    struct NewObject {
        let name: String
        let purpose: String
        let type: String

        /// Its code before any is written.
        var empty: String { "actor \(type) {}" }
    }

    /// Something a result names, whose tools it links to.
    private enum Named: Equatable {
        /// A reference to an object: following it opens the object's first page.
        case object(ObjectID)
        /// An open object's contents: its actions and current values, and removing it.
        case objectContents(ObjectID)
        /// One action of an object, such as the shop's `startShift`.
        case action(ObjectID, String)
    }

    /// The objects of `space`, as someone works with them from `actorSystem`: its registry found
    /// here, by the space's id; the built-in objects every space has, unless `builtIns` says which
    /// are offered; and its bots, as the space lists them for whoever this is for, unless `agents`
    /// says which. `asking` is the bot whose turn it is, which can't ask itself.
    public init(
        in space: SpaceID,
        actorSystem: ClusterSystem,
        asking: Role? = nil,
        agents: [ObjectEntry]? = nil,
        builtIns: [ObjectEntry]? = nil
    ) async throws {
        let objects = try await DynamicObjects.of(
            reachedBy: try await space.reference(on: actorSystem), on: actorSystem)
        let offered: [ObjectEntry]
        if let builtIns {
            offered = builtIns
        } else {
            offered = try await BuiltIn.entries(in: space, objects, on: actorSystem)
        }
        let bots: [ObjectEntry]
        var own: [ObjectEntry] = []
        if let agents {
            bots = agents
        } else if let person = CallChain.current?.scope.person {
            let all = try await Space.identified(by: space, on: actorSystem).botObjects(
                for: try TurgaiPeople.UserID(person), besides: nil)
            let asked = asking.map { Agent.objectID(of: $0, in: space) }
            bots = all.filter { $0.id != asked }
            own = all.filter { $0.id == asked }
        } else {
            bots = []
        }
        self.init(
            in: space, objects: objects, actorSystem: actorSystem, agents: bots, itself: own, builtIns: offered)
    }

    init(
        in space: SpaceID,
        objects: DynamicObjects,
        actorSystem: ClusterSystem,
        agents: [ObjectEntry] = [],
        itself: [ObjectEntry] = [],
        builtIns: [ObjectEntry] = []
    ) {
        self.space = space
        self.spaceObjects = objects
        self.actorSystem = actorSystem
        self.agents = agents
        self.itself = itself
        self.builtIns = builtIns
    }

    /// The directory's roots, with handles, titles, and descriptions.
    func list() async throws -> DiscoveryJSON {
        .array(
            try await entries().map { entry in
                [
                    "object_id": .string(listed(entry).description),
                    "type": .string(entry.type),
                    "description": entry.description.map(DiscoveryJSON.string) ?? .null,
                    "actions": .array(entry.actions.map(DiscoveryJSON.string)),
                    "events": .array(entry.events.map(DiscoveryJSON.string)),
                ]
            })
    }

    /// The roots that best match `query`, so a model doesn't read the whole directory.
    ///
    /// Each query word that starts a word of a root's title counts twice, and of its
    /// description once, so "reminder" matches "Reminders". Short and filler words are
    /// ignored, and roots that match nothing are left out.
    func find(_ query: String, limit: Int = 5) async throws -> DiscoveryJSON {
        guard case .array(let entries) = try await list() else { return [] }
        func text(_ value: DiscoveryJSON?) -> String {
            if case .string(let text)? = value { text } else { "" }
        }
        let documents = entries.map { entry in
            let actions: String
            if case .array(let names)? = entry["actions"] {
                actions = names.map { text($0) }.joined(separator: " ")
            } else {
                actions = ""
            }
            return ObjectSearchIndex.Document(
                handle: text(entry["object_id"]),
                title: text(entry["type"]),
                actions: actions,
                description: text(entry["description"])
            )
        }
        let ranked = ObjectSearchIndex(documents).search(query, limit: limit).compactMap { match in
            entries.first { text($0["object_id"]) == match.handle }
        }
        for entry in ranked {
            if case .string(let written)? = entry["object_id"] { link(.object(try await id(written: written))) }
        }
        return .array(Array(ranked))
    }

    /// Every object there is, by name only, so a long list stays short: the ones made for the
    /// agent's owner, then the others. What one holds and takes is its own tool, a call away.
    func listMade() async throws -> String {
        let yours = try await runtimeObjects().keys.sorted()
        let entries = try await entries()
        let others = entries.map { listed($0) }.filter { !yours.contains($0) }.sorted()
        for handle in yours + others { link(.object(handle)) }
        // A bot is listed by its id, which says nothing of who it is: its name is said with it.
        var named: [ObjectID: String] = [:]
        let unnamed = Agent.describe().description
        for entry in entries where entry.type == Agent.objectType {
            if let name = entry.description, name != unnamed { named[listed(entry)] = name }
        }
        func written(_ handle: ObjectID) -> String {
            named[handle].map { "\(handle.description) (the bot \($0))" } ?? handle.description
        }
        var lines: [String] = []
        if !others.isEmpty { lines.append("Objects: " + others.map(written).joined(separator: ", ") + ".") }
        lines.append(
            yours.isEmpty
                ? "None made for you yet: create_object makes one."
                : "Made for you: " + yours.map(\.description).joined(separator: ", ") + ".")
        return lines.joined(separator: "\n")
    }

    /// Your objects, to choose from.
    func yourObjects() async throws -> [ObjectID] {
        try await runtimeObjects().keys.sorted()
    }

    /// The objects made by name that this turn's person may read, by handle, each as it describes
    /// itself.
    private func runtimeObjects() async throws -> [ObjectID: ObjectDescription] {
        var out: [DynamicObject] = []
        for entry in try await spaceObjects.held() {
            guard let identity = try await spaceObjects.identity(of: entry.object.id) else { continue }
            out.append(try await spaceObjects.held(identity))
        }
        return try await described(out)
    }

    /// What `handle` says of itself, for a list of what's here: none for one whoever this is for
    /// may not see, or that's gone, which isn't here for them.
    private func listedDescription(_ handle: ObjectID) async throws -> ObjectDescription? {
        try await listed(handle.description) { try await self.described(handle) }
    }

    /// What `describe` says of the object written `written`, for a list: none for one whoever
    /// this is for may not see, or that's gone. One that can't be reached now is left out with a
    /// trace, so a short list never hides why. Cancelling stops the list.
    private func listed(_ written: String, _ describe: () async throws -> ObjectDescription) async throws
        -> ObjectDescription?
    {
        do {
            return try await describe()
        } catch let cancelled as CancellationError {
            throw cancelled
        } catch is NotAllowed {
            return nil
        } catch ObjectToolError.unknownHandle {
            return nil
        } catch {
            actorSystem.log.warning(
                "An object couldn't describe itself, so it isn't listed",
                metadata: ["object": .string(written), "problem": .string("\(error)")])
            return nil
        }
    }

    /// `objects` by id, once each, as each describes itself.
    private func described(_ objects: [DynamicObject]) async throws -> [ObjectID: ObjectDescription] {
        var described: [ObjectID: ObjectDescription] = [:]
        for object in objects {
            let discoverable = try DiscoverableObject.resolve(id: object.id, using: actorSystem)
            guard let description = try await listed(object.id.description, { try await discoverable.describe() })
            else { continue }
            let id = id(of: discoverable, type: description.type)
            made[id] = object
            described[id] = description
        }
        return described
    }

    /// An object's properties and actions, with actor references shown as handles.
    func describe(_ handle: ObjectID) async throws -> DiscoveryJSON {
        let description = try await described(handle)
        return Self.presentingReferences(try DiscoveryJSON(encoding: description))
    }

    /// Runs an action. The Mac's objects are guarded by macOS's own permissions,
    /// which ask the user the first time an app is used; Turgai doesn't ask again.
    func invoke(_ handle: ObjectID, action name: String, arguments text: String?) async throws -> DiscoveryJSON {
        do {
            let result = try await perform(handle, action: name, arguments: text)
            actorSystem.log.info(
                "Object call",
                metadata: [
                    "object_id": .string(handle.description), "action": .string(name), "arguments": .string(text ?? ""),
                ]
            )
            return result
        } catch {
            actorSystem.log.info(
                "Object call failed",
                metadata: [
                    "object_id": .string(handle.description), "action": .string(name), "arguments": .string(text ?? ""),
                    "error": .string(String(describing: error)),
                ]
            )
            throw error
        }
    }

    /// What an object says it is and does.
    func described(_ handle: ObjectID) async throws -> ObjectDescription {
        if (agents + itself).contains(where: { $0.id == handle }) { return Agent.describe() }
        return try await call(handle) { try await $0.describe() }
    }

    // MARK: Contracts

    /// Each type's contract, read from the description it was read from: read again when that
    /// changes, as code changing does.
    private var contracts: [ObjectTypeName: (description: ObjectDescription, contract: ObjectContract)] = [:]

    /// The contract of what `description` describes.
    private func contract(of description: ObjectDescription) -> ObjectContract? {
        let type = ObjectTypeName(rawValue: description.type)
        if let read = contracts[type], read.description == description { return read.contract }
        let contract: ObjectContract
        do {
            contract = try ObjectContract(description)
        } catch {
            // Its description doesn't read as Swift: it's left out of what conforms, with a trace.
            actorSystem.log.warning(
                "An object's contract couldn't be read",
                metadata: ["type": .string(description.type), "problem": .string(error.description)])
            return nil
        }
        contracts[type] = (description, contract)
        return contract
    }

    /// The objects here conforming to `name`, by id, in order: what an argument of `any` of it
    /// chooses from. Its requirements are those the type declaring it declares; an object conforms
    /// when its code says so and it takes them.
    func conforming(to name: ObjectProtocolName) async throws -> [ObjectID] {
        let yours = try await runtimeObjects()
        var handles = yours.keys.sorted()
        for entry in try await entries() {
            let handle = listed(entry)
            if !handles.contains(handle) { handles.append(handle) }
        }
        var contracts: [(handle: ObjectID, contract: ObjectContract)] = []
        for handle in handles {
            let description = if let given = yours[handle] { given } else { try await listedDescription(handle) }
            if let description, let contract = contract(of: description) {
                contracts.append((handle, contract))
            }
        }
        guard let requirements = contracts.lazy.compactMap({ $0.contract.protocols[name] }).first else { return [] }
        return contracts.filter { $0.contract.conforms(to: name, requiring: requirements) }.map(\.handle).sorted()
    }

    /// For each protocol an action's arguments take an object conforming to, as code writes it,
    /// `any Shop.RefundManager`, the objects here that do.
    func choices(for input: DiscoveryJSON?) async throws -> [String: [ObjectID]] {
        guard case .object(let properties)? = input?["properties"] else { return [:] }
        var choices: [String: [ObjectID]] = [:]
        for property in properties.values {
            guard let written = property.swiftType, written.hasPrefix("any "), choices[written] == nil else { continue }
            choices[written] = try await conforming(to: ObjectProtocolName(rawValue: String(written.dropFirst(4))))
        }
        return choices
    }

    private func perform(_ handle: ObjectID, action name: String, arguments text: String?) async throws -> DiscoveryJSON
    {
        let description = try await described(handle)
        guard let action = description.actions[name] else {
            throw ObjectToolError.unknownAction(
                name, on: handle.description, available: description.actions.keys.sorted())
        }
        let given = try Self.arguments(text, schema: action.input)
        let missing = Self.missingArguments(given, schema: action.input)
        guard missing.isEmpty else {
            throw ObjectToolError.missingArguments(
                "\(description.type).\(name)", missing: missing,
                unexpected: Self.unexpectedArguments(given, schema: action.input))
        }
        let arguments = try await translate(given, schema: action.input, reference: resolveHandle)
        let result: DiscoveryJSON
        do {
            if let made = try await madeObject(handle) {
                let answer = try await call(handle) { _ in try await made.respond(name, arguments: arguments) }
                printed = answer.printed
                result = answer.reply
            } else {
                printed = []
                result = try await call(handle) { try await $0.invoke(name, arguments: arguments) }
            }
        } catch DiscoveryError.invalidArgument(let argument, let reason) {
            throw ObjectToolError.invalidArgument(
                "\(description.type).\(name)", argument: argument,
                reason: try Self.explanation(of: reason, for: argument, given: given, schema: action.input),
                usage: action.description)
        }
        return try await translate(result, schema: action.output, reference: mintHandle)
    }

    /// Reads a property, with actor references shown as handles.
    func read(_ handle: ObjectID, property: String) async throws -> DiscoveryJSON {
        let description = try await described(handle)
        let value = try await call(handle) { try await $0.read(property: property) }
        return try await translate(value, schema: description.properties[property], reference: mintHandle)
    }

    // MARK: Ids

    /// The id `object`, of `type`, is shown by: one checked in here as it was listed; a dynamic
    /// object's own, its virtual actor's; and otherwise the id the system has for it, which an
    /// action returned, valid while it lives.
    private func id(of object: DiscoverableObject, type: String) -> ObjectID {
        let id: ObjectID
        if let listed = checkedIn[object.id] {
            id = listed
        } else if DynamicObject.identity(of: object.id) != nil, let virtual = object.id.virtualActorID {
            id = .virtual(virtual)
        } else {
            id = object.id.virtualActorID.map(ObjectID.virtual) ?? .actor(object.id, type: nil)
            let typeName = ObjectTypeName(rawValue: type)
            if !returned[typeName, default: []].contains(id) { returned[typeName, default: []].append(id) }
        }
        return showing(id, object)
    }

    /// `object` shown as `id`: how it's written, which reads back as it.
    private func showing(_ id: ObjectID, _ object: DiscoverableObject) -> ObjectID {
        objects[id] = object
        return id
    }

    /// The id of an object listed here, as its entry has it.
    private func listed(_ entry: ObjectEntry) -> ObjectID {
        showing(entry.id, entry.object)
    }

    /// The objects listed, as the catalog last listed them, by id.
    private var checkedIn: [ClusterSystem.ActorID: ObjectID] = [:]

    /// The type of the object an action returned with `id`, if one did.
    private func returnedType(of id: ObjectID) -> ObjectTypeName? {
        returned.first { $0.value.contains(id) }?.key
    }

    /// The objects of `type` actions returned: what its tools choose from.
    private func returned(_ type: ObjectTypeName) -> [ObjectID] {
        returned[type] ?? []
    }

    /// The roots this session can see: its space's objects made by name, the agents it can ask, and
    /// the built-in objects installed in the space. By id, which is the same in every run, so each
    /// gets the same handle in every session, including the summary shown to the model.
    private func entries() async throws -> [ObjectEntry] {
        let entries = (try await spaceObjects.held() + agents + builtIns).sorted { $0.id < $1.id }
        checkedIn = Dictionary(entries.map { ($0.object.id, $0.id) }) { first, _ in first }
        return entries
    }

    /// The object with `id`. One of the directory's works without listing first, since the model
    /// may know it from the turn's summary; a name's id is lowercase, and models often capitalize
    /// names, such as `Ann` for `ann`.
    /// The id of the object the model wrote `written` for: one it was shown, as it was written,
    /// or the same with other capitals. Text becomes an id here, once, as it comes in.
    package func id(written: String) async throws -> ObjectID {
        guard let id = try await known(written: written) else { throw ObjectToolError.unknownHandle(written) }
        return id
    }

    /// The object `written` names, as it was met or is listed here: none when nothing is known by
    /// it.
    func known(written: String) async throws -> ObjectID? {
        func met() -> ObjectID? {
            objects.keys.first { $0.description == written }
                ?? objects.keys.first { $0.description.lowercased() == written.lowercased() }
        }
        if let id = met() { return id }
        for entry in try await entries() { _ = self.listed(entry) }
        return met()
    }

    /// The object code named `name`: one met or listed here, or one code made under it, which the
    /// directory doesn't list.
    private func id(named name: String) async throws -> ObjectID {
        let written = ObjectNames.handle(for: name)
        if let id = try await known(written: written) { return id }
        guard
            let made = try await spaceObjects.existing(ObjectIdentity(rawValue: written)),
            let virtual = made.id.virtualActorID
        else { throw ObjectToolError.unknownHandle(written) }
        let id = ObjectID.virtual(virtual)
        self.made[id] = made
        return showing(id, try DiscoverableObject.resolve(id: made.id, using: actorSystem))
    }

    /// The object met with `id`.
    private func object(_ id: ObjectID) async throws -> DiscoverableObject {
        if let object = objects[id] { return object }
        for entry in try await entries() { _ = self.listed(entry) }
        guard let object = objects[id] else { throw ObjectToolError.unknownHandle(id.description) }
        return object
    }

    // MARK: Making objects

    /// A new object named `name` that does `task`, to write: landed on its code page, with an
    /// empty actor as its code, or, being written already, with its code as it was written. It's made once code written there builds; until then there's no
    /// object. From the code pages `under`, its page opens on top of theirs.
    func make(_ name: String, described task: String, under: [CodeTarget] = []) async throws -> CodeOpening {
        if let existing = try await madeObject(named: name) {
            throw ObjectRefused.exists(existing.handle.description, type: try await existing.object.source.type)
        }
        let handle = ObjectNames.handle(for: name)
        let type = Self.typeName(of: name)
        // One being written already is gone back to, with its code as it was written.
        if drafts[handle] == nil { drafts[handle] = .new(NewObject(name: name, purpose: task, type: type), code: nil) }
        return CodeOpening(.unmade(handle), under: under)
    }

    /// `code` written as the whole code of `target`: written whole as often as it takes until it's
    /// made, as there's nothing yet to change; changed piece by piece once it is. No code writes
    /// nothing.
    func write(_ code: String, to target: CodeTarget) async throws -> CodeChange {
        let target = try await current(target)
        guard case .unmade = target else { throw CodeChangeRefused.hasCode(target) }
        guard !code.allSatisfy(\.isWhitespace) else { throw CodeChangeRefused.nothingWritten(target) }
        return try await apply(code, to: target, from: nil)
    }

    /// The code of `target` as it is now changed by `change`. One that can't be made changes
    /// nothing; one that quotes what isn't there says where the code is most like it.
    func edit(_ change: CodeEdit, in target: CodeTarget) async throws -> CodeChange {
        let target = try await current(target)
        let code = try await code(of: target)
        let edited: String
        do {
            edited = try change.applied(to: code).code
        } catch {
            // As an editor shows it: the place in the code most like what was quoted.
            let closest = error == .notFound ? CodeEdit.closest(to: change.old, in: code) : nil
            throw CodeChangeRefused.quote(target, error, closest: closest)
        }
        return try await apply(edited, to: target, from: code)
    }

    /// `target` as it is now: one that was being written and has since been made is the object.
    private func current(_ target: CodeTarget) async throws -> CodeTarget {
        guard case .unmade(let handle) = target, !isNew(handle) else { return target }
        return .object(try await id(written: handle))
    }

    /// The code of `target` as it's being written: what didn't build yet, or what it runs.
    private func code(of target: CodeTarget) async throws -> String {
        switch target {
        case .object(let handle):
            if case .change(_, let code)? = drafts[handle.description] {
                code
            } else {
                try await dynamicObject(handle).source.code
            }
        case .unmade(let handle): try newObject(handle).draft.code
        }
    }

    /// The new object `handle` being written, and its draft.
    private func newObject(_ handle: String) throws -> (object: NewObject, draft: Draft) {
        guard let draft = drafts[handle], case .new(let object, _) = draft else { throw CodeChangeRefused.gone(handle) }
        return (object, draft)
    }

    /// Whether `handle` is a new object being written.
    private func isNew(_ handle: String) -> Bool {
        if case .new? = drafts[handle] { true } else { false }
    }

    /// `code` as the code of `target`: saved, or the object made, once it builds against what its
    /// code can use and, for a page, its page is drawn. Until then it's kept as it is, to change
    /// further. `before` is the code an edit changed: what was saved says where it changed.
    private func apply(_ code: String, to target: CodeTarget, from before: String?) async throws -> CodeChange {
        switch target {
        case .object(let handle): try await save(code, to: handle, from: before)
        case .unmade(let written): try await made(written, from: code)
        }
    }

    /// `code` saved as `handle`'s, once it builds and its page, if it's one, can be shown.
    private func save(_ code: String, to handle: ObjectID, from before: String?) async throws -> CodeChange {
        let object = try await dynamicObject(handle)
        let current = try await object.source
        // A change begun on code that has changed since isn't saved over it: it starts again from
        // the code as it is.
        let base: String? = if case .change(let base, _)? = drafts[handle.description] { base } else { nil }
        if let base, base != current.code {
            drafts[handle.description] = nil
            throw CodeChangeRefused.changedMeanwhile(.object(handle))
        }
        // What it holds and takes, before and after, read before anything's saved.
        let shapeBefore = try ObjectShape(current)
        var shapeAfter: ObjectShape?
        let wrong: String?
        switch try await built(code, as: current.type) {
        case .failure(let problems):
            wrong = problems.description
        case .success(let source):
            shapeAfter = try ObjectShape(source)
            try await replace(handle, with: source)
            // A page that can't be shown isn't saved: its code goes back to what it was, and so
            // it does when its page can't be read at all, which fails the save.
            let notShown: String?
            do {
                notShown = try await pageNotShown(object)
            } catch {
                try await replace(handle, with: current)
                throw error
            }
            if notShown != nil { try await replace(handle, with: current) }
            wrong = notShown.map { "its page can't be shown: \($0)" }
        }
        if let wrong {
            drafts[handle.description] = .change(base: base ?? current.code, code: code)
            return .notSaved(handle, wrong: wrong)
        }
        drafts[handle.description] = nil
        let said = Self.changes(
            from: shapeBefore, to: shapeAfter, now: try await currentValues(handle))
        // As an editor shows it: the place it changed, as it is now.
        return .saved(handle, said: said, place: before.map { CodeEdit.changed(from: $0, to: code) })
    }

    /// The object `written` made with `code`, once it builds and its page, if it's one, can be
    /// shown.
    private func made(_ written: String, from code: String) async throws -> CodeChange {
        let object = try newObject(written).object
        drafts[written] = .new(object, code: code)
        let source: Script
        switch try await built(code, as: object.type) {
        case .failure(let problems): return .notMade(written, wrong: problems.description)
        case .success(let built): source = built
        }
        // What it holds and takes, read before it's made.
        let shape = try ObjectShape(source)
        let handle: ObjectID
        do {
            handle = try await create(object.name, described: object.purpose, spec: .new(source))
        } catch {
            return .notMade(written, wrong: Self.problem(error))
        }
        // One whose page can't be shown isn't made.
        if let notShown = try await pageNotShown(handle) {
            _ = try await remove(handle)
            return .notMade(written, wrong: "its page can't be shown: \(notShown)")
        }
        drafts[written] = nil
        let said = Self.changes(
            from: nil, to: shape, now: try await currentValues(handle))
        return .made(handle, said: said)
    }

    /// What a change to an object's code says, and where it goes: it stays on its code page, or,
    /// saved or made from another code page, goes back to the one just below its own, of those
    /// `under`. One made is offered with the others from then on.
    func answer(_ change: CodeChange, under: [CodeTarget]) async throws -> CallReturn {
        /// Done on `handle`'s code page: opened from another, it's finished with, and closes.
        func done(_ text: String, on handle: String) -> CallReturn {
            guard let below = under.last else { return CallReturn(.text(text)) }
            return landing(text + " Back on \(below)'s code page.", on: .code(below, under: Array(under.dropLast())))
                .closing([ObjectAddress.code(.unmade(handle), under: under).address])
        }
        return switch change {
        case .saved(let handle, let said, let place):
            done("Saved \(handle): \(said)." + (place.map { "\n" + $0 } ?? ""), on: "\(handle)")
        case .made(let handle, let said):
            done(
                "Made \(handle): \(said). Use it now, and check what it gives, before you say it works.",
                on: "\(handle)"
            ).offering(try await ObjectTools(session: self).offered())
        case .notSaved(let handle, let wrong): CallReturn(.text("\(handle) isn't saved yet: \(wrong)"))
        case .notMade(let written, let wrong): CallReturn(.text("\(written) isn't made yet: \(wrong)"))
        }
    }

    /// `code` as Swift for the actor `type`, checked against what it can use: what's wrong, each
    /// at its line, when it doesn't build.
    private func built(_ code: String, as type: String) async throws -> Result<Script, BuildProblems> {
        let others = try await others(except: type)
        do {
            let source = try Script(code: code, type: type, uses: others.uses)
            let problems = await ScriptInstance.problems(in: source)
            return problems.isEmpty
                ? .success(source)
                : .failure(BuildProblems(text: problems.map { $0.written(in: code) }.joined(separator: "\n")))
        } catch {
            return .failure(BuildProblems(text: error.written(in: code)))
        }
    }

    /// What's wrong with code that doesn't build, in words.
    struct BuildProblems: Error, CustomStringConvertible {
        let text: String
        var description: String { "it doesn't build:\n\(text)" }
    }

    /// An object's code page: what it's for, how it last failed, how the runtime runs it, its code
    /// now, and what its code can use, each by name; its links show one of those in full, write
    /// and change its code, and make or change another object its code uses, on a code page on top
    /// of this one, as a function calls another. `under` are the code pages below it, from the
    /// bottom.
    func codePage(of target: CodeTarget, under: [CodeTarget] = []) async throws -> ToolPage {
        let type: String
        let description: String?
        var parts: [String] = []
        let code: String
        switch target {
        case .object(let handle):
            let object = try await dynamicObject(handle)
            let current = try await object.source
            type = current.type
            description = Self.given(try await described(handle).description)
            if case .failing(let failure) = try await object.health {
                parts.append("It last failed: \(failure.written)")
            }
            if case .change(_, let draft)? = drafts[handle.description] {
                code =
                    "Its code now, not saved yet:\n```swift\n\(draft)\n```"
                    + Self.codeChanges(from: current.code, to: draft, saying: "Changed since it was saved")
            } else {
                code = "Its code now:\n```swift\n\(current.code)\n```"
            }
        case .unmade(let handle):
            let new = try newObject(handle)
            type = new.object.type
            description = Self.given(new.object.purpose)
            code = "Its code now, not made yet:\n```swift\n\(new.draft.code)\n```"
        }
        let others = try await others(except: type)
        let declared = others.declared
        parts.insert("`actor \(type)`" + (description.map { ": \($0)" } ?? ""), at: 0)
        parts.append("How the runtime runs it:\n" + ObjectWriter.runtime.map { "- \($0)" }.joined(separator: "\n"))
        parts.append(RuntimeMacros.declared)
        parts.append(code)
        if !others.protocols.isEmpty {
            parts.append("Protocols its code can conform to:\n" + others.protocols.joined(separator: "\n"))
        }
        // Where learning starts: what nothing else here names. The rest is reached by opening
        // what names it.
        let protocols = Set(others.uses.protocolsNamed.map(\.name))
        // The objects here, each by its type and its id, which is how code reaches it.
        let here = declared.compactMap { thing -> (name: String, line: String)? in
            let ids = others.uses.ids(of: thing.name).map { "\"\($0.rawValue)\"" }
            guard !ids.isEmpty else { return nil }
            // The one of its kind is called on its type: no id to name.
            if others.uses.only.contains(thing.name) {
                return (thing.name, "- `\(thing.name)`" + (thing.summary.isEmpty ? "" : ": \(thing.summary)"))
            }
            return (
                thing.name,
                "- `\(thing.name)`, id \(ids.joined(separator: ", "))" + (thing.summary.isEmpty ? "" : ": \(thing.summary)")
            )
        }
        if !here.isEmpty { parts.append("Objects here:\n" + here.map(\.line).joined(separator: "\n")) }
        let listed = Set(here.map(\.name))
        let starting = Self.starting(declared, besides: others.protocols).filter {
            !protocols.contains($0.name) && !listed.contains($0.name)
        }
        if !starting.isEmpty {
            parts.append(
                "What its code can use:\n"
                    + starting.map { "- `\($0.name)`" + ($0.summary.isEmpty ? "" : ": \($0.summary)") }
                    .joined(separator: "\n"))
        }
        var links: [any HailCore.Tool] = []
        if !declared.isEmpty {
            links.append(try ExplainDeclarationTool(session: self, type: type))
        }
        links.append(
            ToolPageLink(
                name: "read_code", description: "Show the object's code as it is now.",
                address: ObjectAddress.code(target, under: under).address))
        // Written whole until it's made; changed piece by piece after.
        if case .unmade = target { links.append(WriteCodeTool(session: self, target: target, under: under)) }
        links.append(EditCodeTool(session: self, target: target, under: under))
        // Another object, on top; one whose code page is open already, this one too, is gone back
        // to.
        links.append(
            try EditObjectTool(
                session: self, objects: try await yourObjects(), writing: writing(), under: under + [target]))
        links.append(try CreateObjectTool(session: self, under: under + [target]))
        return .text(parts.joined(separator: "\n\n"), links: links)
    }

    /// One thing the code of `type` can use, in full, with the others it names, to show next.
    func declaration(_ name: String, besides type: String) async throws -> String {
        let declared = try await others(except: type).declared
        guard let found = declared.first(where: { $0.name == name }) else {
            throw ObjectRefused.noDeclaration(name)
        }
        let next = declared.filter { $0.name != name && Self.names(found.words, $0.name) }
        return found.words
            + (next.isEmpty ? "" : "\n\nIt names: " + next.map { "`\($0.name)`" }.joined(separator: ", "))
    }

    /// What of `declared` nothing else names, in `declared` or in `besides`: where following what each
    /// names starts. Whatever no start leads to, as things naming only each other do, starts too.
    static func starting(_ declared: [Declared], besides: [String]) -> [Declared] {
        let named: (Declared) -> Bool = { thing in
            besides.contains { names($0, thing.name) }
                || declared.contains { $0.name != thing.name && names($0.words, thing.name) }
        }
        var starts = declared.filter { !named($0) }
        // What the starts, and the protocols, lead to.
        var reached = Set(starts.map(\.name))
        var next = besides + starts.map(\.words)
        while let words = next.popLast() {
            for thing in declared where !reached.contains(thing.name) && names(words, thing.name) {
                reached.insert(thing.name)
                next.append(thing.words)
            }
        }
        starts += declared.filter { !reached.contains($0.name) }
        return declared.filter { thing in starts.contains { $0.name == thing.name } }
    }

    /// Whether `text` names `name` as a word of its own, not inside a longer one.
    private static func names(_ text: String, _ name: String) -> Bool {
        var rest = text[...]
        while let range = rest.range(of: name) {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            let edge: (Character?) -> Bool = { $0.map { !($0.isLetter || $0.isNumber || $0 == "_") } ?? true }
            if edge(before) && edge(after) { return true }
            rest = text[range.upperBound...]
        }
        return false
    }
}

extension ObjectSession {
    /// Shares `handle` with `audience` as far as `level`, or takes their access away: on behalf of
    /// whoever the turn is for, in the space they came in through. Only one who may change it does.
    func share(_ handle: ObjectID, with audience: SharingAudience, _ level: SharingLevel) async throws {
        let object = try await dynamicObject(handle)
        guard let chain = CallChain.current else { throw CallOnBehalfOfNoOne(actor: handle.callActor) }
        do {
            try await object.share(with: audience.audience(in: try SpaceID(chain.scope.space)), level.access)
        } catch let refused as NotAllowed {
            throw ObjectRefused.notAllowed(refused.description)
        }
    }

    /// An object made here, to change: landed on its code page, where its Swift is changed and
    /// saved. Changed from the code pages `under`, its page opens on top of theirs, and saving it
    /// goes back to the one just below.
    func edit(_ target: CodeTarget, under: [CodeTarget] = []) async throws -> CodeOpening {
        let target = try await current(target)
        switch target {
        case .object(let handle): _ = try await dynamicObject(handle)
        case .unmade(let handle): _ = try newObject(handle)
        }
        return CodeOpening(target, under: under)
    }

    /// The objects being written that aren't made yet, by the handles they'll have.
    func writing() -> [String] {
        drafts.keys.filter(isNew).sorted()
    }

    /// The objects that exist here but `type`, as code written here meets them: one spec, read
    /// from each object's description, which the code imports, and which the writer is told in
    /// words, so what it's told is what its code is checked and run against.
    struct Others {
        /// Each object in a few lines: the name code reaches it by and its type, what it is, its
        /// methods, what it publishes and its events. Words, never code to copy.
        var declarations: [String] = []
        /// The spec, as the module the code imports, and the names objects are reached by.
        var uses = Uses.nothing
        /// Each tool function code can call, in a few lines: as code calls it, and what it does.
        var tools: [String] = []
        /// Everything code can use, each by the name it's written by: objects, tool functions and
        /// value types, as a code page lists them and `explain_declaration` explains them.
        var declared: [Declared] = []
        /// The protocols any object may conform to, each what it is and what it requires, in full:
        /// a code page's section of their own.
        var protocols: [String] = []
    }

    /// One thing code can use: the name code writes it by, what it is in a line, and in full.
    struct Declared {
        let name: String
        let summary: String
        let words: String
    }

    func others(except type: String) async throws -> Others {
        // Those made here are described once, as they're listed.
        let yours = try await runtimeObjects()
        var handles = Set(yours.keys)
        // Its own agent too: the object written isn't the agent, and may ask it.
        for entry in try await entries() + itself { handles.insert(listed(entry)) }
        var objects: [Uses.Object] = []
        var existing: [ObjectIdentity: String] = [:]
        // The types whose objects are virtual actors: the same object, by the same id, after every
        // restart, so code names them by id, keeps them and follows them.
        var lasting: Set<String> = []
        var summaries: [String: String] = [:]
        var descriptions: [String: ObjectDescription] = [:]
        for handle in handles.sorted() {
            let found = if let given = yours[handle] { given } else { try await listedDescription(handle) }
            guard let description = found, description.type != type else { continue }
            let typeName = description.type
            // What it publishes is read, never written: what isn't `private`, as Swift reads another
            // actor's property.
            // Code reaches by id, `Type(id:)`, what has one that lasts: a virtual actor's.
            // A built-in object is the one of its kind in its space: what it does is called on its
            // type, with no id. It's an object all the same, held by its id where code reads what
            // it publishes or follows it.
            let only = builtIns.contains { listed($0) == handle }
            if case .virtual = handle {
                existing[ObjectIdentity(rawValue: handle.name)] = typeName
                lasting.insert(typeName)
            }
            // One actor per type: every object of it is a constant of that type.
            guard !objects.contains(where: { $0.type == typeName }) else { continue }
            objects.append(Uses.Object(description: description, publishes: true, only: only))
            summaries[typeName] = Self.given(description.description)
            descriptions[typeName] = description
        }
        // Types no object is of yet: what an object made with `Type()` will be, reached by no name.
        for (unmade, description) in (try await making { try await $0.unmadeTypes() }).sorted(by: {
            $0.key < $1.key
        })
        where unmade != type && !objects.contains(where: { $0.type == unmade }) {
            // An object code makes is a virtual actor.
            objects.append(Uses.Object(description: description, publishes: true))
            lasting.insert(unmade)
            summaries[unmade] = Self.given(description.description)
        }
        // The object being written declares its own types: they aren't declared for it again.
        // The tools this node has, which code calls as `Tools.<tool>.<function>`.
        let tools = actorSystem.toolsAPI.tools
        let interface = Uses.interface(of: objects, tools: tools, except: type)
        var others = Others(uses: Uses(interface: interface, objects: existing, lasting: lasting))
        for tool in tools.sorted(by: { $0.name < $1.name }) {
            for function in tool.functions.sorted(by: { $0.name < $1.name }) {
                guard let call = Uses.call(of: function) else { continue }
                var lines = ["- \(Uses.tools).\(tool.name).\(call)"]
                if let description = function.description { lines.append("  \(description)") }
                others.tools.append(lines.joined(separator: "\n"))
                others.declared.append(
                    Declared(
                        name: "\(Uses.tools).\(tool.name).\(function.name)", summary: function.description ?? "",
                        words: lines.joined(separator: "\n")))
            }
        }
        // In words, from the spec itself.
        for actor in interface.actors(events: [RuntimeMacros.event]) {
            // Each as the code that reaches it; a type no object is of yet, as the code that makes one;
            // one that doesn't last, which only a call gives, by its type.
            let reached = others.uses.ids(of: actor.name).map { "\(actor.name)(id: \"\($0)\")" }
            // The one of its kind, by its type alone: what it does is called on the type.
            let only = actor.answersOnType
            let written =
                only
                ? actor.name
                : !reached.isEmpty
                    ? reached.joined(separator: ", ")
                    : others.uses.lasting.contains(actor.name) ? "\(actor.name)(id:)" : actor.name
            var declaration = ["- \(written)"]
            if let summary = summaries[actor.name] { declaration.append("  \(summary).") }
            // What it publishes and announces is read and followed on the object, held by its id.
            if only, !actor.properties.isEmpty || !actor.events.isEmpty, let held = reached.first {
                declaration.append("  Held as `\(held)` to read what it publishes and follow its events.")
            }
            // Each with what its parameters are, as its object says, in words.
            let takes = actor.methods.sorted { $0.key < $1.key }.map { name, method in
                ([(only ? "\(actor.name)." : "") + method.written(as: name)] + Self.parameterWords(descriptions[actor.name]?.actions[name]?.input))
                    .joined(separator: "\n")
            }
            if !takes.isEmpty { declaration.append("  Methods:\n" + takes.map { "    \($0)" }.joined(separator: "\n")) }
            let publishes = actor.properties.sorted { $0.key < $1.key }.map {
                "\($0.key): \($0.value) { get async throws }"
            }
            if !publishes.isEmpty {
                declaration.append("  Properties:\n" + publishes.map { "    \($0)" }.joined(separator: "\n"))
            }
            // What an object conforming to each protocol it declares takes.
            let protocols = actor.protocols.sorted { $0.key < $1.key }.map { name, requirements in
                "\(name): "
                    + requirements.sorted { $0.key < $1.key }.map { $0.value.written(as: $0.key) }.joined(
                        separator: "; ")
            }
            if !protocols.isEmpty {
                declaration.append("  Protocols:\n" + protocols.map { "    \($0)" }.joined(separator: "\n"))
            }
            let announces = actor.events.sorted { $0.key < $1.key }.map {
                "\($0.value.written), received by \(RuntimeMacros.handler(of: $0.key, in: actor.name))"
            }
            if !announces.isEmpty {
                declaration.append("  Events:\n" + announces.map { "    \($0)" }.joined(separator: "\n"))
            }
            others.declarations.append(declaration.joined(separator: "\n"))
            others.declared.append(
                Declared(
                    name: actor.name, summary: summaries[actor.name] ?? "", words: declaration.joined(separator: "\n")))
        }
        // The protocols any object may conform to, in full, in a section of their own; explained
        // by name, as anything its code can use is.
        others.protocols = others.uses.protocolsNamed.map(\.words)
        // The values they send and take, each by its name: its first line says what it is.
        for (name, words) in others.uses.protocolsNamed + others.uses.valuesNamed {
            let first = words.prefix { $0 != "\n" }
            let summary = first.firstRange(of: ": ").map { String(first[$0.upperBound...]) } ?? ""
            others.declared.append(Declared(name: name, summary: summary, words: words))
        }
        return others
    }

    /// What each parameter of an action is, one to a line under it, as its object says.
    static func parameterWords(_ input: DiscoveryJSON?) -> [String] {
        guard case .object(let properties)? = input?["properties"] else { return [] }
        return (Uses.parameters(of: input) ?? []).compactMap { parameter in
            guard case .string(let text)? = properties[parameter.name]?["description"], !text.isEmpty else {
                return nil
            }
            return "      \(parameter.name): \(text)"
        }
    }

    /// An object made here, now running `source`, and every object sharing its code.
    private func replace(_ handle: ObjectID, with source: Script) async throws {
        let identity = try await dynamicObject(handle).identity
        try await making { try await $0.update(identity, source: source) }
    }

    /// What an edit changed, in a line: the messages it now takes or no longer takes, and the data
    /// it now holds, with its value, or no longer holds.
    static func changes(from before: ObjectShape?, to after: ObjectShape?, now values: [String: DiscoveryJSON])
        -> String
    {
        let old = Set(before?.messages.map(\.written) ?? [])
        let new = after?.messages.map(\.written) ?? []
        let oldData = Set(before?.fields.map(\.name) ?? [])
        let newData = after?.fields.map(\.name) ?? []
        var parts: [String] = []
        let takes = new.filter { !old.contains($0) }
        if !takes.isEmpty { parts.append("it now takes " + takes.joined(separator: ", ")) }
        let gone = (before?.messages.map(\.written) ?? []).filter { !new.contains($0) }
        if !gone.isEmpty { parts.append("it no longer takes " + gone.joined(separator: ", ")) }
        let holds = newData.filter { !oldData.contains($0) }.map { "\($0): \((values[$0] ?? .null).inline)" }
        if !holds.isEmpty { parts.append("it now holds " + holds.joined(separator: ", ")) }
        let dropped = (before?.fields.map(\.name) ?? []).filter { !newData.contains($0) }
        if !dropped.isEmpty { parts.append("it no longer holds " + dropped.joined(separator: ", ")) }
        return parts.isEmpty ? "what it holds and takes is the same" : parts.joined(separator: "; ")
    }

    /// How an edit changed the code, line by line, so that a change inside a method, which what
    /// the object holds and takes doesn't show, is seen too: the lines gone, then those added.
    static func codeChanges(
        from before: String, to after: String, saying heading: String = "Its code changed", limit: Int = 12
    ) -> String {
        let difference = after.split(separator: "\n", omittingEmptySubsequences: false)
            .difference(from: before.split(separator: "\n", omittingEmptySubsequences: false))
        let lines = difference.compactMap { change -> String? in
            switch change {
            case .remove(_, let line, _):
                line.trimmed(while: { $0.isWhitespace && !$0.isNewline }).isEmpty
                    ? nil : "- " + line.trimmed(while: { $0.isWhitespace && !$0.isNewline })
            case .insert(_, let line, _):
                line.trimmed(while: { $0.isWhitespace && !$0.isNewline }).isEmpty
                    ? nil : "+ " + line.trimmed(while: { $0.isWhitespace && !$0.isNewline })
            }
        }
        guard !lines.isEmpty else { return "\nIts code is the same as before." }
        let shown = lines.prefix(limit).joined(separator: "\n")
        return "\n\(heading):\n" + shown
            + (lines.count > limit ? "\n(\(lines.count - limit) more lines changed)" : "")
    }

    /// What an object is, in a line, as an edit's changes are said: the data it holds, with its
    /// values, and the messages it takes.
    static func contents(of shape: ObjectShape?, now values: [String: DiscoveryJSON]) -> String {
        var parts: [String] = []
        let holds = (shape?.fields.map(\.name) ?? []).map { "\($0): \((values[$0] ?? .null).inline)" }
        if !holds.isEmpty { parts.append("it holds " + holds.joined(separator: ", ")) }
        let takes = shape?.messages.map(\.written) ?? []
        if !takes.isEmpty { parts.append("it takes " + takes.joined(separator: ", ")) }
        return parts.isEmpty ? "it holds and takes nothing" : parts.joined(separator: "; ")
    }

    /// What's wrong with code, as the writer reads it.
    static func problem(_ error: any Error) -> String {
        String(describing: error)
    }

    /// The actor's type for an object's name, from its handle, so every spelling of one object
    /// meets there: `coffee counter`, `coffee-counter` and `coffeeCounter` are `CoffeeCounter`.
    static func typeName(of name: String) -> String {
        ObjectNames.typeName(of: name)
    }

    /// Makes an object, linking its tools; returns its handle.
    private func create(_ name: String, described description: String? = nil, spec: Spec) async throws -> ObjectID {
        let object = try await making { directory in
            try await directory.held(try await directory.create(name: name, description: description, spec: spec))
        }
        actorSystem.log.info("Created object", metadata: ["name": .string(name)])
        let handle = id(
            of: try DiscoverableObject.resolve(id: object.id, using: actorSystem), type: try await object.source.type)
        made[handle] = object
        return handle
    }

    /// An object's values now, all of them.
    func values(_ handle: ObjectID) async throws -> String {
        try Self.text(.object(try await currentValues(handle)))
    }

    /// An object's values now, by name, to say what an action changed: an object it holds is
    /// shown with what that object holds, so a change inside it is a change.
    package func values(of handle: ObjectID) async throws -> [String: DiscoverableActors.JSONValue] {
        let description = try await described(handle)
        var values: [String: DiscoveryJSON] = [:]
        for name in description.properties.keys {
            let value = try await call(handle) { try await $0.read(property: name) }
            values[name] = try await translate(value, schema: description.properties[name]) { reference in
                let minted = try await self.mintHandle(reference)
                guard case .string(let written) = minted, let id = try await self.known(written: written) else {
                    return minted
                }
                let object = try await self.object(id)
                return .string("`\(id)`, " + (try await Card.inside(object)))
            }
        }
        return values
    }

    /// The card of the object listed by `handle`, among those whoever asks may read: none when it
    /// isn't one of them.
    public func card(named handle: String) async throws -> Card? {
        let listed = builtIns + agents + (try await spaceObjects.held())
        guard let entry = listed.first(where: { $0.id.description == handle }) else { return nil }
        return try await card(entry.id)
    }

    /// The card a person reads for `handle`: a made object's own, read from it; a built-in one's,
    /// or a bot's, what it says it is and holds.
    public func card(_ handle: ObjectID) async throws -> Card {
        if let made = try await madeObject(handle) { return try await made.card }
        return try Card(try await described(handle), values: try await currentValues(handle))
    }

    /// An object's values now, by name.
    private func currentValues(_ handle: ObjectID) async throws -> [String: DiscoveryJSON] {
        let description = try await described(handle)
        var values: [String: DiscoveryJSON] = [:]
        for name in description.properties.keys {
            values[name] = try await read(handle, property: name)
        }
        return values
    }

    /// Uses one of your objects: what it holds now, with its actions as the tools it lands on.
    func use(_ handle: ObjectID) async throws -> CallReturn {
        let described = try await described(handle)
        let type = described.type
        // One that publishes nothing says so: empty braces read as "it has none", of whatever its
        // actions list.
        var lines =
            described.properties.isEmpty
            ? ["\(type) `\(handle)` holds nothing to read: use its actions."]
            : ["\(type) `\(handle)` now:", try await values(handle)]
        if case .failing(let failure)? = try await madeObject(handle)?.health {
            lines.append("Last failed: \(failure.written)")
        }
        lines += try await notFollowing(handle)
        return landing(lines.joined(separator: "\n"), on: .object(handle: handle))
    }

    /// An object's first page: enough identity and state to choose an action. Its action schemas
    /// are linked from the page instead of repeated in its text.
    func open(_ handle: ObjectID) async throws -> String {
        let description = try await described(handle)
        var lines = ["\(description.type) (id `\(handle)`)"]
        if let summary = Self.given(description.description) { lines.append(summary) }

        let current = try await values(handle)
        if current != "{}" { lines.append("Current values:\n" + current) }
        if case .failing(let failure)? = try await madeObject(handle)?.health {
            lines.append("Last failed: \(failure.written)")
        }
        lines += try await notFollowing(handle)

        if !description.actions.isEmpty {
            var actions: [String] = []
            let returnedType = returnedType(of: handle)
            for (name, action) in description.actions.sorted(by: { $0.key < $1.key }) {
                // One an action returned is used through its type's tools.
                let tool = ActionNaming.byHandle.name(returnedType?.rawValue ?? handle.description, name)
                actions.append("- \(tool)" + (Self.given(action.description).map { ": \($0)" } ?? ""))
            }
            lines.append("Actions:\n" + actions.joined(separator: "\n"))
        }
        link(.objectContents(handle))
        return lines.joined(separator: "\n\n")
    }

    /// What a made object should follow and doesn't, as it may not read it, waiting or refused: a
    /// line each.
    private func notFollowing(_ handle: ObjectID) async throws -> [String] {
        guard let made = try await madeObject(handle) else { return [] }
        return try await made.notFollowing.map {
            switch $0.why {
            case .waiting:
                "Not following `\($0.field)` yet: it waits for its owner to allow it to read the object it holds."
            case .notAllowed:
                "Not following `\($0.field)`: its owner didn't allow it to read the object it holds."
            }
        }
    }

    /// The object made here that `name` is the handle of, written as its handle or as its name.
    /// A handle of an object made elsewhere can't be defined.
    private func madeObject(named name: String) async throws -> (handle: ObjectID, object: DynamicObject)? {
        for written in [ObjectNames.handle(for: name), name] {
            guard let handle = try await known(written: written), let made = try await madeObject(handle) else {
                continue
            }
            return (handle, made)
        }
        return nil
    }

    /// Text that was given: `nil` for missing or blank.
    /// A description as given, without the full stop it ends with, for a line that goes on after
    /// it; `nil` when there's none.
    private static func given(_ text: String?) -> String? {
        let text = text?.trimmed() ?? ""
        let given = text.hasSuffix(".") ? String(text.dropLast()) : text
        return given.isEmpty ? nil : given
    }

    /// The objects here as tools: each one's to read it, and each of its actions, the ones made for
    /// you first, then the rest.
    /// The tool list is the list of objects, all of them: a runtime too big for a model's context
    /// is one that model doesn't fit.
    /// The built-in objects and the ones made for you, each a tool that opens it: offered from the
    /// start, as the node's own tools are, so none has to be found before it's used. What each does
    /// is offered once it's open.
    public func objectLinks() async throws -> [any HailCore.Tool] {
        var handles = builtIns.sorted(by: { $0.id < $1.id }).map { listed($0) }
        for handle in try await yourObjects() where !handles.contains(handle) { handles.append(handle) }
        var tools: [any HailCore.Tool] = []
        for handle in handles { tools.append(try await pageLink(handle)) }
        return tools
    }

    public func objectTools() async throws -> [any HailCore.Tool] {
        let handles = try await handles()
        var tools: [any HailCore.Tool] = []
        for handle in handles {
            tools.append(try await pageLink(handle))
            tools += try await actionTools(of: handle, naming: .asObject)
        }
        return tools
    }

    /// Every object here, by its handle: the ones made for you first, then the rest.
    func handles() async throws -> [ObjectID] {
        var handles = try await yourObjects()
        for entry in try await entries() {
            let handle = listed(entry)
            if !handles.contains(handle) { handles.append(handle) }
        }
        return handles
    }

    /// The tool that reads an object: what it holds now, and what it takes, after which its actions
    /// are offered. One an action returned is read through its type's tool.
    private func pageLink(_ handle: ObjectID) async throws -> any HailCore.Tool {
        if let type = returnedType(of: handle) {
            return try TypedReadTool(session: self, type: type.rawValue, among: returned(type))
        }
        let described = try await described(handle)
        return ObjectReadTool(
            session: self, handle: handle, type: described.type, purpose: Self.given(described.description))
    }

    /// Removes an object made with create, for good.
    func remove(_ handle: ObjectID) async throws {
        let identity = try await dynamicObject(handle).identity
        try await making { try await $0.remove(identity) }
        made[handle] = nil
        objects[handle] = nil
    }

    /// Runs `body` on the directory where objects are made. Its failures are kept as they are, for
    /// each effect to say in its own terms.
    private func making<Result: Sendable>(_ body: (DynamicObjects) async throws -> Result) async throws -> Result {
        try await body(spaceObjects)
    }

    /// The object behind `handle`, if it was made with create.
    /// The object behind `handle`, if it was made here: one checked in as what it is, so no other
    /// object is ever called as one.
    private func dynamicObject(_ handle: ObjectID) async throws -> DynamicObject {
        // One code named by its id is reached by it too.
        if try await madeObject(handle) == nil, case .virtual = handle {
            if let named = try await spaceObjects.existing(
                ObjectIdentity(rawValue: handle.name))
            {
                return named
            }
        }
        guard let made = try await madeObject(handle) else { throw ObjectRefused.notMadeHere(handle.description) }
        return made
    }

    /// The object behind `handle` as one made here, or `nil` for any other object.
    /// Why `object`'s page can't be shown now: none while it can, or when it isn't a page. Refused
    /// when its page can't be read at all.
    func pageNotShown(_ object: DynamicObject) async throws -> String? {
        switch try await object.page() {
        case .failed(let reason): reason
        case .shown, .notAPage: nil
        }
    }

    /// Why `handle`'s page can't be shown now: none while it can, or when it isn't a page made here.
    /// Refused when its page can't be read at all.
    func pageNotShown(_ handle: ObjectID) async throws -> String? {
        guard let made = try await madeObject(handle) else { return nil }
        return try await pageNotShown(made)
    }

    func madeObject(_ handle: ObjectID) async throws -> DynamicObject? {
        if let known = made[handle] { return known }
        let object = try await object(handle)
        // One the directory holds, made by name.
        let directory = spaceObjects
        guard let identity = try await directory.identity(of: object.id) else { return nil }
        let made = try await directory.held(identity)
        self.made[handle] = made
        return made
    }

    // MARK: Actions as tools

    /// Notes that the current result names an object, which links its tools.
    private func link(_ named: Named) {
        if !self.named.contains(named) { self.named.append(named) }
    }

    /// A result on an object's page: what it did, landed on the object. What it named is the
    /// page's to link, so it's let go.
    func landing(_ text: String, on address: ObjectAddress) -> CallReturn {
        named = []
        return .text(text, landing: address.address)
    }

    /// An object as it is now, to use: what it holds, and its actions.
    func usingPage(of handle: ObjectID) async throws -> ToolPage {
        try await linked(try await open(handle))
    }

    /// The current result, with the tools of what it named as its links. Taking it starts the
    /// next result's names.
    func page(_ text: String) async throws -> CallReturn {
        CallReturn(try await linked(text))
    }

    /// `text`, with the tools of what it named as its links. Taking them starts the next names.
    private func linked(_ text: String) async throws -> ToolPage {
        let named = self.named
        self.named = []
        var links: [any HailCore.Tool] = []
        for item in named {
            switch item {
            case .object(let handle):
                links.append(try await pageLink(handle))
            case .objectContents(let handle):
                links += try await actionTools(of: handle)
            case .action(let handle, let action):
                links += try await actionTools(of: handle).filter {
                    $0.name == ActionNaming.byHandle.name(handle.description, action)
                }
            }
        }
        return .text(text, links: links)
    }

    /// What an object does: a tool for each action, and one for its values. One an action returned
    /// is used through its type's tools, which take which one as their typed `object`.
    func actionTools(of handle: ObjectID, naming: ActionNaming = .byHandle) async throws -> [any HailCore.Tool] {
        var tools: [any HailCore.Tool] = []
        // One that isn't here for whoever this is for, such as a removed object, offers nothing.
        guard let description = try await listedDescription(handle) else { return [] }
        let receivers = returnedType(of: handle).map(returned)
        for (name, action) in description.actions.sorted(by: { $0.key < $1.key }) {
            do {
                let choices = try await choices(for: action.input)
                tools.append(
                    try ObjectActionTool(
                        session: self,
                        receiver: receivers.map { .typed(description.type, among: $0) } ?? .named(handle),
                        type: description.type, action: name, summary: action.description, input: action.input,
                        choices: choices,
                        naming: naming))
            } catch {
                actorSystem.log.warning(
                    "Object action has no usable schema",
                    metadata: [
                        "object_id": .string(handle.description), "action": .string(name), "error": .string("\(error)"),
                    ])
            }
        }
        return tools
    }

    /// The objects page: what they're for, the objects here, by handle, with what each does, and
    /// yours; its links are the tools to find and make objects, and a direct page link for each
    /// object. The handle belongs in the link, so opening an object takes no guessed arguments.
    func objectsPage(limit: Int = 20) async throws -> ToolPage {
        func text(_ value: DiscoveryJSON?) -> String? { if case .string(let text)? = value { text } else { nil } }
        func texts(_ value: DiscoveryJSON?) -> [String] {
            guard case .array(let values)? = value else { return [] }
            return values.compactMap { text($0) }
        }
        var lines = [ObjectTools.description]
        func line(_ entry: DiscoveryJSON) -> String {
            let actions = texts(entry["actions"])
            let events = texts(entry["events"])
            return "- id: `\(text(entry["object_id"]) ?? "")`; type: `\(text(entry["type"]) ?? "")`"
                + (Self.given(text(entry["description"])).map { " — \($0)" } ?? "")
                + (actions.isEmpty ? "" : ". Takes \(actions.joined(separator: ", ")).")
                + (events.isEmpty ? "" : "; events: \(events.joined(separator: ", "))")
        }
        if case .array(let listed) = try await list() {
            // Agents are objects too, listed apart: the same tools reach them.
            let agentIDs = Set(agents.map(\.id.description))
            let agentEntries = listed.filter { text($0["object_id"]).map(agentIDs.contains) ?? false }
            let entries = listed.filter { !(text($0["object_id"]).map(agentIDs.contains) ?? false) }
            if !entries.isEmpty {
                let more =
                    entries.count > limit ? ["…and \(entries.count - limit) more; search_objects finds them."] : []
                lines.append((["Available objects:"] + entries.prefix(limit).map(line) + more).joined(separator: "\n"))
            }
            if !agentEntries.isEmpty {
                lines.append((["Agents:"] + agentEntries.map(line)).joined(separator: "\n"))
            }
        }
        let madeHandles = try await runtimeObjects().keys.sorted()
        lines.append(
            madeHandles.isEmpty
                ? "No objects have been created for you yet. create_object makes a new one."
                : "Your objects: " + madeHandles.map(\.description).joined(separator: ", ") + ".")

        // Give each object its own no-argument link. A generic `use_object` call asks the model
        // to repeat a handle in an argument, creating a second way to open the same page and an
        // easy place to send the title under the wrong key.
        let directoryHandles = try await entries().map { listed($0) }
        let handles = Set(directoryHandles + madeHandles).sorted()
        var objectLinks: [any HailCore.Tool] = []
        for handle in handles { objectLinks.append(try await pageLink(handle)) }
        named = []
        let tools = try await ObjectTools(session: self).offered()
        // The root offers some objects already: each is linked once.
        let offered = Set(tools.map(\.name))
        return ToolPage(
            .text(lines.joined(separator: "\n\n")), links: tools + objectLinks.filter { !offered.contains($0.name) })
    }

    /// Runs a call on a handle's object, explaining a failure the model can recover from.
    private func call<Value>(
        _ handle: ObjectID,
        _ body: (DiscoverableObject) async throws -> Value
    ) async throws -> Value {
        let object = try await object(handle)
        do {
            return try await body(object)
        } catch let error as DiscoveryError {
            throw error
        } catch let error as ObjectToolError {
            throw error
        } catch let error as DeadLetterError {
            throw ObjectToolError.unreachable(handle.description, reason: String(describing: error))
        } catch let error as RemoteCallError {
            throw ObjectToolError.unreachable(handle.description, reason: String(describing: error))
        } catch let error as GenericRemoteCallError {
            // The object failed with an error the cluster couldn't send back as it was.
            throw ObjectToolError.objectFailed(handle.description, reason: error.message)
        } catch {
            // The object's own error, such as missing access: the model can act on it.
            throw ObjectToolError.objectFailed(handle.description, reason: String(describing: error))
        }
    }

    /// A reference in a result becomes a handle: a living actor's is the handle of that actor; one
    /// by its name or id is the handle of that name, as an Erlang registered name is.
    private func mintHandle(_ value: DiscoveryJSON) async throws -> DiscoveryJSON {
        let reference: ActorReference
        switch ObjectReference(value) {
        case .actor(let actor, _)?:
            reference = actor
        case .named(let name, _)?:
            let named = try await id(named: name)
            link(.object(named))
            return .string(named.description)
        case .itself?, .unmade?, nil:
            throw ObjectToolError.notNameable(value.inline)
        }
        let object = try reference.resolve(using: actorSystem)
        // One made by code is its holder's: shown as what it is and holds, never as one to call.
        if DynamicObject.identity(of: object.id) != nil, try await !isHeld(object) {
            return .string(try await Card.inside(object))
        }
        let minted = id(of: object, type: try await object.describe().type)
        link(.object(minted))
        return .string(minted.description)
    }

    /// Whether the directory holds `object`, made by name.
    private func isHeld(_ object: DiscoverableObject) async throws -> Bool {
        try await spaceObjects.identity(of: object.id) != nil
    }

    /// A handle in the model's arguments becomes a reference.
    private func resolveHandle(_ value: DiscoveryJSON) async throws -> DiscoveryJSON {
        guard case .string(let written) = value else { throw ObjectToolError.expectedHandle }
        return try DiscoveryJSON.reference(to: try await object(try await id(written: written)))
    }

    // MARK: References

    /// Rewrites each actor reference in `value`, wherever `schema` marks one.
    private func translate(
        _ value: DiscoveryJSON,
        schema: DiscoveryJSON?,
        reference: (DiscoveryJSON) async throws -> DiscoveryJSON
    ) async throws -> DiscoveryJSON {
        guard let schema, case .object(let fields) = schema, value != .null else { return value }
        if Self.isReference(schema) { return try await reference(value) }
        if case .array(let options)? = fields["anyOf"] ?? fields["oneOf"] {
            guard let option = options.first(where: { Self.matches($0, value) }) else { return value }
            return try await translate(value, schema: option, reference: reference)
        }
        switch value {
        case .array(let elements):
            var translated: [DiscoveryJSON] = []
            for element in elements {
                translated.append(try await translate(element, schema: fields["items"], reference: reference))
            }
            return .array(translated)
        case .object(let members):
            var translated: [String: DiscoveryJSON] = [:]
            for (key, member) in members {
                let memberSchema = fields["properties"]?[key] ?? fields["additionalProperties"]
                translated[key] = try await translate(member, schema: memberSchema, reference: reference)
            }
            return .object(translated)
        default:
            return value
        }
    }

    /// The call's arguments. An action with a single argument also takes its bare
    /// value, such as `gorillaz` for `play(query)`, or one misnamed key, such as
    /// `{"artist": "gorillaz"}`; small models often write either.
    static func arguments(_ text: String?, schema: DiscoveryJSON?) throws -> DiscoveryJSON {
        guard case .object(let properties)? = schema?["properties"], properties.count == 1,
            let name = properties.keys.first
        else { return try parse(text) }
        let value: DiscoveryJSON
        if looksLikeJSON(text) {
            // Text meant as JSON that doesn't parse is a mistake to report, not a bare value.
            value = try parse(text)
        } else {
            // Text that isn't JSON is a bare value: nil here means just that.
            switch try? parse(text) {
            case .object(let members)? where members[name] != nil: value = .object(members)
            // A bare value stays one, even when it reads as a mapping, such as "Gorillaz: Demon Days".
            case .object?, nil: value = text.map(DiscoveryJSON.string) ?? .null
            case let parsed?: value = parsed
            }
        }
        switch value {
        case .null: return value
        case .object(let members) where members[name] == nil && members.count == 1:
            return [name: members.values.first!]
        case .object: return value
        default: return [name: value]
        }
    }

    /// A rejected argument explained, Elm-style, when the mistake is a common one: a list where
    /// a mapping by name belongs, with the model's own list turned into that mapping.
    static func explanation(
        of reason: String, for argument: String, given: DiscoveryJSON, schema: DiscoveryJSON?
    ) throws -> String {
        guard reason.hasPrefix("expected object, got array"),
            schema?["properties"]?[argument]?["additionalProperties"] != nil
        else { return reason }
        let explained =
            "`\(argument)` is a list, but it's a mapping by name: each one under its own name, not as list items"
        guard case .array(let items)? = given[argument],
            case .object(let mapping) = items.reduce(
                into: DiscoveryJSON.object([:]),
                { merged, item in
                    guard case .object(var members) = merged, case .object(let entry) = item, entry.count == 1 else {
                        merged = .null
                        return
                    }
                    members.merge(entry) { first, _ in first }
                    merged = .object(members)
                })
        else { return "\(explained)." }
        let fixed = try text([argument: .object(mapping)])
        return "\(explained). Yours, as a mapping:\n\n"
            + fixed.split(separator: "\n").map { "    \($0)" }.joined(separator: "\n")
    }

    /// The arguments `value` names that the action doesn't take.
    static func unexpectedArguments(_ value: DiscoveryJSON, schema: DiscoveryJSON?) -> [String] {
        guard case .object(let members) = value else { return [] }
        let known: Set<String> =
            if case .object(let properties)? = schema?["properties"] { Set(properties.keys) } else { [] }
        return members.keys.filter { !known.contains($0) }.sorted()
    }

    /// The required arguments `value` leaves out.
    static func missingArguments(_ value: DiscoveryJSON, schema: DiscoveryJSON?) -> [String] {
        guard case .array(let required)? = schema?["required"] else { return [] }
        let given: [String: DiscoveryJSON] = if case .object(let members) = value { members } else { [:] }
        return required.compactMap { field in
            guard case .string(let name) = field else { return nil }
            return given[name] == nil || given[name] == .null ? name : nil
        }
    }

    static func isReference(_ schema: DiscoveryJSON) -> Bool {
        schema["x-actor-reference"] == true
    }

    /// Whether `value` could be an instance of `option`, to pick a branch of `anyOf`.
    private static func matches(_ option: DiscoveryJSON, _ value: DiscoveryJSON) -> Bool {
        if isReference(option) {
            switch value {
            case .object: return ObjectReference(value) != nil
            case .string: return true
            default: return false
            }
        }
        guard case .string(let type)? = option["type"] else { return true }
        switch (type, value) {
        case ("null", .null), ("boolean", .bool), ("string", .string), ("array", .array), ("object", .object),
            ("integer", .integer), ("integer", .unsignedInteger),
            ("number", .number), ("number", .integer), ("number", .unsignedInteger):
            return true
        default:
            return false
        }
    }

    /// Replaces reference schemas with handle schemas, which is what the model passes and gets.
    static func presentingReferences(_ value: DiscoveryJSON) -> DiscoveryJSON {
        switch value {
        case .object(let fields):
            if isReference(value) {
                return ["type": "string", "description": "The object ID shown by search_objects or list_objects."]
            }
            return .object(fields.mapValues(presentingReferences))
        case .array(let elements):
            return .array(elements.map(presentingReferences))
        default:
            return value
        }
    }

    // MARK: DiscoveryJSON text

    /// The model's arguments, as YAML, which models write without counting brackets, or JSON,
    /// which is also YAML.
    static func parse(_ text: String?) throws -> DiscoveryJSON {
        do {
            return try YAMLDocument.read(text ?? "")
        } catch {
            throw ObjectToolError.unreadable(error.explanation)
        }
    }

    private static func looksLikeJSON(_ text: String?) -> Bool {
        let trimmed = text?.trimmed() ?? ""
        return trimmed.hasPrefix("{") || trimmed.hasPrefix("[")
    }

    /// A result as the model reads it: YAML, the way it writes its arguments, keys sorted.
    static func text(_ value: DiscoveryJSON) throws -> String {
        try value.yaml
    }

}

public enum ObjectToolError: Error, Equatable, Sendable, CustomStringConvertible {
    case unknownHandle(String)
    /// An action the object behind a handle doesn't have, such as one taken away mid-turn, and
    /// the actions it does have.
    case unknownAction(String, on: String, available: [String])
    case unreachable(String, reason: String)
    case expectedHandle
    case unreadable(String)
    /// An argument the action rejected, with the action's own description of how to call it.
    case invalidArgument(String, argument: String, reason: String, usage: String?)
    case missingArguments(String, missing: [String], unexpected: [String])
    /// The object couldn't do it: its own error, such as missing access.
    case objectFailed(String, reason: String)
    /// The action is there, but not in the state the object is in now.
    case actionUnavailable(String, on: String)
    /// A value an action gave back names no object it can be called by.
    case notNameable(String)

    public var description: String {
        switch self {
        // Each says what went wrong and what to do instead, with only real names in it: a small
        // model copies examples, so an invented one becomes its next mistake.
        case .unknownHandle(let handle):
            "There's no object with id `\(handle)`. Find it with search_objects, by what it's for or what it does, or with list_objects for your own."
        case .unknownAction(let action, let handle, let available) where available.isEmpty:
            "`\(handle)` has no action `\(action)`: it has no actions yet. Edit it with edit_object to add its events."
        case .unknownAction(let action, let handle, let available):
            "`\(handle)` has no action `\(action)`. Its actions are: \(available.joined(separator: ", "))."
        case .unreachable(let handle, let reason):
            "The object with id `\(handle)` can't be reached right now (\(reason)). Find it again with search_objects or list_objects."
        case .expectedHandle:
            "Supply the object ID shown by search_objects or list_objects."
        case .unreadable(let explanation):
            explanation
        case .invalidArgument(let action, let argument, let reason, let usage):
            "\(action) couldn't use `\(argument)`: \(reason)." + (usage.map { "\n\nHow \(action) works: \($0)" } ?? "")
        case .missingArguments(let action, let missing, let unexpected):
            "\(action) needs \(missing.map { "`\($0)`" }.joined(separator: " and "))"
                + (unexpected.isEmpty ? "" : ", not \(unexpected.map { "`\($0)`" }.joined(separator: " or "))")
                + ". Call it again with \(missing.count == 1 ? "it" : "them")."
        case .objectFailed(let handle, let reason):
            "`\(handle)` couldn't do it: \(reason)"
        case .actionUnavailable(let action, let handle):
            "`\(handle)` can't do `\(action)` now: not in the state it's in."
        case .notNameable(let value):
            "`\(value)` isn't an object it can name."
        }
    }
}

extension ObjectToolError {
    /// `body`'s failures as an action call's: its own as they are, the object's refusal of the call
    /// in its terms, an object no one has as unknown, and any other as the object not reached.
    static func typed<Value>(_ handle: ObjectID, _ body: () async throws -> Value) async throws(ObjectToolError)
        -> Value
    {
        do {
            return try await body()
        } catch let refused as ObjectToolError {
            throw refused
        } catch DiscoveryError.unavailableAction(let action) {
            throw .actionUnavailable(action, on: handle.description)
        } catch let refused as DiscoveryError {
            throw .objectFailed(handle.description, reason: "\(refused)")
        } catch ObjectRefused.gone(let gone) {
            throw .unknownHandle(gone)
        } catch {
            throw .unreachable(handle.description, reason: ObjectSession.problem(error))
        }
    }
}

// MARK: - Effects

/// An object being made or changed, a step at a time: its fields, the messages it takes, and what
/// it does with each. Read as a spec only when it's checked; nothing exists, or changes, until
/// it's done.
/// What an object effect gives the model: its text, and the tools it links to, such as the
/// actions of the objects it found.
/// Where an object's pages are: the objects, and each object itself, to use it.
public enum ObjectAddress: Hashable, Sendable {
    /// The objects: what's here, and the tools to find, make and use them.
    case objects
    case object(handle: ObjectID)
    /// An object's code: what it runs, and what its code can use, to write it. Opened from other
    /// code pages, `under` them, from the bottom: saving it goes back to the last.
    case code(CodeTarget, under: [CodeTarget] = [])

    private static let objectsName = "objects"
    private static let codePrefix = "code:"
    /// Between the objects of a code page's address, from the bottom: `code:menu > coffee`.
    private static let codeSeparator = " > "

    var address: ToolPageAddress {
        switch self {
        case .objects: ToolPageAddress(rawValue: Self.objectsName)
        case .object(let handle): ToolPageAddress(rawValue: handle.description)
        case .code(let target, let under):
            ToolPageAddress(
                rawValue: Self.codePrefix + (under + [target]).map(\.description).joined(separator: Self.codeSeparator))
        }
    }

    /// The objects of the code page `address` is, as written, from the bottom: the last is the one
    /// it's for. None for any other page.
    static func codePath(of address: ToolPageAddress) -> [String]? {
        guard address.rawValue.hasPrefix(codePrefix) else { return nil }
        return address.rawValue.dropFirst(codePrefix.count).components(separatedBy: codeSeparator)
    }

    /// Whether `address` is the objects page's: any other is an object's, by its id as written.
    static func isObjects(_ address: ToolPageAddress) -> Bool {
        address.rawValue == objectsName
    }
}

/// Why an effect on an object did nothing.
public enum ObjectRefused: Error, Equatable, CustomStringConvertible {
    /// There's no such object here.
    case gone(String)
    /// One by that name is here already, of this type.
    case exists(String, type: String)
    /// The name is another's: an object's, or a type's.
    case nameTaken(String)
    /// It wasn't made here, so it isn't changed or removed here.
    case notMadeHere(String)
    /// Whoever it's for may not do it, as the object says.
    case notAllowed(String)
    /// Nothing by this name is there for an object's code to use.
    case noDeclaration(String)
    /// Something outside the object failed: reaching it, or keeping it.
    case unavailable(String)

    public var description: String {
        switch self {
        case .gone(let handle): "There's no object \(handle) here."
        case .exists(let handle, let type): DynamicObjectsError.exists(handle, type: type).description
        case .nameTaken(let name): DynamicObjectsError.nameTaken(name).description
        case .notMadeHere(let handle): "`\(handle)` wasn't made with create_object, so it can't be changed or removed this way."
        case .notAllowed(let why): why
        case .noDeclaration(let name): "Nothing called `\(name)` is there for its code to use."
        case .unavailable(let reason): "It couldn't be done: \(reason)"
        }
    }

    /// `body`'s failures as an object effect's: its own as they are, the directory's in its terms,
    /// and any other as what couldn't be reached or kept.
    static func typed<Value>(_ body: () async throws -> Value) async throws(ObjectRefused) -> Value {
        do {
            return try await body()
        } catch let refused as ObjectRefused {
            throw refused
        } catch ObjectToolError.unknownHandle(let handle) {
            throw .gone(handle)
        } catch CodeChangeRefused.gone(let handle) {
            throw .gone(handle)
        } catch let refused as DynamicObjectsError {
            throw switch refused {
            case .unknownObject(let identity): .gone(identity.rawValue)
            case .nameTaken(let name): .nameTaken(name)
            case .exists(let handle, let type): .exists(handle, type: type)
            case .unknownType: .unavailable(refused.description)
            }
        } catch {
            throw .unavailable(ObjectSession.problem(error))
        }
    }
}

/// A code page opened: whose, and the code pages below it, from the bottom. One open already,
/// below, is gone back to, as a page already open is.
public struct CodeOpening: Sendable, Equatable {
    public let target: CodeTarget
    public let under: [CodeTarget]

    init(_ target: CodeTarget, under: [CodeTarget]) {
        self.target = target
        self.under = under.firstIndex(of: target).map { Array(under[..<$0]) } ?? under
    }

    var address: ObjectAddress { .code(target, under: under) }
}

/// What writing or changing an object's code did.
public enum CodeChange: Sendable, Equatable {
    /// Its code is saved: what it now holds and takes, and the place it changed, as it is now.
    case saved(ObjectID, said: String, place: String?)
    /// It's made, with its code: what it holds and takes.
    case made(ObjectID, said: String)
    /// The code is kept as changed, and isn't saved yet: what's wrong with it.
    case notSaved(ObjectID, wrong: String)
    /// The code is kept as written, and the object isn't made yet: what's wrong with it.
    case notMade(String, wrong: String)
}

/// Why writing or changing an object's code did nothing.
public enum CodeChangeRefused: Error, Equatable, CustomStringConvertible {
    /// What was quoted can't be changed as asked; for one that isn't there, the lines most like it.
    case quote(CodeTarget, CodeEdit.Refused, closest: String?)
    /// It has code already: it's changed from then on, not written again.
    case hasCode(CodeTarget)
    /// The code written is empty.
    case nothingWritten(CodeTarget)
    /// There's no such object, made or being written.
    case gone(String)
    /// Its code was changed since this change began from it: the change isn't saved over it.
    case changedMeanwhile(CodeTarget)
    /// Something outside its code failed: reaching it, or keeping it.
    case unavailable(String)

    public var description: String {
        switch self {
        case .quote(let target, let refused, let closest):
            "\(target) isn't changed: \(refused)" + (closest.map { " The closest:\n\($0)" } ?? "")
        case .hasCode(let target): "\(target) has code: edit_code changes it."
        case .nothingWritten(let target): "\(target) isn't changed: the code written is empty."
        case .gone(let handle): "There's no object \(handle) here."
        case .changedMeanwhile(let target):
            "\(target) isn't saved: its code was changed since this change began. read_code shows it as it is now."
        case .unavailable(let reason): "It couldn't be done: \(reason)"
        }
    }
}

/// What a code page writes: an object, or one that's made once its code builds.
public enum CodeTarget: Hashable, Sendable, CustomStringConvertible {
    case object(ObjectID)
    /// Not made yet, by the handle it'll have.
    case unmade(String)

    public var description: String {
        switch self {
        case .object(let handle): handle.description
        case .unmade(let handle): handle
        }
    }
}

extension ObjectSession {
    /// What `written` names on a code page: an object being written that isn't made yet, or one
    /// that's here.
    func target(written: String) async throws -> CodeTarget {
        isNew(written) ? .unmade(written) : .object(try await id(written: written))
    }
}

extension ObjectSession: ToolPages {
    /// An object's page as it is now. One that's no longer there is gone.
    public func open(_ address: ToolPageAddress) async throws(ToolPageUnavailable) -> ToolPage {
        do {
            if ObjectAddress.isObjects(address) { return try await objectsPage() }
            if let path = ObjectAddress.codePath(of: address), let written = path.last {
                var under: [CodeTarget] = []
                for below in path.dropLast() { under.append(try await target(written: below)) }
                return try await codePage(of: try await target(written: written), under: under)
            }
            return try await usingPage(of: try await id(written: address.rawValue))
        } catch ObjectToolError.unknownHandle {
            throw .gone
        } catch {
            throw .unreachable(String(describing: error))
        }
    }

    /// What's being written that isn't done: an object that isn't made because its code doesn't
    /// build, or has none, and a change to one that doesn't build, so isn't saved.
    public func unfinished() async -> [String] {
        drafts.sorted { $0.key < $1.key }.map { handle, draft in
            switch draft {
            case .new(_, nil): "\(handle) isn't made yet: it has no code. Open it with edit_object to write its code."
            case .new: "\(handle) isn't made yet: its code doesn't build. Open it with edit_object to fix its code."
            case .change: "\(handle) isn't saved yet: its change doesn't build. Open it with edit_object to fix it."
            }
        }
    }

    /// Where the tool called `name` is, which a turn doesn't start with: an object's page, for one
    /// of its actions, called by its handle, as `weather_forecast` is `weather`'s; the objects
    /// page, for the tool that reads one of them. None for a name no object here has.
    public func page(linking name: String) async -> ToolPageAddress? {
        let handles: [ObjectID]
        do {
            handles = try await self.handles()
        } catch {
            // Nothing can be said to have it when what's here can't be listed: none, with a trace.
            actorSystem.log.warning(
                "The objects couldn't be listed to find a tool", metadata: ["tool": .string(name), "problem": .string("\(error)")])
            return nil
        }
        if handles.contains(where: { $0.description == name }) { return ObjectAddress.objects.address }
        // The object whose handle it starts with: the longest, when one's handle starts another's.
        let owner = handles.filter { name.hasPrefix("\($0)_") }.max { $0.description.count < $1.description.count }
        return owner.map { ObjectAddress.object(handle: $0).address }
    }
}

public struct FindObjectsEffect: ScopedEffect, Sendable {
    public typealias Failure = ObjectRefused
    public let name = "objects.find"
    let session: ObjectSession
    let query: String
    public static func run(in token: borrowing EffectToken<Self>) async throws(ObjectRefused) -> CallReturn {
        let (session, query) = token.withConfiguration { ($0.session, $0.query) }
        return try await ObjectRefused.typed { try await session.page(try ObjectSession.text(try await session.find(query))) }
    }
}

/// Lists the objects that belong to the agent's owner.
public struct ListObjectsEffect: ScopedEffect, Sendable {
    public typealias Failure = ObjectRefused
    public let name = "objects.list"
    let session: ObjectSession
    public static func run(in token: borrowing EffectToken<Self>) async throws(ObjectRefused) -> CallReturn {
        let session = token.withConfiguration { $0.session }
        return try await ObjectRefused.typed { try await session.page(try await session.listMade()) }
    }
}

/// Makes an object in the runtime, from its Swift.
public struct MakeObjectEffect: ScopedEffect, Sendable {
    public typealias Output = CodeOpening
    public typealias Failure = ObjectRefused
    public let name = "objects.make"
    let session: ObjectSession
    let objectName: String
    let task: String
    /// The code pages it's made from, from the bottom: its own opens on top of them.
    var under: [CodeTarget] = []
    public static func run(in token: borrowing EffectToken<Self>) async throws(ObjectRefused) -> CodeOpening {
        let (session, name, task, under) = token.withConfiguration {
            ($0.session, $0.objectName, $0.task, $0.under)
        }
        return try await ObjectRefused.typed { try await session.make(name, described: task, under: under) }
    }
}

public struct RemoveObjectEffect: ScopedEffect, Sendable {
    public typealias Failure = ObjectRefused
    public let name = "objects.remove"
    let session: ObjectSession
    let handle: ObjectID
    public static func run(in token: borrowing EffectToken<Self>) async throws(ObjectRefused) {
        let (session, handle) = token.withConfiguration { ($0.session, $0.handle) }
        try await ObjectRefused.typed { try await session.remove(handle) }
    }
}

public struct UseObjectEffect: ScopedEffect, Sendable {
    public typealias Failure = ObjectRefused
    public let name = "objects.use"
    let session: ObjectSession
    let handle: ObjectID
    public static func run(in token: borrowing EffectToken<Self>) async throws(ObjectRefused) -> CallReturn {
        let (session, handle) = token.withConfiguration { ($0.session, $0.handle) }
        return try await ObjectRefused.typed { try await session.use(handle) }
    }
}

/// Changes an object made here as described.
public struct EditObjectEffect: ScopedEffect, Sendable {
    public typealias Output = CodeOpening
    public typealias Failure = ObjectRefused
    public let name = "objects.edit"
    let session: ObjectSession
    let target: CodeTarget
    /// The code pages it's changed from, from the bottom: its own opens on top of them.
    var under: [CodeTarget] = []
    public static func run(in token: borrowing EffectToken<Self>) async throws(ObjectRefused) -> CodeOpening {
        let (session, target, under) = token.withConfiguration { ($0.session, $0.target, $0.under) }
        return try await ObjectRefused.typed { try await session.edit(target, under: under) }
    }
}

/// One thing an object's code can use, shown in full: reading it reaches nothing.
public struct ObjectDeclarationEffect: ScopedEffect, Sendable {
    public typealias Output = String
    public typealias Failure = ObjectRefused
    public let name = "objects.declaration"
    let session: ObjectSession
    /// The type of the object whose code it's for.
    let type: String
    let declared: String
    public static func run(in token: borrowing EffectToken<Self>) async throws(ObjectRefused) -> String {
        let (session, type, declared) = token.withConfiguration { ($0.session, $0.type, $0.declared) }
        return try await ObjectRefused.typed { try await session.declaration(declared, besides: type) }
    }
}

/// An object's whole code written: saved, or the object made, once it builds.
public struct WriteObjectCodeEffect: ScopedEffect, Sendable {
    public typealias Output = CodeChange
    public typealias Failure = CodeChangeRefused
    public let name = "objects.write"
    let session: ObjectSession
    let target: CodeTarget
    let code: String
    public static func run(in token: borrowing EffectToken<Self>) async throws(CodeChangeRefused) -> CodeChange {
        let (session, target, code) = token.withConfiguration { ($0.session, $0.target, $0.code) }
        return try await CodeChangeRefused.typed { try await session.write(code, to: target) }
    }
}

/// An object's code changed in place: saved, or the object made, once it builds.
public struct EditObjectCodeEffect: ScopedEffect, Sendable {
    public typealias Output = CodeChange
    public typealias Failure = CodeChangeRefused
    public let name = "objects.editCode"
    let session: ObjectSession
    let target: CodeTarget
    let change: CodeEdit
    public static func run(in token: borrowing EffectToken<Self>) async throws(CodeChangeRefused) -> CodeChange {
        let (session, target, change) = token.withConfiguration { ($0.session, $0.target, $0.change) }
        return try await CodeChangeRefused.typed { try await session.edit(change, in: target) }
    }
}

extension CodeChangeRefused {
    /// `body`'s failures as a change's: its own as they are, an object no one has as gone, and any
    /// other as what couldn't be reached or kept.
    static func typed<Value>(_ body: () async throws -> Value) async throws(CodeChangeRefused) -> Value {
        do {
            return try await body()
        } catch let refused as CodeChangeRefused {
            throw refused
        } catch ObjectToolError.unknownHandle(let handle) {
            throw .gone(handle)
        } catch ObjectRefused.gone(let handle) {
            throw .gone(handle)
        } catch {
            throw .unavailable(ObjectSession.problem(error))
        }
    }
}

/// Shares an object made here with an audience, as far as asked, or takes their access away.
public struct ShareObjectEffect: ScopedEffect, Sendable {
    public typealias Failure = ObjectRefused
    public let name = "objects.share"
    let session: ObjectSession
    let handle: ObjectID
    let audience: SharingAudience
    let level: SharingLevel
    public static func run(in token: borrowing EffectToken<Self>) async throws(ObjectRefused) {
        let (session, handle, audience, level) = token.withConfiguration {
            ($0.session, $0.handle, $0.audience, $0.level)
        }
        try await ObjectRefused.typed { try await session.share(handle, with: audience, level) }
    }
}

/// Whom an object is shared with, as the model chooses it: the space the turn came in through,
/// that space's admins, or everyone.
public enum SharingAudience: String, CaseIterable, Sendable, Equatable {
    case members = "this chat's members"
    case admins = "this chat's admins"
    case everyone

    /// Who it is for a call that came in through `space`.
    func audience(in space: SpaceID) -> Audience {
        switch self {
        case .members: .group(space.address, .members)
        case .admins: .deciders(of: space.address)
        case .everyone: .everyone
        }
    }
}

/// How far an audience may go with an object: using it, changing it too, or not at all.
public enum SharingLevel: String, CaseIterable, Sendable, Equatable {
    case read
    case write
    case none

    /// Its access, or none.
    var access: AccessLevel? {
        switch self {
        case .read: .read
        case .write: .write
        case .none: nil
        }
    }
}

public struct InvokeObjectEffect: ScopedEffect, Sendable {
    public typealias Failure = ObjectToolError
    public let name = "objects.invoke"
    let session: ObjectSession
    let handle: ObjectID
    let action: String
    let arguments: String?
    public static func run(in token: borrowing EffectToken<Self>) async throws(ObjectToolError) -> CallReturn {
        let (session, handle, action, arguments) = token.withConfiguration {
            ($0.session, $0.handle, $0.action, $0.arguments)
        }
        return try await ObjectToolError.typed(handle) {
            try await Self.called(session, handle, action: action, arguments: arguments)
        }
    }

    /// What calling `action` on `handle` did, as a diff: its reply, each value it changed, and
    /// what it printed.
    private static func called(_ session: ObjectSession, _ handle: ObjectID, action: String, arguments: String?)
        async throws -> CallReturn
    {
        // What the action did, as a diff: its reply, each value it changed, and what it printed.
        let before = try await session.values(of: handle)
        let result = try await session.invoke(handle, action: action, arguments: arguments)
        let after = try await session.values(of: handle)
        let changes = Set(before.keys).union(after.keys).sorted().compactMap { name -> String? in
            let old = before[name] ?? .null
            let new = after[name] ?? .null
            return old == new ? nil : "\(name): \(old.inline) → \(new.inline)"
        }
        var lines = [result == .null ? "Done." : "Result: \(result.inline)"]
        lines.append(changes.isEmpty ? "Nothing it holds changed." : changes.joined(separator: "; ") + ".")
        let printed = await session.printed
        if !printed.isEmpty { lines.append("It printed: " + printed.joined(separator: " ")) }
        // What it holds now can break a page that was shown.
        do {
            if let notShown = try await session.pageNotShown(handle) {
                lines.append("Its page can't be shown now: \(notShown)")
            }
        } catch {
            lines.append("Its page can't be read now: \(error)")
        }
        return try await session.page(lines.joined(separator: "\n"))
    }
}

// MARK: - Tool

/// The tools a turn starts with, named the way most APIs name theirs, verb then noun:
/// `search_objects` and `create_object`. Everything else is linked from their results.
public struct ObjectTools: Sendable {
    let session: ObjectSession

    public init(session: ObjectSession) {
        self.session = session
    }

    /// What the objects are for: the objects page says it, and its link starts with it.
    public static let description =
        "Objects are like small apps at runtime: they store information and perform actions. An object can use other objects: call their actions, read their values, follow their events. Open an object to see its current values and the actions you can call."

    /// The link a turn starts from: going there shows the objects page, with what's here and the
    /// tools to find, make and use them.
    public static var link: ToolPageLink {
        ToolPageLink(name: "objects", description: description, address: ObjectAddress.objects.address)
    }

    /// Listing your objects, searching, creating, and, once you have some, editing and removing them:
    /// everything else is offered in the scopes of their calls.
    public func tools() async throws -> [any HailCore.Tool] {
        let objects = try await session.yourObjects()
        let writing = await session.writing()
        let always: [any HailCore.Tool] = [
            ListObjectsTool(session: session), SearchObjectsTool(session: session),
            try CreateObjectTool(session: session),
        ]
        var tools = always
        if !objects.isEmpty { tools.append(try UseObjectTool(session: session, objects: objects)) }
        // One being written is changed as any is: it's made once its code builds.
        if !objects.isEmpty || !writing.isEmpty {
            tools.append(try EditObjectTool(session: session, objects: objects, writing: writing))
        }
        if !objects.isEmpty { tools.append(try ShareObjectTool(session: session, objects: objects)) }
        if !objects.isEmpty { tools.append(try RemoveObjectTool(session: session, objects: objects)) }
        return tools
    }

    /// The tools a turn offers at its root: all of these but `use_object`, which each object's own
    /// link stands in for. With them, the built-in objects and yours.
    public func offered() async throws -> [any HailCore.Tool] {
        try await tools().filter { $0.name != "use_object" } + session.objectLinks()
    }
}

public struct SearchObjectsTool: HailCore.Tool {
    public typealias Input = ObjectToolsFindInput
    let session: ObjectSession
    public let name = "search_objects"
    public let description =
        "Find objects by their purpose or actions. Returns matching object IDs and links to open them. Includes this machine's apps."
    public func effect(for input: Input) throws -> FindObjectsEffect {
        FindObjectsEffect(session: session, query: input.query)
    }
    public func run(
        _ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<FindObjectsEffect>
    ) async throws -> CallReturn {
        try await FindObjectsEffect.run(in: token)
    }
}

public struct ListObjectsTool: HailCore.Tool {
    public typealias Input = EmptyToolInput
    let session: ObjectSession
    public let name = "list_objects"
    public let description = "List every object by its id: the ones made for you, and the others."
    public func effect(for input: Input) throws -> ListObjectsEffect { ListObjectsEffect(session: session) }
    public func run(
        _ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<ListObjectsEffect>
    ) async throws -> CallReturn {
        try await ListObjectsEffect.run(in: token)
    }
}

public struct CreateObjectTool: HailCore.Tool {
    /// A new object: its name, and what it holds and does.
    @Generable(description: "A new object.")
    public struct Input: Sendable {
        @Guide(description: "Its name. It must not already exist.")
        public let name: String
        @Guide(description: "What it holds and does.")
        public let description: String
    }

    let session: ObjectSession
    public let name = "create_object"
    public let description = "Make a new object, written in Swift, which acts like a small app at runtime."

    /// The code pages it's offered on, from the bottom: what it makes opens on top of them.
    let under: [CodeTarget]

    init(session: ObjectSession, under: [CodeTarget] = []) throws {
        self.session = session
        self.under = under
    }

    public func effect(for input: Input) throws -> MakeObjectEffect {
        MakeObjectEffect(session: session, objectName: input.name, task: input.description, under: under)
    }
    public func run(
        _ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<MakeObjectEffect>
    ) async throws -> CallReturn {
        let opening = try await MakeObjectEffect.run(in: token)
        // There's one more object to change: the root's tools offer it from now on.
        return await session.landing(
            "\(opening.target)'s code page. It's made when its code builds.", on: opening.address
        ).offering(try await ObjectTools(session: session).offered())
    }
}

/// What an object's action is called as a tool: by its object's handle, `ann_approveRaise`, as an
/// object's page offers it; or as an object's, `object_ann_approveRaise`, as it's offered with every
/// object at the start of a turn. Either calls the same action.
public enum ActionNaming: Sendable {
    case byHandle
    case asObject

    func name(_ handle: String, _ action: String) -> String {
        let action = ActionKeys.toolName(of: action)
        return switch self {
        case .byHandle: "\(handle)_\(action)"
        case .asObject: "object_\(handle)_\(action)"
        }
    }
}

/// Which object a tool is for: one named, whose id is the tool's name, or one of a type an action
/// returned, which the model chooses as the tool's typed `object`, among those there are.
public enum Receiver: Sendable, Equatable {
    case named(ObjectID)
    case typed(String, among: [ObjectID])

    /// The argument that chooses the object, for a tool of a type.
    static let property = "object"

    /// The schema `input` with the object to choose, for a tool of a type: a `type`, one of `ids`.
    func schema(_ input: DiscoveryJSON?) -> DiscoveryJSON? {
        guard case .typed(let type, let ids) = self else { return input }
        var schema: [String: DiscoveryJSON] = ["type": "object", "properties": [:]]
        if case .object(let given)? = input { schema = given }
        var properties: [String: DiscoveryJSON] = [:]
        if case .object(let given)? = schema["properties"] { properties = given }
        let choice: DiscoveryJSON = .object([
            "type": .string("string"), "description": .string("Which `\(type)`, by its id."),
            "enum": .array(ids.map { .string($0.description) }),
        ])
        properties[Self.property] = choice
        schema["properties"] = .object(properties)
        var required: [DiscoveryJSON] = []
        if case .array(let given)? = schema["required"] { required = given }
        schema["required"] = .array([.string(Self.property)] + required)
        if case .array(let order)? = schema["x-order"] { schema["x-order"] = .array([.string(Self.property)] + order) }
        return .object(schema)
    }

    /// The object `arguments` are for, and the arguments that are the action's own.
    func choosing(in arguments: DiscoveryJSON, for tool: String) throws -> (id: ObjectID, arguments: DiscoveryJSON) {
        switch self {
        case .named(let id):
            return (id, arguments)
        case .typed(_, let ids):
            guard case .object(var members) = arguments, case .string(let written)? = members[Self.property] else {
                throw ObjectToolError.missingArguments(tool, missing: [Self.property], unexpected: [])
            }
            guard let id = ids.first(where: { $0.description == written }) else {
                throw UnofferedChoice(given: written, offered: ids.map(\.description), argument: Self.property)
            }
            members[Self.property] = nil
            return (id, .object(members))
        }
    }
}

/// One action as a tool of its own, such as `shop_startShift`, or `Reminder_complete` for a
/// reminder an action returned: the model calls it with typed arguments, the way it calls any
/// tool. Objects are passed and returned by id.
public struct ObjectActionTool: HailCore.Tool {
    public typealias Input = GeneratedContent
    public typealias Effect = InvokeObjectEffect

    let session: ObjectSession
    let receiver: Receiver
    let type: String
    let action: String
    let summary: String?
    /// What the action is called, as a tool.
    let naming: ActionNaming
    /// The action's input schema, as the object describes it; `nil` when it takes no arguments.
    let input: DiscoveryJSON?
    private let parameters: GenerationSchema

    init(
        session: ObjectSession, receiver: Receiver, type: String, action: String, summary: String?,
        input: DiscoveryJSON?, choices: [String: [ObjectID]] = [:], naming: ActionNaming = .byHandle
    ) throws {
        self.session = session
        self.receiver = receiver
        self.type = type
        self.action = action
        self.summary = summary
        self.naming = naming
        self.input = input
        self.parameters = try Self.parameters(
            receiver.schema(input) ?? ["type": "object", "properties": [:]], choices: choices)
    }

    /// The tool's parameters, from the action's input `schema`, as the model writes them.
    static func parameters(_ schema: DiscoveryJSON, choices: [String: [ObjectID]] = [:]) throws -> GenerationSchema {
        try JSONDecoder().decode(
            GenerationSchema.self, from: JSONEncoder().encode(handles(in: schema, choices: choices)))
    }

    public var name: String {
        switch receiver {
        case .named(let id): naming.name(id.description, action)
        case .typed(let type, _): naming.name(type, action)
        }
    }
    public var description: String {
        let on: String =
            switch receiver {
            case .named(let id): "\(type) `\(id)`"
            case .typed(let type, _): "a `\(type)`"
            }
        return "\(action) on \(on)" + (summary.map { ": \($0)" } ?? "")
    }
    public var schema: ToolDefinition {
        ToolDefinition(name: name, description: description, parameters: parameters)
    }

    public func effect(for arguments: GeneratedContent) throws -> InvokeObjectEffect {
        let given = try JSONDecoder().decode(DiscoveryJSON.self, from: Data(arguments.jsonString.utf8))
        let (id, written) = try receiver.choosing(in: given, for: name)
        let own = try Self.dictionaries(in: written, as: input, for: name)
        let text = String(decoding: try JSONEncoder().encode(own), as: UTF8.self)
        return InvokeObjectEffect(session: session, handle: id, action: action, arguments: input == nil ? nil : text)
    }

    public func run(
        _ input: GeneratedContent, in scope: borrowing ToolScope<Never>,
        token: borrowing EffectToken<InvokeObjectEffect>
    ) async throws
        -> CallReturn
    {
        let page = try await InvokeObjectEffect.run(in: token)
        return page
    }

    /// The schema as the model writes it: a reference to an object is its handle, a string; an
    /// optional value is the value, since leaving it out of `required` already makes it optional;
    /// and a dictionary is its pairs, each a `key` and its `value`, since a tool's schema names
    /// every property an object has.
    /// - Parameter choices: For each protocol an argument takes an object conforming to, as code
    ///   writes it, the ids of the objects that do: only they can be given.
    static func handles(in schema: DiscoveryJSON, choices: [String: [ObjectID]] = [:]) -> DiscoveryJSON {
        switch schema {
        case .object(let members) where members["x-actor-reference"] == .bool(true):
            // An object is given by its id, as objects are listed, and is of the type its code
            // writes.
            let written = DiscoveryJSON.object(members).swiftType ?? "Object"
            let takes =
                members["description"].flatMap { if case .string(let text) = $0 { ", " + text } else { nil } } ?? ""
            var handle: [String: DiscoveryJSON] = [
                "type": "string", "description": .string("The id of a `\(written)`\(takes)."),
            ]
            if let ids = choices[written], !ids.isEmpty { handle["enum"] = .array(ids.map { .string($0.description) }) }
            return .object(handle)
        case .object(let members) where Self.isDictionary(members):
            let pair: DiscoveryJSON = [
                "type": "object",
                "properties": [
                    Self.key: Self.keyIsInteger(members) ? ["type": "integer"] : ["type": "string"],
                    Self.value: handles(in: members["additionalProperties"] ?? [:], choices: choices),
                ],
                "required": [.string(Self.key), .string(Self.value)],
            ]
            var pairs: [String: DiscoveryJSON] = ["type": "array", "items": pair]
            if let description = members["description"] { pairs["description"] = description }
            return .object(pairs)
        case .object(let members):
            if case .array(let options)? = members["anyOf"] {
                let present = options.filter { $0["type"] != "null" }
                if present.count == 1 { return handles(in: present[0], choices: choices) }
            }
            return .object(members.mapValues { handles(in: $0, choices: choices) })
        case .array(let items): return .array(items.map { handles(in: $0, choices: choices) })
        default: return schema
        }
    }
}

extension ObjectActionTool {
    /// The names a dictionary's pair is written with.
    static let key = "key"
    static let value = "value"

    /// Whether `members` is a dictionary's schema: an object of any properties, each of one schema.
    static func isDictionary(_ members: [String: DiscoveryJSON]) -> Bool {
        guard members["type"] == "object", members["properties"] == nil,
            case .object? = members["additionalProperties"]
        else { return false }
        return true
    }

    /// Whether the dictionary `members` is keyed by integers, as `Codable` writes `[Int: Value]`.
    static func keyIsInteger(_ members: [String: DiscoveryJSON]) -> Bool {
        members["propertyNames"] != nil
    }

    /// `value`, as the model wrote it against ``handles(in:choices:)``, as the action takes it, by
    /// its `schema`: each dictionary, written as its pairs, a dictionary again.
    static func dictionaries(in value: DiscoveryJSON, as schema: DiscoveryJSON?, for tool: String) throws
        -> DiscoveryJSON
    {
        guard case .object(let members)? = schema else { return value }
        if case .array(let options)? = members["anyOf"] {
            let present = options.filter { $0["type"] != "null" }
            return present.count == 1 ? try dictionaries(in: value, as: present[0], for: tool) : value
        }
        if isDictionary(members) {
            guard case .array(let pairs) = value else { return value }
            var dictionary: [String: DiscoveryJSON] = [:]
            for pair in pairs {
                guard case .object(let written) = pair, let key = written[Self.key].flatMap(Self.text(ofKey:)),
                    let given = written[Self.value]
                else {
                    throw ObjectToolError.missingArguments(tool, missing: [Self.key, Self.value], unexpected: [])
                }
                dictionary[key] = try dictionaries(in: given, as: members["additionalProperties"], for: tool)
            }
            return .object(dictionary)
        }
        switch value {
        case .object(let fields):
            guard case .object(let properties)? = members["properties"] else { return value }
            var taken: [String: DiscoveryJSON] = [:]
            for (name, field) in fields { taken[name] = try dictionaries(in: field, as: properties[name], for: tool) }
            return .object(taken)
        case .array(let items):
            return .array(try items.map { try dictionaries(in: $0, as: members["items"], for: tool) })
        default:
            return value
        }
    }

    /// A pair's key as the dictionary's key: a string as it is, an integer in its digits.
    private static func text(ofKey key: DiscoveryJSON) -> String? {
        switch key {
        case .string(let text): text
        case .integer(let number): String(number)
        case .unsignedInteger(let number): String(number)
        case .number(let number) where number.rounded() == number: String(Int64(number))
        default: nil
        }
    }
}

/// One of your objects, as a root tool's arguments choose it: the schema offers only them, so
/// no other can be named.
struct YourObject {
    static let property = "object"
    let objects: [ObjectID]

    func property(_ about: String) -> DynamicGenerationSchema.Property {
        .init(
            name: Self.property, description: about,
            schema: .init(type: String.self, guides: [.anyOf(objects.map(\.description))]))
    }

    /// The object the arguments name, as it's written: missing is a missing argument, and one
    /// that isn't yours isn't on offer.
    func object(in input: GeneratedContent, for tool: String) throws -> ObjectID {
        let written: String
        do {
            written = try input.value(String.self, forProperty: Self.property)
        } catch GeneratedContentError.propertyNotFound {
            throw ObjectToolError.missingArguments(tool, missing: [Self.property], unexpected: [])
        }
        guard let object = objects.first(where: { $0.description == written }) else {
            throw UnofferedChoice(given: written, offered: objects.map(\.description), argument: Self.property)
        }
        return object
    }
}

/// Uses one of your objects: shows what it holds now, and offers its actions.
/// Reads one object: what it holds now, and what it takes. Its actions are offered after it.
public struct ObjectReadTool: HailCore.Tool {
    public typealias Input = EmptyToolInput
    let session: ObjectSession
    let handle: ObjectID
    let type: String
    /// What the object is for, as it says itself.
    var purpose: String? = nil
    /// The object's own name: its actions' tools start with it.
    public var name: String { handle.description }
    public var description: String {
        purpose.map { "\($0)." } ?? "What \(type) `\(handle)` holds now, and what it takes."
    }
    public func effect(for input: Input) throws -> UseObjectEffect { UseObjectEffect(session: session, handle: handle) }
    public func run(_ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<UseObjectEffect>)
        async throws -> CallReturn
    {
        try await UseObjectEffect.run(in: token)
    }
}

/// Reads one of the objects of a type an action returned, chosen by its id: what it holds now, and
/// what it takes. Its actions are offered after it.
public struct TypedReadTool: HailCore.Tool {
    public typealias Input = GeneratedContent
    let session: ObjectSession
    let receiver: Receiver
    let type: String
    private let parameters: GenerationSchema

    init(session: ObjectSession, type: String, among ids: [ObjectID]) throws {
        self.session = session
        self.type = type
        receiver = .typed(type, among: ids)
        let schema = receiver.schema(nil) ?? [:]
        parameters = try JSONDecoder().decode(GenerationSchema.self, from: JSONEncoder().encode(schema))
    }

    public var name: String { "object_\(type)" }
    public var description: String { "What a `\(type)` holds now, and what it takes." }
    public var schema: ToolDefinition { ToolDefinition(name: name, description: description, parameters: parameters) }
    public func effect(for input: Input) throws -> UseObjectEffect {
        let given = try JSONDecoder().decode(DiscoveryJSON.self, from: Data(input.jsonString.utf8))
        return UseObjectEffect(session: session, handle: try receiver.choosing(in: given, for: name).id)
    }
    public func run(_ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<UseObjectEffect>)
        async throws -> CallReturn
    {
        try await UseObjectEffect.run(in: token)
    }
}

public struct UseObjectTool: HailCore.Tool {
    public typealias Input = GeneratedContent
    let session: ObjectSession
    /// Your objects, to choose from.
    let objects: YourObject
    public let name = "use_object"
    public let description =
        "Open an object to see its current values and available actions. Opening it does not run an action."
    private let parameters: GenerationSchema

    init(session: ObjectSession, objects: [ObjectID]) throws {
        self.session = session
        self.objects = YourObject(objects: objects)
        self.parameters = try GenerationSchema(
            root: DynamicGenerationSchema(name: "UseObject", properties: [self.objects.property("The object to use.")]),
            dependencies: [])
    }

    public var schema: ToolDefinition { ToolDefinition(name: name, description: description, parameters: parameters) }

    public func effect(for input: Input) throws -> UseObjectEffect {
        UseObjectEffect(session: session, handle: try objects.object(in: input, for: name))
    }
    public func run(_ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<UseObjectEffect>)
        async throws -> CallReturn
    {
        try await UseObjectEffect.run(in: token)
    }
}

/// Changes one of your objects to its new Swift code.
public struct EditObjectTool: HailCore.Tool {
    public typealias Input = GeneratedContent
    let session: ObjectSession
    /// Your objects, and those being written, to choose from: the only ones it can change.
    let choices: [CodeTarget]
    /// The code pages it's offered on, from the bottom: the one it opens goes on top of them.
    let under: [CodeTarget]
    public let name = "edit_object"
    public let description = "Open an object's code page, where its Swift is changed and saved."
    private let parameters: GenerationSchema

    init(session: ObjectSession, objects: [ObjectID], writing: [String] = [], under: [CodeTarget] = []) throws {
        self.session = session
        self.choices = objects.map(CodeTarget.object) + writing.map(CodeTarget.unmade)
        self.under = under
        self.parameters = try GenerationSchema(
            root: DynamicGenerationSchema(
                name: "EditObject",
                properties: [
                    .init(
                        name: YourObject.property, description: "The object to change.",
                        schema: .init(type: String.self, guides: [.anyOf(choices.map(\.description))]))
                ]),
            dependencies: [])
    }

    public var schema: ToolDefinition { ToolDefinition(name: name, description: description, parameters: parameters) }

    public func effect(for input: Input) throws -> EditObjectEffect {
        guard let written = try input.text(YourObject.property) else {
            throw ObjectToolError.missingArguments(name, missing: [YourObject.property], unexpected: [])
        }
        guard let target = choices.first(where: { $0.description == written }) else {
            throw UnofferedChoice(given: written, offered: choices.map(\.description), argument: YourObject.property)
        }
        return EditObjectEffect(session: session, target: target, under: under)
    }
    public func run(
        _ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<EditObjectEffect>
    ) async throws -> CallReturn {
        let opening = try await EditObjectEffect.run(in: token)
        return await session.landing("\(opening.target)'s code page.", on: opening.address)
    }
}

/// Changes who may use one of your objects: this chat's members, its admins, or everyone, as far
/// as using it, changing it too, or not at all.
public struct ShareObjectTool: HailCore.Tool {
    public typealias Input = GeneratedContent
    static let withProperty = "with"
    static let levelProperty = "level"
    let session: ObjectSession
    /// Your objects, to choose from: the only ones it can share.
    let objects: YourObject
    public let name = "share_object"
    public let description = "Change who may use an object, and how far."
    private let parameters: GenerationSchema

    init(session: ObjectSession, objects: [ObjectID]) throws {
        self.session = session
        self.objects = YourObject(objects: objects)
        self.parameters = try GenerationSchema(
            root: DynamicGenerationSchema(
                name: "ShareObject",
                properties: [
                    self.objects.property("The object to share."),
                    .init(
                        name: Self.withProperty, description: "Whom.",
                        schema: .init(type: String.self, guides: [.anyOf(SharingAudience.allCases.map(\.rawValue))])),
                    .init(
                        name: Self.levelProperty,
                        description: "read uses it; write also changes it and who may use it; none takes it away.",
                        schema: .init(type: String.self, guides: [.anyOf(SharingLevel.allCases.map(\.rawValue))])),
                ]),
            dependencies: [])
    }

    public var schema: ToolDefinition { ToolDefinition(name: name, description: description, parameters: parameters) }

    public func effect(for input: Input) throws -> ShareObjectEffect {
        let (audience, level) = try Self.sharing(in: input, for: name)
        return ShareObjectEffect(
            session: session, handle: try objects.object(in: input, for: name), audience: audience, level: level)
    }

    /// Whom the arguments share with, and how far, each one of those offered.
    static func sharing(in input: Input, for tool: String) throws -> (SharingAudience, SharingLevel) {
        let with = try input.text(withProperty)
        let level = try input.text(levelProperty)
        guard let with, let level else {
            let missing = [with == nil ? withProperty : nil, level == nil ? levelProperty : nil]
            throw ObjectToolError.missingArguments(tool, missing: missing.compactMap { $0 }, unexpected: [])
        }
        guard let audience = SharingAudience(rawValue: with) else {
            throw UnofferedChoice(given: with, offered: SharingAudience.allCases.map(\.rawValue), argument: withProperty)
        }
        guard let reach = SharingLevel(rawValue: level) else {
            throw UnofferedChoice(given: level, offered: SharingLevel.allCases.map(\.rawValue), argument: levelProperty)
        }
        return (audience, reach)
    }

    public func run(
        _ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<ShareObjectEffect>
    ) async throws -> CallReturn {
        try await ShareObjectEffect.run(in: token)
        let (handle, audience, level) = token.withConfiguration { ($0.handle, $0.audience, $0.level) }
        return switch level {
        case .read: try await session.page("\(handle) is shared with \(audience.rawValue): they may use it.")
        case .write: try await session.page("\(handle) is shared with \(audience.rawValue): they may use and change it.")
        case .none: try await session.page("\(handle) is no longer shared with \(audience.rawValue).")
        }
    }
}

/// Copies one of your objects as a new one: the same behavior, starting as it started, and its
/// own from then on.
/// Removes one of your objects, for good. A root tool, beside editing: `<handle>_…` names are only
/// an object's own actions and steps.
public struct RemoveObjectTool: HailCore.Tool {
    public typealias Input = GeneratedContent
    let session: ObjectSession
    /// Your objects, to choose from: the only ones it can remove.
    let objects: YourObject
    public let name = "remove_object"
    public let description = "Permanently remove an object."
    private let parameters: GenerationSchema

    init(session: ObjectSession, objects: [ObjectID]) throws {
        self.session = session
        self.objects = YourObject(objects: objects)
        self.parameters = try GenerationSchema(
            root: DynamicGenerationSchema(
                name: "RemoveObject", properties: [self.objects.property("The object to remove.")]),
            dependencies: [])
    }

    public var schema: ToolDefinition { ToolDefinition(name: name, description: description, parameters: parameters) }

    public func effect(for input: Input) throws -> RemoveObjectEffect {
        RemoveObjectEffect(session: session, handle: try objects.object(in: input, for: name))
    }
    public func run(
        _ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<RemoveObjectEffect>
    ) async throws -> CallReturn {
        try await RemoveObjectEffect.run(in: token)
        let handle = token.withConfiguration { $0.handle }
        // There's one object fewer to choose from: the root's tools offer what there is now.
        return try await session.page("Removed \(handle).").offering(try await ObjectTools(session: session).offered())
    }
}

/// One step that makes an object, Erlang underneath: `<handle>_on`, one `receive` clause
/// (message, argument patterns, guard, body); `<handle>_data`, a field of its state;
/// `<handle>_remove_event`, taking a clause out; and `<handle>_set_value`, its own state when it
/// follows the rules of another, as an Erlang module is spawned again with state of its own.
extension GeneratedContent {
    /// A property's content, if it has one.
    func property(_ name: String) -> GeneratedContent? {
        guard case .structure(let properties, _) = kind, let property = properties[name], property.kind != .null else {
            return nil
        }
        return property
    }
}

/// A choice the step doesn't offer, such as a kind of data that isn't one.
struct UnofferedChoice: Error, CustomStringConvertible {
    let given: String
    let offered: [String]
    /// Which argument it was given for, such as `do`.
    var argument: String? = nil
    var description: String {
        (argument.map { "`\($0)` is `\(given)`, which isn't offered." } ?? "`\(given)` isn't offered.")
            + " Choose one of: \(offered.joined(separator: ", "))."
    }
}

extension GeneratedContent {
    /// The text of an optional property, or nil when it's missing or blank.
    func text(_ property: String) throws -> String? {
        let text = try value(String?.self, forProperty: property)?.trimmed(while: { $0.isWhitespace && !$0.isNewline })
        return text?.isEmpty == false ? text : nil
    }
}

@Generable
public struct ObjectToolsFindInput: Sendable {
    @Guide(description: "Words for what you need, in your own words.")
    public let query: String
}

/// Explains one thing an object's code can use in full: an object, a tool function or a value type,
/// with what it names next.
public struct ExplainDeclarationTool: HailCore.Tool {
    public typealias Input = GeneratedContent
    static let property = "declaration"
    let session: ObjectSession
    /// The type of the object whose code it's for.
    let type: String
    public let name = "explain_declaration"
    public let description =
        "How code writes it, and what each of its parts means: its fields, cases or methods. Then the declarations it names."
    private let parameters: GenerationSchema

    init(session: ObjectSession, type: String) throws {
        self.session = session
        self.type = type
        self.parameters = try GenerationSchema(
            root: DynamicGenerationSchema(
                name: "ExplainDeclaration",
                properties: [
                    .init(name: Self.property, description: "Its name, as the code page lists it.", schema: .init(type: String.self))
                ]),
            dependencies: [])
    }

    public var schema: ToolDefinition { ToolDefinition(name: name, description: description, parameters: parameters) }

    public func effect(for input: Input) throws -> ObjectDeclarationEffect {
        guard let declared = try input.text(Self.property) else {
            throw ObjectToolError.missingArguments(name, missing: [Self.property], unexpected: [])
        }
        return ObjectDeclarationEffect(session: session, type: type, declared: declared)
    }
    public func run(
        _ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<ObjectDeclarationEffect>
    ) async throws -> CallReturn {
        .text(try await ObjectDeclarationEffect.run(in: token))
    }
}

/// Writes the object's whole Swift, as Claude Code's and OpenCode's `write` write a
/// file: for a new object, or one written again.
public struct WriteCodeTool: HailCore.Tool {
    @Generable(description: "The object's code.")
    public struct Input: Sendable {
        @Guide(description: "Its whole code: the object's actor.")
        public let code: String
    }

    let session: ObjectSession
    let target: CodeTarget
    /// The code pages below its own, from the bottom.
    var under: [CodeTarget] = []
    public let name = "write_code"
    public let description = "Write the object's whole code."

    public func effect(for input: Input) throws -> WriteObjectCodeEffect {
        WriteObjectCodeEffect(session: session, target: target, code: input.code)
    }
    public func run(
        _ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<WriteObjectCodeEffect>
    ) async throws -> CallReturn {
        try await session.answer(try await WriteObjectCodeEffect.run(in: token), under: under)
    }
}

/// Changes part of the object's code, as Claude Code's and OpenCode's `edit` change a file:
/// `old_string` replaced with `new_string`, once, or everywhere with `replace_all`.
public struct EditCodeTool: HailCore.Tool {
    public typealias Input = GeneratedContent
    static let oldProperty = "old_string"
    static let newProperty = "new_string"
    static let allProperty = "replace_all"
    let session: ObjectSession
    let target: CodeTarget
    /// The code pages below its own, from the bottom.
    var under: [CodeTarget] = []
    public let name = "edit_code"
    public let description = "Replace old_string with new_string in the object's code."
    private static let parameters = try! GenerationSchema(
        root: DynamicGenerationSchema(
            name: "EditCode",
            properties: [
                .init(
                    name: oldProperty, description: "The code to replace.",
                    schema: .init(type: String.self)),
                .init(name: newProperty, description: "The code to put in its place.", schema: .init(type: String.self)),
                .init(
                    name: allProperty, description: "Replace every place old_string is.",
                    schema: .init(type: Bool.self), isOptional: true),
            ]),
        dependencies: [])

    public var schema: ToolDefinition {
        ToolDefinition(name: name, description: description, parameters: Self.parameters)
    }

    public func effect(for input: Input) throws -> EditObjectCodeEffect {
        // Code is quoted as it is: its whitespace is never trimmed.
        let old = try input.value(String?.self, forProperty: Self.oldProperty)
        let new = try input.value(String?.self, forProperty: Self.newProperty)
        guard let old, let new else {
            let missing = [old == nil ? Self.oldProperty : nil, new == nil ? Self.newProperty : nil]
            throw ObjectToolError.missingArguments(name, missing: missing.compactMap { $0 }, unexpected: [])
        }
        let all = try input.value(Bool?.self, forProperty: Self.allProperty) ?? false
        return EditObjectCodeEffect(session: session, target: target, change: CodeEdit(old: old, new: new, all: all))
    }
    public func run(
        _ input: Input, in scope: borrowing ToolScope<Never>, token: borrowing EffectToken<EditObjectCodeEffect>
    ) async throws -> CallReturn {
        try await session.answer(try await EditObjectCodeEffect.run(in: token), under: under)
    }
}
