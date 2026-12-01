public import TurgaiAgents
public import TurgaiBots
public import TurgaiConversations

extension TurgaiConversations.BotID {
    /// The space's bot `bot`, as its conversations know it.
    public init(_ bot: TurgaiAgents.BotID) {
        self.init(rawValue: bot.role)
    }
}

extension TurgaiAgents.BotID {
    /// The space's bot a conversation knows as `bot`: refused for one that names none.
    public init(_ bot: TurgaiConversations.BotID) throws(NotASpacesBot) {
        guard let id = Self(role: bot.rawValue) else { throw NotASpacesBot(bot: bot) }
        self = id
    }
}

/// A bot a conversation names that isn't any space's.
public struct NotASpacesBot: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    public let bot: TurgaiConversations.BotID

    public var description: String { "\(bot) is no space's bot" }
}

extension Bots {
    /// The bot its conversations know as `bot`, when it has it.
    public subscript(inConversations bot: TurgaiConversations.BotID) -> Bot? {
        all.first { TurgaiConversations.BotID($0.id) == bot }
    }
}

extension Space: BotSpace {}
