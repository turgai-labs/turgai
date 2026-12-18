import AttributedCalls
import Distributed
import DistributedCluster
import EventSourcing
import RunningActors
import TurgaiCalls
import TurgaiObjects
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What's asked of a space, as its own actor with a journal of its own: each request, from asked
/// to answered, spent or closed; what the space agrees to without asking; and what an answer
/// still has to change, the space's sharing and whoever of its own actors asked, which it does in
/// order, again after a restart, until it's done. Only its space calls it, having decided who may.
@EventSourced
@VirtualActor
public distributed actor SpaceRequests {
    public typealias Event = RequestsEvent
    public typealias ActorSystem = ClusterSystem
    public typealias State = RequestsState
    public var state: RequestsState

    public let snapshotting: Snapshotting<RequestsEvent, RequestsState> = .every(
        numberOfEvents: 50,
        retention: .keepLast(2)
    )

    /// It sleeps once nothing an answer changes is still to be done: what's asked and answered is
    /// in its journal.
    public func shouldDeactivate() async -> Bool {
        !state.hasNotices
    }

    /// Its space's, as its id says: the space that owns it.
    public init(actorSystem: ClusterSystem, id: VirtualActorID) async throws {
        let space = try SpaceID(of: id)
        self.actorSystem = actorSystem
        self.state = RequestsDecider.initial(space)
        try await actorSystem.journal.register(actor: self, with: Self.persistenceID(for: space))
    }

    public static func actorID(for space: SpaceID) -> VirtualActorID {
        .owned(by: space.address, "requests", "requests")
    }

    public static func persistenceID(for space: SpaceID) -> String {
        "turgai-space-requests-\(space.rawValue.uuidString)"
    }

    /// The requests of the space `space`, wherever and whenever they run.
    static func of(_ space: SpaceID, on actorSystem: ClusterSystem) async throws -> SpaceRequests {
        try await actorSystem.virtualActors.getActor(identifiedBy: actorID(for: space))
    }

    // MARK: Deciding

    /// `asker` needs exactly `request`, which what they may and what's shared with them doesn't
    /// allow: agreed to, or allowed once and spent, it's granted; otherwise it's refused, with the
    /// request that waits for whoever decides, asked now, in `place`, or before.
    distributed func decide(_ request: ExactRequest, by asker: Party, in place: ConversationAddress?) async throws
        -> RequestsDecision
    {
        let events = try await run(.decide(request, by: asker, id: AccessRequestID(UUID()), in: place))
        let asked = events.lazy.compactMap { if case .asked(let asked) = $0 { asked } else { nil } }.first
        if state.policy.agrees(to: request) || events.contains(where: { if case .spent = $0 { true } else { false } }) {
            return RequestsDecision(decision: .granted, asked: nil)
        }
        let open = asked ?? state.request(for: request, by: asker).flatMap { $0.standing == .waiting ? $0 : nil }
        return RequestsDecision(decision: .refused(open), asked: asked)
    }

    /// What's allowed `asker` once, spent as their work starts.
    distributed func spendOnce(for asker: Party) async throws -> Set<ExactRequest> {
        let allowed = Set(
            state.requests.values.filter { $0.by == asker && $0.standing == .allowedOnce }.map(\.request))
        guard !allowed.isEmpty else { return [] }
        try await run(.spendOnce(for: asker))
        return allowed
    }

    // MARK: Answering and closing

    /// The request `id`, while it's open.
    distributed func open(_ id: AccessRequestID) -> AccessRequest? {
        state.requests[id]
    }

    /// What waits for an answer, oldest asked first.
    distributed func waiting() -> [AccessRequest] {
        state.waiting
    }

    /// Whether `id` still waits for whoever decides.
    distributed func isWaiting(_ id: AccessRequestID) -> Bool {
        state.requests[id]?.standing == .waiting
    }

    /// The request `id` answered as `answer` says, by someone its space let decide, sharing what
    /// `sharing` says: what that changes is done.
    /// - Returns: Whether it counted, as a request still waiting.
    distributed func answer(_ id: AccessRequestID, _ answer: AccessAnswer, sharing: Sharing?) async throws -> Bool {
        guard !(try await run(.answer(id, answer, sharing: sharing))).isEmpty else { return false }
        await carryOut()
        return true
    }

    /// The requests `ids`, each still waiting, closed as `closing` says: what that changes is done.
    /// - Returns: Whether any closed.
    distributed func close(_ ids: Set<AccessRequestID>, as closing: RequestClosing) async throws -> Bool {
        try await ending(.close(ids, closing))
    }

    /// What `asker` asked to run, exactly `request`, isn't needed any more.
    distributed func withdraw(_ request: ExactRequest, by asker: Party) async throws -> Bool {
        try await ending(.withdraw(request, by: asker))
    }

    /// `used` was removed: each request waiting to use it closes, as withdrawn.
    distributed func usedRemoved(_ used: SpaceActor) async throws -> Bool {
        try await ending(.usedRemoved(used))
    }

    /// What the space agrees to without asking whoever decides.
    distributed func policy() -> RequestPolicy {
        state.policy
    }

    /// What the space agrees to without asking whoever decides is as `policy` says, as someone its
    /// space let configure it says: what waits for an answer it now agrees to goes on.
    /// - Returns: Whether it changed.
    distributed func setPolicy(_ policy: RequestPolicy) async throws -> Bool {
        try await ending(.setPolicy(policy))
    }

    private func ending(_ command: RequestsCommand) async throws -> Bool {
        guard !(try await run(command)).isEmpty else { return false }
        await carryOut()
        return true
    }

    // MARK: Carrying out

    /// What answers and closings still have to change, done as work its node keeps running: the
    /// space shares what they share, then whoever of its own actors asked is told how each ended.
    /// What isn't done when the node stops is done as it starts again.
    private func carryOut() async {
        guard state.hasNotices else { return }
        let space = state.space
        await actorSystem.runningActors.keep(
            SpaceRequests.self, id: Self.actorID(for: space), for: space
        ) {
            [weak self] in
            await self?.whenLocal { await $0.carryingOut() }
        }.value
    }

    private func carryingOut() async {
        let ordered = { (ids: [AccessRequestID]) in ids.sorted { $0.rawValue.uuidString < $1.rawValue.uuidString } }
        // Shared first: whoever's told to decide again finds it so.
        for id in ordered(Array(state.toShare.keys)) {
            guard let sharing = state.toShare[id] else { continue }
            do {
                let started = ContinuousClock.now
                try await Space.identified(by: state.space, on: actorSystem).share(sharing)
                try await run(.shared(id))
                actorSystem.log.info(
                    "What an answer shares shared",
                    metadata: ["request": "\(id)", "took": "\(ContinuousClock.now - started)"])
            } catch {
                actorSystem.log.warning(
                    "A space didn't share what an answer shares", metadata: ["request": "\(id)", "error": "\(error)"])
                return
            }
        }
        let reference: StoredReference
        do {
            reference = try await state.space.reference(on: actorSystem)
        } catch {
            actorSystem.log.warning("A space's requests couldn't tell who asked", metadata: ["error": "\(error)"])
            return
        }
        for id in ordered(Array(state.untold.keys)) {
            guard let untold = state.untold[id] else { continue }
            // Once is for the calls that waited on it, which spend it; with none, the next work's.
            let started = ContinuousClock.now
            let waited = await DynamicObject.answered(
                untold.asker, id, untold.ended, reachedBy: reference, on: actorSystem)
            actorSystem.log.info(
                "Who asked told how it ended", metadata: ["request": "\(id)", "took": "\(ContinuousClock.now - started)"])
            do {
                try await run(.told(id, spent: untold.ended == .granted && waited))
            } catch {
                actorSystem.log.warning(
                    "A space's requests didn't keep that who asked was told",
                    metadata: ["request": "\(id)", "error": "\(error)"])
            }
        }
    }

    /// How requests that were carrying out what answers change are brought back as a node starts:
    /// they finish it.
    public static let recovery = RunningActors.Recovery.of(
        SpaceRequests.self, keptFor: SpaceID.self
    ) { requests, space in
        try await Call.asWork(of: actorID(for: space)) { try await requests.recovered() }
    }

    /// Brought back after a restart: what answers still have to change is done.
    public distributed func recovered() async {
        await carryOut()
    }

    // MARK: Journal

    @discardableResult
    private func run(_ command: RequestsCommand) async throws -> [RequestsEvent] {
        try await emit { state in
            let events = RequestsDecider.decide(command, state)
            return (events, events)
        }
    }

    public func handleEvent(_ event: RequestsEvent) {
        state = RequestsDecider.evolve(state, event)
    }
}

/// How exactly a request was decided by a space's requests: with the request asked now, when one is.
public struct RequestsDecision: Codable, Hashable, Sendable {
    public let decision: RequestDecision
    public let asked: AccessRequest?
}
