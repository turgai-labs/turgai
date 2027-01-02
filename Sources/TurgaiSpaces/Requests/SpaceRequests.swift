import AttributedCalls
import Distributed
import DistributedCluster
import DurableWorkflows
import EventSourcing
import RunningActors
import TurgaiCalls
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A space's requests, kept by an actor with a journal of its own: those that wait for an answer,
/// and those that ended whose work that stopped for them isn't told yet. What a request is and
/// does is ``Request``'s: this holds them, and sees that whoever's work stopped is told, again
/// after a restart, until they are. Only its space calls it, having decided who may.
@EventSourced
@VirtualActor
public distributed actor SpaceRequests {
    public typealias Event = Request.Event
    public typealias ActorSystem = ClusterSystem
    public typealias State = [Request]
    public var state: [Request] = []

    public let snapshotting: Snapshotting<Request.Event, [Request]> = .every(numberOfEvents: 50, retention: .keepLast(2))

    private let space: SpaceID

    /// It sleeps once everyone whose work stopped for a request that ended is told: what waits is
    /// in its journal.
    public func shouldDeactivate() async -> Bool {
        state.untold.isEmpty
    }

    /// Its space's, as its id says: the space that owns it.
    public init(actorSystem: ClusterSystem, id: VirtualActorID) async throws {
        self.actorSystem = actorSystem
        self.space = try SpaceID(of: id)
        try await actorSystem.journal.register(actor: self, with: "turgai-requests-\(space.rawValue.uuidString)")
    }

    public static func actorID(for space: SpaceID) -> VirtualActorID {
        .owned(by: space.address, "requests", "requests")
    }

    /// The requests of the space `space`, wherever and whenever they run.
    static func of(_ space: SpaceID, on actorSystem: ClusterSystem) async throws -> SpaceRequests {
        try await actorSystem.virtualActors.getActor(identifiedBy: actorID(for: space))
    }

    /// The request that waits for what was asked, and whether it's new.
    public struct Asking: Hashable, Codable, Sendable {
        public let waits: Request.Asked
        public let new: Bool
    }

    /// Someone's work asks for what `asked` says: the request that waits for it, the one that asks
    /// the same already, or else this one, from now on.
    distributed func ask(_ asked: Request.Asked) async throws -> Asking {
        try await emit { state in
            if let waits = state.waiting(for: asked) { return ([], Asking(waits: waits, new: false)) }
            return (state.decide(.ask(asked)), Asking(waits: asked, new: true))
        }
    }

    /// Those that wait, oldest asked first.
    distributed func waiting() -> [Request.Asked] {
        state.waiting
    }

    /// The request `id`, while it waits.
    distributed func waiting(_ id: Request.ID) -> Request.Asked? {
        state.waiting.first { $0.id == id }
    }

    /// The request `id` answered as `answer` says, by someone its space let decide: whoever's work
    /// stopped for it is told.
    /// - Returns: Whether it counted, as a request still waiting.
    distributed func answer(_ id: Request.ID, _ answer: Request.Answer) async throws -> Bool {
        let counted = try await emit { state in
            let events = state.decide(.answer(id, answer))
            return (events, !events.isEmpty)
        }
        if counted { await tell() }
        return counted
    }

    /// The requests `ids`, each still waiting, closed with no answer, as `closing` says: whoever's
    /// work stopped for each is told.
    /// - Returns: Those that closed.
    distributed func close(_ ids: Set<Request.ID>, as closing: Request.Closing) async throws -> [Request.Asked] {
        let closed = try await emit { state in
            let events = state.decide(.close(ids, closing))
            let closed = Set(events.compactMap { if case .closed(let id, _) = $0 { id } else { nil } })
            return (events, state.waiting.filter { closed.contains($0.id) })
        }
        if !closed.isEmpty { await tell() }
        return closed
    }

    /// Whoever's work stopped for the request `id` was told how it ended.
    distributed func told(_ id: Request.ID) async throws {
        try await emit { state in (state.decide(.told(id)), ()) }
    }

    // MARK: Telling

    /// Whoever's work stopped for a request that ended is told, durably: each telling is handed to
    /// a workflow of its own, which tells them, again when they can't be reached and across a
    /// restart, and says here once they're told. Handing over is work its node keeps running.
    private func tell() async {
        guard !state.untold.isEmpty else { return }
        let id = Self.actorID(for: space)
        await actorSystem.runningActors.keep(SpaceRequests.self, id: id, for: space) { [weak self] in
            await self?.whenLocal { await $0.handingOver() }
        }.value
    }

    private func handingOver() async {
        guard let workflows = actorSystem.settings.plugins[DurableWorkflowsPlugin.pluginKey] else {
            actorSystem.log.error("A node with no workflows can't tell how a request ended")
            return
        }
        for request in state.untold {
            guard let ending = request.untold else { continue }
            do {
                try await workflows.start(
                    type: TellOutcomeWorkflow.self,
                    options: WorkflowOptions(
                        id: Request.Ended.telling(request.id), retryPolicy: Request.Ended.retryPolicy),
                    input: Request.Ended(request.asked, ending, in: space))
            } catch {
                actorSystem.log.warning(
                    "The telling of how a request ended wasn't started",
                    metadata: ["request": "\(request.id)", "error": "\(error)"])
            }
        }
    }

    /// How requests that were telling how they ended are brought back as a node starts: they
    /// finish it.
    public static let recovery = RunningActors.Recovery.of(
        SpaceRequests.self, keptFor: SpaceID.self
    ) { requests, space in
        try await CallChain.asWork(of: actorID(for: space)) { try await requests.recovered() }
    }

    /// Brought back after a restart: whoever is still to be told is.
    public distributed func recovered() async {
        await tell()
    }

    public func handleEvent(_ event: Request.Event) {
        state = state.evolve(event)
    }
}
