import Mosaic

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What a client sends over its live connection.
public enum LiveCommand: Codable, Equatable, Sendable {
    /// Something said in the conversation with this id, one the connection has joined.
    case message(SendMessageRequest, in: ConversationID)
    /// A message being made, as far as it's made, in the conversation with this id, one the
    /// connection has joined.
    case frame(Frame, of: MessageID, part: Int, in: ConversationID)
    /// The message with this id, which was being made in that conversation, won't come.
    case withdrawn(MessageID, in: ConversationID)
    /// What the person is doing in the conversation with this id, now: typing, or nothing.
    case status(ParticipantStatus, in: ConversationID)
    /// Something asked, answered by a reply carrying `ref`.
    case request(id: LiveRequestID, LiveRequest)

    private enum Kind: String, Codable {
        case message
        case frame
        case withdrawn
        case status
        case push
    }

    private enum CodingKeys: String, CodingKey {
        case type, id, text, to, context, kind, answer, conversationID, message, status, frame, part
        case ref, ask, topic, remembering, preferences, space, chat, name, change, path, version, event, before
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(Kind.self, forKey: .type) {
        case .message:
            self = .message(
                SendMessageRequest(
                    id: try values.decode(MessageID.self, forKey: .id),
                    text: try values.decode(String.self, forKey: .text),
                    to: try values.decodeIfPresent([ParticipantRef].self, forKey: .to) ?? [],
                    context: try values.decodeIfPresent(MessageContext.self, forKey: .context) ?? .none,
                    kind: try values.decodeIfPresent(MessageKind.self, forKey: .kind) ?? .written
                ),
                in: try values.decode(ConversationID.self, forKey: .conversationID))
        case .frame:
            self = .frame(
                try values.decode(Frame.self, forKey: .frame),
                of: try values.decode(MessageID.self, forKey: .id),
                part: try values.decodeIfPresent(Int.self, forKey: .part) ?? 0,
                in: try values.decode(ConversationID.self, forKey: .conversationID))
        case .withdrawn:
            self = .withdrawn(
                try values.decode(MessageID.self, forKey: .id),
                in: try values.decode(ConversationID.self, forKey: .conversationID))
        case .status:
            self = .status(
                try values.decode(ParticipantStatus.self, forKey: .status),
                in: try values.decode(ConversationID.self, forKey: .conversationID))
        case .push:
            self = .request(id: try values.decode(LiveRequestID.self, forKey: .ref), try Self.ask(in: values))
        }
    }

    /// What the push `values` hold asks.
    private static func ask(in values: KeyedDecodingContainer<CodingKeys>) throws -> LiveRequest {
        switch try values.decode(LiveRequest.Name.self, forKey: .ask) {
        case .join: .join(try Self.topic(in: values))
        case .leave: .leave(try Self.topic(in: values))
        case .memory: .memory
        case .forgetMemory: .forgetMemory
        case .setRemembering:
            .setRemembering(try values.decode(MemorySummary.Remembering.self, forKey: .remembering))
        case .setPreferences: .setPreferences(try values.decode(Preferences.self, forKey: .preferences))
        case .archiveSpace: .archiveSpace(try values.decode(SpaceID.self, forKey: .space))
        case .unarchiveSpace: .unarchiveSpace(try values.decode(SpaceID.self, forKey: .space))
        case .leaveConversation:
            .leaveConversation(
                try values.decode(ConversationID.self, forKey: .conversationID),
                of: try values.decode(SpaceID.self, forKey: .space))
        case .deleteConversation:
            .deleteConversation(
                try values.decode(ConversationID.self, forKey: .conversationID),
                of: try values.decode(SpaceID.self, forKey: .space))
        case .stopConversation:
            .stopConversation(
                try values.decode(ConversationID.self, forKey: .conversationID),
                of: try values.decode(SpaceID.self, forKey: .space))
        case .messages:
            .messages(
                in: try values.decode(ConversationID.self, forKey: .conversationID),
                of: try values.decode(SpaceID.self, forKey: .space),
                before: try values.decode(MessageID.self, forKey: .before))
        case .changeSchedule:
            .changeSchedule(
                in: try values.decode(TaskListing.Chat.self, forKey: .chat),
                of: try values.decode(SpaceID.self, forKey: .space),
                named: try values.decode(String.self, forKey: .name),
                try values.decode(ScheduleChange.self, forKey: .change))
        case .cancelReminder:
            .cancelReminder(
                in: try values.decode(TaskListing.Chat.self, forKey: .chat),
                of: try values.decode(SpaceID.self, forKey: .space),
                named: try values.decode(String.self, forKey: .name))
        case .answerRequest:
            .answerRequest(
                space: try values.decode(SpaceID.self, forKey: .space),
                id: try values.decode(UUID.self, forKey: .id),
                answer: try values.decode(AccessAnswer.self, forKey: .answer))
        case .actOnPage:
            .actOnPage(
                space: try values.decode(SpaceID.self, forKey: .space),
                page: MadeObjectID(rawValue: try values.decode(String.self, forKey: .name)),
                path: try values.decode(PiecePath.self, forKey: .path),
                version: try values.decode(Int.self, forKey: .version),
                event: try values.decode(PieceEvent.self, forKey: .event))
        }
    }

