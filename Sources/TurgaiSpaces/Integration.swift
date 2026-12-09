import TurgaiConversations
import TurgaiEssentials

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// An integration of a space: its own among the space's.
public struct IntegrationID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    /// The integration `written` names: none when it names none.
    public init?(_ written: String) {
        guard let id = UUID(uuidString: written) else { return nil }
        self.rawValue = id
    }

    public var description: String { rawValue.uuidString }
}

/// What an integration is called among its space's: some words, at most 120 letters.
public struct IntegrationLabel: Hashable, Codable, Sendable, CustomStringConvertible {
    public static let maximumLength = 120

    public let rawValue: String

    /// `written`, trimmed: none when it's empty or too long.
    public init?(_ written: String) {
        let trimmed = written.trimmed()
        guard !trimmed.isEmpty, trimmed.count <= Self.maximumLength else { return nil }
        self.rawValue = trimmed
    }

    public var description: String { rawValue }
}

/// The platform an integration is on, with what it's set up with there: its account's secret is
/// kept apart, by the integration's id.
public enum IntegrationPlatform: Hashable, Codable, Sendable {
    /// A Telegram bot, reached by its chats.
    case telegram(TelegramAccess)

    /// What the platform is called, as its chats' channels are named.
    public var name: String {
        switch self {
        case .telegram: "telegram"
        }
    }
}

/// Which Telegram chats reach an integration's bot: every chat when none are listed.
public struct TelegramAccess: Hashable, Codable, Sendable {
    public var chatIDs: [Int64]

    public init(chatIDs: [Int64] = []) {
        self.chatIDs = chatIDs
    }

    /// Whether the chat `chatID` reaches it.
    public func lets(_ chatID: Int64) -> Bool {
        chatIDs.isEmpty || chatIDs.contains(chatID)
    }
}

/// A way into a space from a platform: an account there, whose chats are conversations of the
/// space, answered by its main bot, whoever writes in them one of its members. It runs while it's
/// enabled, and only once it's added.
public struct Integration: Hashable, Codable, Sendable, Identifiable {
    public let id: IntegrationID
    public var label: IntegrationLabel
    public var enabled: Bool
    public var platform: IntegrationPlatform

    public init(id: IntegrationID = IntegrationID(), label: IntegrationLabel, enabled: Bool, platform: IntegrationPlatform)
    {
        self.id = id
        self.label = label
        self.enabled = enabled
        self.platform = platform
    }

    /// The channel its chats' conversations are on: its platform's, its own there.
    public var channel: ChannelID {
        ChannelID(provider: platform.name, instanceID: id.description)
    }
}
