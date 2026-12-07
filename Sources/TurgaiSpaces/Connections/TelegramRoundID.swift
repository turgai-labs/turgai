public import Foundation
public import TurgaiConversations

/// A round of a conversation, as the Telegram connection holds it: what it keeps a preview, a draft
/// and a delivery under. It names a round for each message that comes in from Telegram, and follows
/// the conversation's rounds by it; the two are converted where the connection and the conversation
/// meet.
public struct TelegramRoundID: Hashable, Codable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    /// The connection's id for the conversation's round `round`.
    public init(_ round: RoundID) {
        self.init(rawValue: round.rawValue)
    }
}

extension RoundID {
    /// The conversation's round the connection holds as `round`.
    public init(_ round: TelegramRoundID) {
        self.init(rawValue: round.rawValue)
    }
}
