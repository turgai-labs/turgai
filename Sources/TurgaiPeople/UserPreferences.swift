import Distributed
import DistributedCluster
import EventSourcing
import TurgaiCalls

/// A page, as a person's preferences know it: which one they put where, not the page itself.
public struct PreferredPage: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

/// How the person arranges what they see, the same wherever they're signed in. Every part is
/// optional: a change is preferences with only what changes set, and what's journaled always reads
/// back as more parts come.
public struct Preferences: Codable, Sendable, Equatable {
    /// Each space's pages in the order the person put them; pages not in it come after, as listed.
    public var pageOrder: [SpaceAddress: [PreferredPage]]?

    public init(pageOrder: [SpaceAddress: [PreferredPage]]? = nil) {
        self.pageOrder = pageOrder
    }

    /// `change` over these: what it leaves unset stays, and a space's order it sets replaces only
    /// that space's.
    public func merging(_ change: Preferences) -> Preferences {
        Preferences(
            pageOrder: change.pageOrder.map { (pageOrder ?? [:]).merging($0) { _, changed in changed } } ?? pageOrder)
    }
}

/// Events in a person's preferences' journal.
public enum PreferencesEvent: Codable, Sendable, Equatable {
    /// What the person set, over what they had.
    case changed(Preferences)
}

/// A person's preferences, with a journal of their own: started by the person's `User` as it
/// starts, restored from it, and reached only through it.
@EventSourced
distributed actor UserPreferences {
    typealias Event = PreferencesEvent
    typealias ActorSystem = ClusterSystem
    typealias State = Preferences

    var state = Preferences()

    let snapshotting: Snapshotting<PreferencesEvent, Preferences> = .every(
        numberOfEvents: 50,
        retention: .keepLast(2)
    )

    init(actorSystem: ClusterSystem, of person: UserID) async throws {
        self.actorSystem = actorSystem
        try await actorSystem.journal.register(actor: self, with: "turgai-preferences-" + person.key)
    }

    /// What they are now.
    distributed func current() -> Preferences {
        state
    }

    /// `change` set over what they are.
    /// - Returns: Whether that changed anything.
    distributed func change(_ change: Preferences) async throws -> Bool {
        guard state.merging(change) != state else { return false }
        try await emit(event: .changed(change))
        return true
    }

    func handleEvent(_ event: PreferencesEvent) {
        switch event {
        case .changed(let change): state = state.merging(change)
        }
    }
}
