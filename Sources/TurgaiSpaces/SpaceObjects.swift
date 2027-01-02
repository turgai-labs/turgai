import AttributedCalls
import DiscoverableActors
import Distributed
import DistributedCluster
import Hail
import TurgaiCalls
import TurgaiObjects
import TurgaiPeople
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A space's objects are its own: it lists them, for one of its people, and says what work that
/// starts in it may do.
extension Space {
    /// Its objects, as `person`, one of its people, may see them: those every space has from the
    /// start, its scheduler and its timers, its pages, and those made in it. Not its bots, which
    /// are listed apart. The list is its own: built here, with what they may do now. Refused for
    /// someone who isn't in it.
    public distributed func objects(for person: TurgaiPeople.UserID) async throws -> [ListedObject] {
        let space = try made()
        let scope = try space.scope(of: person)
        let made = try await DynamicObjects.of(
            reachedBy: try await state.id.reference(on: actorSystem), on: actorSystem)
        let entries = try await CallChain.asking(scope, in: nil) {
            try await BuiltIn.entries(in: state.id, made, on: actorSystem) + (try await made.held())
        }
        // One whose node is gone can't be reached until it starts again.
        return entries.map { entry in
            let gone = DynamicObject.identity(of: entry.object.id).map { space.objects[$0] == .gone } ?? false
            return ListedObject(entry: entry, available: !gone)
        }
    }

    /// Its bots, as objects a turn for `person` may ask, each by what it's called: none when they
    /// may not use its bots. Not `asking`, the bot whose turn it is, which can't ask itself while
    /// it answers.
    public distributed func botObjects(for person: TurgaiPeople.UserID, besides asking: Role?) async throws
        -> [ObjectEntry]
    {
        let space = try made()
        guard space.permissions(of: person)?.bots != nil else { return [] }
        return try await Agent.offered(
            space.bots.all.filter { Role($0.id.role) != asking }, in: state.id, on: actorSystem)
    }

    /// Whether a call through `chain` may go as far as `level` with `object`, shared as `access`
    /// says, as its space has whoever asked now. One of the space's own objects, working by
    /// itself, that may not use another asks its space, as it asks for a tool: allowed once or
    /// from now on, it's let in; else whoever decides for the space is asked, with the request that
    /// waits for them.
    public static let decides:
        @Sendable (Access, AccessLevel, ObjectID, CallChain, CallActor?, ClusterSystem) async throws -> CallDecision = {
            access, level, object, chain, caller, system in
            let space = try await Space.identified(by: chain.scope.space, on: system)
            if try await space.decide(access, level, for: chain, calledBy: caller) { return .allowed }
            guard level == .read, let asking = Party.asking, asking.person == nil, case .virtual(let id) = object,
                let wanted = id.spaceActor, wanted.space == chain.scope.space
            else { return .refused }
            switch try await space.decide(using: wanted, for: chain) {
            case .allowed: return .allowed
            case .refused: return .refused
            case .asked(let asked): return .asked(asked.id)
            }
        }

    /// What work that starts for `asker` in `space` may do, as the space says now: what a node's
    /// objects ask it.
    public static let opens: @Sendable (Party, SpaceAddress, ClusterSystem) async throws -> CallScope = {
        asker, space, system in
        try await Space.identified(by: space, on: system).opening(scopeOf: asker)
    }
}

// MARK: The room its people follow it in

/// A space is the room its people follow it in, as swift-chat's room is: one of them joins what
/// they follow of it, and it tells those who joined each time that changes. It keeps who's online
/// by person, never their integrations, which are each person's own.
extension Space {
    /// `person`, one of its people, following `topic` of it from now on: told each time it changes.
    /// Refused for someone who isn't in it.
    public distributed func join(_ topic: SpaceTopic, by person: TurgaiPeople.UserID) throws {
        _ = try made().scope(of: person)
        online[topic, default: []].insert(person)
    }

    /// `person` no longer following `topic`.
    public distributed func leave(_ topic: SpaceTopic, by person: TurgaiPeople.UserID) {
        online[topic]?.remove(person)
        if online[topic]?.isEmpty == true { online[topic] = nil }
    }

