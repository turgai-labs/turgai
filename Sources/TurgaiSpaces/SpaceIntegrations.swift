import Distributed
import DistributedCluster
import TurgaiObjects
import TurgaiPeople

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Why an integration stopped by itself: its platform refused it, say. It's run again a while later.
public struct IntegrationStopped: Hashable, Codable, Sendable, CustomStringConvertible {
    public let description: String

    public init(_ description: String) {
        self.description = description
    }
}

extension Space {
    /// Its integrations, as `person`, who may configure them, sees them.
    public distributed func integrations(for person: UserID) throws -> [Integration] {
        let space = try made()
        guard space.permissions(of: person)?.integrations == true else { throw SpaceRefusal.notAllowed }
        return space.integrations.values.sorted { $0.label.rawValue < $1.label.rawValue }
    }

    /// How its integration `id` should run now: as it's set up; none, to stop, when it's off,
    /// removed, or the space isn't active. What a run asks as it comes back after a restart.
    public distributed func toRun(_ id: IntegrationID) -> Integration? {
        guard case .active(let space) = state, let integration = space.integrations[id], integration.enabled else {
            return nil
        }
        return integration
    }

    /// Tells its integration `id`'s run how it should run now.
    func tellRun(of id: IntegrationID) async throws {
        try await IntegrationRun.of(id, in: state.id, on: actorSystem).set(toRun(id))
    }

    /// Tells each of its integrations' runs how it should run now: all stop while it's archived.
    func tellRuns() async throws {
        for id in state.space.map({ Array($0.integrations.keys) }) ?? [] { try await tellRun(of: id) }
    }

    /// Its integration `id`, as it's set up now: none once it's removed.
    public distributed func integration(_ id: IntegrationID) -> Integration? {
        state.space?.integrations[id]
    }

    /// `integration` a way into it, as `person`, who may configure its integrations, adds it: it runs
    /// from now on, while it's enabled.
    public distributed func addIntegration(_ integration: Integration, by person: UserID) async throws {
        try await run(.addIntegration(integration, by: person))
        try await tellRun(of: integration.id)
    }

    /// Its integration as `integration` says from now on, as `person`, who may configure them,
    /// changes it: run again as it is now.
    public distributed func changeIntegration(_ integration: Integration, by person: UserID) async throws {
        try await run(.changeIntegration(integration, by: person))
        try await tellRun(of: integration.id)
    }

    /// Its integration `id` removed, as `person`, who may configure them, asks: it stops.
    public distributed func removeIntegration(_ id: IntegrationID, by person: UserID) async throws {
        try await run(.removeIntegration(id, by: person))
        try await tellRun(of: id)
    }

}
