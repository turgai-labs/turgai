#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A bot, by the id it's given as it's added: it stays the same whatever it's called.
public struct BotID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    /// The bot written as its id is: none for anything else.
    public init?(_ written: String) {
        guard let id = UUID(uuidString: written) else { return nil }
        self.init(rawValue: id)
    }

    public var description: String { rawValue.uuidString }
}

extension BotID {
    /// What Hail calls the bot's agents: one in each conversation it answers in. Its id's digits
    /// only, since Hail reads an agent's role up to its id's first hyphen.
    public var role: String { rawValue.uuidString.filter { $0 != "-" } }

    /// The bot whose agents Hail calls `role`: none for an agent that isn't a bot's.
    public init?(role: String) {
        guard role.count == 32, role.allSatisfy(\.isHexDigit) else { return nil }
        let digits = Array(role)
        let written = [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { String(digits[$0]) }.joined(separator: "-")
        guard let id = UUID(uuidString: written) else { return nil }
        self.init(rawValue: id)
    }
}
