import DistributedCluster
import Testing
import TurgaiCalls
import TurgaiPeople
import TurgaiSpaces
import TurgaiTimers

@testable import TurgaiObjects

/// How often a person following a space's tasks was told they changed.
actor TasksHeard {
    private(set) var count = 0

    func add() {
        count += 1
    }

    /// How often it was told, once it's `count` times, or after two seconds: it's told a moment after
    /// the change.
    func told(_ count: Int) async -> Int {
        for _ in 0..<100 where self.count < count { try? await Task.sleep(for: .milliseconds(20)) }
        return self.count
    }
}

/// `space`'s tasks on `node`, followed from now on by the person whose `scope` it is, one of its
/// people, as their app does: through their connection, which hears while it's held.
func listening(to space: SpaceID, as scope: CallScope, on node: ClusterSystem) async throws
    -> (UserConnection, TasksHeard)
{
    let heard = TasksHeard()
    let connection = UserConnection(actorSystem: node) { change in
        if case .space(_, .tasks) = change { await heard.add() }
    }
    let person = try UserID(try #require(scope.person))
    _ = try await User.identified(by: person, on: node).follow(.space(space.address, .tasks), from: connection)
    try await Space.identified(by: space, on: node).join(.tasks, by: person)
    return (connection, heard)
}

/// `space`'s tasks kept now, as its list shows them.
func keptTasks(in space: SpaceID, on node: ClusterSystem) async throws -> [KeptTask] {
    let keeper = TimerKeeper(on: node)
    return try await (keeper.schedules() + keeper.timers()).compactMap { KeptTask($0, in: space) }
}
