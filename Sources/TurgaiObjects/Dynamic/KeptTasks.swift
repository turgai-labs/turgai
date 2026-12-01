import DistributedCluster
import DurableWorkflows
import TurgaiCalls
import TurgaiTimers
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Something kept due in a space, as its tasks show it: a chat's reminder, or an object's field,
/// with when it's due.
public struct KeptTask: Codable, Sendable, Equatable, Identifiable {
    /// The durable schedule or timer that keeps it.
    public typealias ID = TimerID

    /// What it's for: a chat's reminder, by its name there, doing what `does` says; or an
    /// object's field.
    public enum Of: Codable, Sendable, Equatable {
        case chat(ConversationAddress, name: String, does: String)
        case object(ObjectIdentity, field: String)
    }

    public let id: ID
    public let of: Of
    public let due: When
    public let paused: Bool

    public init(id: ID, of: Of, due: When, paused: Bool) {
        self.id = id
        self.of = of
        self.due = due
        self.paused = paused
    }
}