    /// `topic` of it changed, as one of its things says: those following it are told, after what
    /// they were told before, and all at once. Whoever told it doesn't wait. One who no longer
    /// follows it is dropped.
    public distributed func changed(_ topic: SpaceTopic) async throws {
        let told = online[topic] ?? []
        guard !told.isEmpty else { return }
        let address = state.id.address
        let system = actorSystem
        let before = telling
        telling = Task {
            await before?.value
            let left = await withTaskGroup(of: TurgaiPeople.UserID?.self) { group in
                for person in told {
                    group.addTask {
                        do {
                            let follows = try await User.identified(by: person, on: system).changed(topic, in: address)
                            return follows ? nil : person
                        } catch {
                            system.log.warning(
                                "A person wasn't told of their space",
                                metadata: ["space": "\(address)", "person": "\(person)", "error": "\(error)"])
                            return person
                        }
                    }
                }
                var left: [TurgaiPeople.UserID] = []
                for await person in group { if let person { left.append(person) } }
                return left
            }
            for person in left { leave(topic, by: person) }
        }
    }
}

/// Where its objects are: each joins as it starts, and one whose node is gone is unavailable until
/// it starts again.
extension Space {
    /// The object `identity`, one of its own, started on `node`. Those following its objects are
    /// told when that's news.
    public distributed func joined(_ identity: ObjectIdentity, on node: Cluster.Node) async throws {
        guard !(try await run(.objectJoined(identity, on: node))).isEmpty else { return }
        try await changed(.objects)
    }

    /// The cluster's nodes as `news` says: its objects on nodes that are gone are unavailable, and
    /// those following its objects are told.
    func nodesChanged(_ news: NodesNews) async {
        guard let space = state.space else { return }
        let on = Set(space.objects.values.compactMap { if case .on(let node) = $0 { node } else { nil } })
        let gone =
            switch news {
            case .alive(let alive): on.subtracting(alive)
            case .gone(let node): on.intersection([node])
            }
        guard !gone.isEmpty else { return }
        do {
            guard !(try await run(.nodesGone(gone))).isEmpty else { return }
            try await changed(.objects)
        } catch {
            actorSystem.log.warning(
                "A space didn't mark its objects on a gone node",
                metadata: ["space": "\(space.id)", "error": "\(error)"])
        }
    }
}

/// What waits to use its objects: each request ends, answered, satisfied by a share, or withdrawn,
/// and whoever asked is told; nothing waits for nothing.
extension Space {
    /// Who may use the object `identity` is now `access`: each request waiting to use it whose
    /// asker may now closes, as satisfied, and what waited on it is decided again.
    public distributed func accessChanged(of identity: ObjectIdentity, to access: Access) async throws {
        guard let used = DynamicObject.actorID(for: identity, in: state.id.address).spaceActor else { return }
        let space = try made()
        let satisfied = try await requests().waiting().filter { asked in
            guard asked.actions == [.use(used)] else { return false }
            do {
                return access.allows(try space.scope(of: asked.by), .read)
            } catch {
                return false
            }
        }
        try await close(satisfied, as: .satisfied)
    }

    /// The object `identity` was removed: the space's rules for what goes through it, and for its
    /// own work, go with it, so one made later under its name starts with none; and what was asked
    /// through it, by it, or to use it, closes, as withdrawn.
    public distributed func removed(_ identity: ObjectIdentity) async throws {
        guard let object = DynamicObject.actorID(for: identity, in: state.id.address).spaceActor else { return }
        try await run(.dropRules(through: .object(object)))
        try await close(try await requests().waiting().filter { $0.isGone(with: object) }, as: .withdrawn)
    }

    /// Whether `request` still waits for whoever decides: a call that waits on it asks, once it
    /// waits, so an answer given before then isn't missed.
    public distributed func isWaiting(_ request: Request.ID) async throws -> Bool {
        try await requests().waiting(request) != nil
    }

    /// The object asking, as its own work, no longer needs to use the object `identity`: what it
    /// asked closes, as withdrawn.
    public distributed func withdrawn(using identity: ObjectIdentity) async throws {
        guard let chain = CallChain.current else { throw CallOnBehalfOfNoOne(actor: .actor(self.id)) }
        guard let used = DynamicObject.actorID(for: identity, in: state.id.address).spaceActor else { return }
        guard let asker = Party.asking, asker == chain.scope.asker, case .actor(let using) = asker else { return }
        let asked = try await requests().waiting().filter {
            $0.asks([.use(used)], for: asker, through: .object(using), stopped: using)
        }
        try await close(asked, as: .withdrawn)
    }
}

/// What a space hears of the cluster's nodes: those alive now, or one that's gone.
enum NodesNews: Sendable {
    case alive(Set<Cluster.Node>)
    case gone(Cluster.Node)
}

/// What its objects tell it, through the reference each is started with.
extension Space: TurgaiObjects.SpaceReference {}

/// One of a space's objects, as a person's list shows it: what it is, and whether it can be reached
/// now.
public struct ListedObject: Codable, Sendable {
    public let entry: ObjectEntry
    /// Whether it can be reached: not while the node it was on is gone, until it starts again.
    public let available: Bool
}
