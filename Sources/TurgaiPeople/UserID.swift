public import TurgaiCalls

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Who a person is: the way they came into Turgai, each a person of their own. Two ways in that
/// are the same human are linked, never merged.
public enum UserID: Hashable, Codable, Sendable {
    /// Whoever signs in with the Turgai account `id`, wherever they use it.
    case account(UUID)
    /// The Telegram user `id`, whichever bot they write to.
    case telegram(Int64)
    /// A guest: someone no one signed in as, given an id of their own when they came, who's
    /// remembered by nothing.
    case guest(UUID)

    /// Its name for the actor and journal that keep what's theirs.
    public var key: String {
        switch self {
        case .account(let id): "account-\(id.uuidString)"
        case .telegram(let id): "telegram-\(id)"
        case .guest(let id): "guest-\(id.uuidString)"
        }
    }

    /// Whether it's a guest's.
    public var isGuest: Bool {
        if case .guest = self { true } else { false }
    }

    /// The person `key` names, as ``key`` writes them: refused when it names none.
    public init(key: String) throws(UserIDError) {
        let parts = key.split(separator: "-", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { throw .notAPerson(key) }
        switch parts[0] {
        case "account":
            guard let id = UUID(uuidString: parts[1]) else { throw .notAPerson(key) }
            self = .account(id)
        case "telegram":
            guard let id = Int64(parts[1]) else { throw .notAPerson(key) }
            self = .telegram(id)
        case "guest":
            guard let id = UUID(uuidString: parts[1]) else { throw .notAPerson(key) }
            self = .guest(id)
        default:
            throw .notAPerson(key)
        }
    }
}

public enum UserIDError: Error, Equatable, Sendable {
    /// The text names no person.
    case notAPerson(String)
}

extension UserID {
    /// Their own actor, as calls know them: what everything they ask comes from.
    public var actor: UserAddress { UserAddress(key) }

    /// The person whose own actor `actor` is: refused when it names none.
    public init(_ actor: UserAddress) throws(UserIDError) {
        try self.init(key: actor.name)
    }
}
