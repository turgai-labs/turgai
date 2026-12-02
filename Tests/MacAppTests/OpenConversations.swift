import Foundation
import TurgaiClient
import TurgaiDesign
import TurgaiModels

extension ChatFeature.OpenConversation {
    /// `id`, open and told what was said in it, `messages`, by `today`.
    static func told(
        _ id: ConversationID, _ messages: [Message] = [], participants: [ParticipantSummary] = [],
        you: String? = nil, pending: [SendMessageRequest] = [], turn: ChatFeature.Turn? = nil,
        today: Date = .distantPast
    ) -> Self {
        var open = Self(id: id)
        open.history = .loaded(ChatFeature.History(messages: messages, today: today))
        open.participants = participants
        open.you = you
        open.pending = pending
        open.turn = turn
        return open
    }

    /// What it was told was said, as the tests change it: the day it's said against stays.
    var told: [Message] {
        get { messages }
        set { history = .loaded(ChatFeature.History(messages: newValue, today: history.loaded?.today ?? .distantPast)) }
    }
}
