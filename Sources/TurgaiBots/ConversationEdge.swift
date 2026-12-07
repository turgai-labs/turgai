import TurgaiConversations

// Where a bot and its conversation meet: the bot's answer and the conversation's round are the same
// thing seen from each side, under the same id.

extension AnswerID {
    /// The bot's answer for the conversation's round `round`.
    public init(_ round: RoundID) {
        self.init(rawValue: round.rawValue)
    }
}

extension RoundID {
    /// The conversation's round the bot's answer `answer` is for.
    public init(_ answer: AnswerID) {
        self.init(rawValue: answer.rawValue)
    }
}
