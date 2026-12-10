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

extension ChatFeature.State {
    /// A conversation as the tests have it: `open`, in `space`, on a connection that stands as
    /// `connection` says.
    init(
        connection: ChatFeature.Connection = .connecting, space: SpaceSummary = .tests,
        open: ChatFeature.OpenConversation = .told(ConversationID(rawValue: "c")), draft: String = "",
        mode: ChatFeature.Mode = .reading
    ) {
        self.init(id: open.id, in: space, mode: mode)
        self.connection = connection
        self.open = open
        self.draft = draft
    }
}

extension SpaceSummary {
    /// A space for the tests that don't say which.
    static let tests = SpaceSummary(
        id: SpaceID(rawValue: "tests"), name: "Tests",
        permissions: SpacePermissions(
            people: .see, bots: .use, requests: nil, tasks: nil, integrations: false, deleteConversations: false,
            configureSpace: false),
        status: .active)
}
