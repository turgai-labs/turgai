import DiscoverableActors
import DistributedCluster
import TurgaiCalls
import TurgaiObjects

/// A built-in object every space has: how its objects in a space are reached.
public struct BuiltIn: Sendable {
    /// Its objects in a space, started there.
    let objects: @Sendable (SpaceID, DynamicObjects, ClusterSystem) async throws -> [DiscoverableObject]

    /// Every built-in there is, in the order they're offered.
    public static let all: [BuiltIn] = [
        BuiltIn { space, _, system in
            [try DiscoverableObject.resolve(id: try await Scheduler.of(space, on: system).id, using: system)]
        },
        BuiltIn { space, _, system in
            [try DiscoverableObject.resolve(id: try await Timers.of(space, on: system).id, using: system)]
        },
        // Only where the node has a search to go through.
        BuiltIn { space, _, system in
            guard system.searchBackend != nil else { return [] }
            return [try DiscoverableObject.resolve(id: try await Search.of(space, on: system).id, using: system)]
        },
    ]

    /// The built-in objects of `space`, as the catalog lists them: those the call's chain may read.
    public static func entries(in space: SpaceID, _ objects: DynamicObjects, on system: ClusterSystem)
        async throws -> [ObjectEntry]
    {
        var entries: [ObjectEntry] = []
        for builtIn in all {
            for object in try await builtIn.objects(space, objects, system) {
                guard let virtual = object.id.virtualActorID else { continue }
                // Checked in where made objects are, where code finds it by its name, as agents are.
                await system.receptionist.checkIn(object, with: .virtualObjects(in: space.address))
                let description = try await object.describe()
                entries.append(
                    ObjectEntry(
                        id: .virtual(virtual), object: object, type: description.type,
                        description: description.description,
                        actions: description.actions.map { ObjectCatalog.signature($0.key, input: $0.value.input) }
                            .sorted(),
                        events: description.events.keys.sorted(), conforms: description.conforms))
            }
        }
        return entries
    }
}