    /// The topic `values` name: a space's tasks with the space they name too.
    private static func topic(in values: KeyedDecodingContainer<CodingKeys>) throws -> LiveTopic {
        switch try values.decode(LiveTopic.Name.self, forKey: .topic) {
        case .spaces: .spaces
        case .conversations: .conversations
        case .memory: .memory
        case .preferences: .preferences
        case .tasks: .tasks(space: try values.decode(SpaceID.self, forKey: .space))
        case .objects: .objects(space: try values.decode(SpaceID.self, forKey: .space))
        case .pages: .pages(space: try values.decode(SpaceID.self, forKey: .space))
        case .requests: .requests(space: try values.decode(SpaceID.self, forKey: .space))
        case .people: .people(space: try values.decode(SpaceID.self, forKey: .space))
        case .bots: .bots(space: try values.decode(SpaceID.self, forKey: .space))
        case .integrations: .integrations(space: try values.decode(SpaceID.self, forKey: .space))
        case .page:
            .page(
                space: try values.decode(SpaceID.self, forKey: .space),
                page: MadeObjectID(rawValue: try values.decode(String.self, forKey: .name)))
        case .conversation:
            .conversation(
                space: try values.decode(SpaceID.self, forKey: .space),
                id: try values.decode(ConversationID.self, forKey: .conversationID))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .message(let request, let conversation):
            try values.encode(Kind.message, forKey: .type)
            try values.encode(conversation, forKey: .conversationID)
            try values.encode(request.id, forKey: .id)
            try values.encode(request.text, forKey: .text)
            try values.encode(request.to, forKey: .to)
            try values.encode(request.context, forKey: .context)
            try values.encode(request.kind, forKey: .kind)
        case .frame(let frame, let message, let part, let conversation):
            try values.encode(Kind.frame, forKey: .type)
            try values.encode(conversation, forKey: .conversationID)
            try values.encode(message, forKey: .id)
            try values.encode(part, forKey: .part)
            try values.encode(frame, forKey: .frame)
        case .withdrawn(let id, let conversation):
            try values.encode(Kind.withdrawn, forKey: .type)
            try values.encode(conversation, forKey: .conversationID)
            try values.encode(id, forKey: .id)
        case .status(let status, let conversation):
            try values.encode(Kind.status, forKey: .type)
            try values.encode(conversation, forKey: .conversationID)
            try values.encode(status, forKey: .status)
        case .request(let ref, let ask):
            try values.encode(Kind.push, forKey: .type)
            try values.encode(ref, forKey: .ref)
            try values.encode(ask.name, forKey: .ask)
            switch ask {
            case .join(let topic), .leave(let topic):
                try values.encode(topic.name, forKey: .topic)
                switch topic {
                case .tasks(let space), .objects(let space), .pages(let space), .requests(let space),
                    .people(let space), .bots(let space), .integrations(let space):
                    try values.encode(space, forKey: .space)
                case .page(let space, let page):
                    try values.encode(space, forKey: .space)
                    try values.encode(page.rawValue, forKey: .name)
                case .conversation(let space, let id):
                    try values.encode(space, forKey: .space)
                    try values.encode(id, forKey: .conversationID)
                case .spaces, .conversations, .memory, .preferences: break
                }
            case .setRemembering(let remembering): try values.encode(remembering, forKey: .remembering)
            case .setPreferences(let preferences): try values.encode(preferences, forKey: .preferences)
            case .archiveSpace(let space), .unarchiveSpace(let space):
                try values.encode(space, forKey: .space)
            case .leaveConversation(let conversation, let space), .deleteConversation(let conversation, let space),
                .stopConversation(let conversation, let space):
                try values.encode(conversation, forKey: .conversationID)
                try values.encode(space, forKey: .space)
            case .messages(let conversation, let space, let before):
                try values.encode(conversation, forKey: .conversationID)
                try values.encode(space, forKey: .space)
                try values.encode(before, forKey: .before)
            case .changeSchedule(let chat, let space, let name, let change):
                try values.encode(chat, forKey: .chat)
                try values.encode(space, forKey: .space)
                try values.encode(name, forKey: .name)
                try values.encode(change, forKey: .change)
            case .cancelReminder(let chat, let space, let name):
                try values.encode(chat, forKey: .chat)
                try values.encode(space, forKey: .space)
                try values.encode(name, forKey: .name)
            case .answerRequest(let space, let id, let answer):
                try values.encode(space, forKey: .space)
                try values.encode(id, forKey: .id)
                try values.encode(answer, forKey: .answer)
            case .actOnPage(let space, let page, let path, let version, let event):
                try values.encode(space, forKey: .space)
                try values.encode(page.rawValue, forKey: .name)
                try values.encode(path, forKey: .path)
                try values.encode(version, forKey: .version)
                try values.encode(event, forKey: .event)
            case .memory, .forgetMemory: break
            }
        }
    }
}
