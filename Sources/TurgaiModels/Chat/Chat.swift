#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Transport-neutral values for clients of the Turgai conversation API.
///
/// The API describes bots, conversations, messages, and execution events. It
/// deliberately has no account, role, or authentication model. A deployment
/// authenticates the calling application at its transport boundary.
public struct BotID: Codable, Hashable, Sendable, RawRepresentable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        self.rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct ConversationID: Codable, Hashable, Sendable, RawRepresentable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        self.rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct MessageID: Codable, Hashable, Sendable, RawRepresentable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        guard let rawValue = UUID(uuidString: value) else {
            throw DecodingError.dataCorruptedError(
                in: try decoder.singleValueContainer(),
                debugDescription: "Expected a UUID string."
            )
        }
        self.rawValue = rawValue
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue.uuidString)
    }
}

public struct TurnID: Codable, Hashable, Sendable, RawRepresentable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        guard let rawValue = UUID(uuidString: value) else {
            throw DecodingError.dataCorruptedError(
                in: try decoder.singleValueContainer(),
                debugDescription: "Expected a UUID string."
            )
        }
        self.rawValue = rawValue
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue.uuidString)
    }
}

public struct Bot: Codable, Equatable, Sendable, Identifiable {
    public let id: BotID
    public let name: String

    public init(id: BotID, name: String) {
        self.id = id
        self.name = name
    }
}

public struct Conversation: Codable, Equatable, Sendable, Identifiable {
    public let id: ConversationID
    /// Its title, or else the first line of the first thing said in it: none until either.
    public let title: String?
    /// The space it's in.
    public let spaceID: SpaceID
    /// How many people are in it.
    public let people: Int

    public init(id: ConversationID, title: String? = nil, spaceID: SpaceID, people: Int) {
        self.id = id
        self.title = title
        self.spaceID = spaceID
        self.people = people
    }
}

/// Someone in a conversation, as the API names them: a person, by their id, an agent, by its bot
/// id, or one of the space's objects, which posts in it, by its id; with what they're called.
/// A conversation as it is when it's opened: who's in it, and what's been said in it, in order.
/// What happens in it after comes as its own events.
public struct ConversationShown: Codable, Equatable, Sendable {
    public let conversationID: ConversationID
    /// Who's in it, the people and bots, each by name.
    public let participants: [ParticipantSummary]
    /// The last of what's been said in it: what was said before is asked for, a page at a time.
    public let messages: MessagePage

    public init(conversationID: ConversationID, participants: [ParticipantSummary], messages: MessagePage) {
        self.conversationID = conversationID
        self.participants = participants
        self.messages = messages
    }
}

/// Some of what's been said in a conversation, in order: the messages one read gives, and whether
/// anything was said before them.
public struct MessagePage: Codable, Equatable, Sendable {
    public let messages: [Message]
    public let hasEarlier: Bool

    public init(messages: [Message], hasEarlier: Bool) {
        self.messages = messages
        self.hasEarlier = hasEarlier
    }
}

public struct ParticipantSummary: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable {
        case person
        case agent
        case object
    }

    public let kind: Kind
    public let id: String
    public let name: String

    public init(kind: Kind, id: String, name: String) {
        self.kind = kind
        self.id = id
        self.name = name
    }
}

/// How a message is made: written; or spoken, as what's said in a call is, whether it's sent as the
/// words heard or as the voice itself.
public enum MessageKind: String, Codable, Hashable, Sendable {
    case written
    case spoken
}

/// What a participant is doing now in a conversation, as it says while it does it.
public enum ParticipantStatus: Codable, Equatable, Sendable {
    /// Nothing, now.
    case idle
    case thinking
    case typing
    /// Something it says, such as the tool it's using.
    case working(String)
}

/// One frame of a part of a message being made, as a WebSocket's frames are, with what a WebSocket
/// leaves to whoever uses it: the part starts, saying what it is; its chunks follow; and it ends. A
/// message's text is its first part; what else it has, such as its sound, comes after.
public enum Frame: Codable, Equatable, Sendable {
    /// The part begins: what it is.
    case start(Header)
    /// More of it.
    case chunk(Data)
    /// It's all there.
    case end

    private enum CodingKeys: String, CodingKey {
        case start, chunk, end
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let header = try values.decodeIfPresent(Header.self, forKey: .start) {
            self = .start(header)
        } else if let chunk = try values.decodeIfPresent(Data.self, forKey: .chunk) {
            self = .chunk(chunk)
        } else {
            self = .end
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .start(let header): try values.encode(header, forKey: .start)
        case .chunk(let chunk): try values.encode(chunk, forKey: .chunk)
        case .end: try values.encode(true, forKey: .end)
        }
    }
}

/// What a part of a message is, said once, as it starts: how its chunks read, and, with the
/// message's first part, what the message is.
public struct Header: Codable, Equatable, Sendable {
    /// What its chunks are, as a media type says it. Of text, each chunk is all of the text so far,
    /// and takes the place of the one before; of anything else, each adds to those before.
    public let mediaType: String
    /// What the message is: said with its first part, and not again.
    public let about: About?

    public init(_ mediaType: String, about: About? = nil) {
        self.mediaType = mediaType
        self.about = about
    }

    /// Text, in UTF-8.
    public static let text = "text/plain;charset=utf-8"

    /// Whether its chunks are text: each all of it so far.
    public var isText: Bool { mediaType.lowercased().hasPrefix("text/") }
}

/// What a message being made is.
public struct About: Codable, Equatable, Sendable {
    public let kind: MessageKind
    /// Who's making it: none where whoever sends it is.
    public let author: ParticipantSummary?
    /// Whom it names: none for no one in particular.
    public let to: [ParticipantRef]
    /// What it answers: none for something new.
    public let replyingTo: [MessageID]

    public init(
        kind: MessageKind = .written, author: ParticipantSummary? = nil, to: [ParticipantRef] = [],
        replyingTo: [MessageID] = []
    ) {
        self.kind = kind
        self.author = author
        self.to = to
        self.replyingTo = replyingTo
    }
}

/// Someone in a conversation, or to be: a person, by their id, or an agent, by its bot id. What adding
/// one takes, and who a message is said to.
public struct ParticipantRef: Codable, Hashable, Sendable {
    public let kind: ParticipantSummary.Kind
    public let id: String

    public init(kind: ParticipantSummary.Kind, id: String) {
        self.kind = kind
        self.id = id
    }
}

/// What to call a conversation.
public struct TitleConversationRequest: Codable, Equatable, Sendable {
    public let title: String

    public init(title: String) {
        self.title = title
    }
}

/// A button on a message: pressing it sends its command.
public struct MessageButton: Codable, Equatable, Sendable {
    public let label: String
    public let command: String

    public init(label: String, command: String) {
        self.label = label
        self.command = command
    }
}

/// How a request a message asks was answered, and by whom.
public struct RequestAnswer: Codable, Equatable, Sendable {
    public let answer: AccessAnswer
    public let by: ParticipantRef

    public init(_ answer: AccessAnswer, by: ParticipantRef) {
        self.answer = answer
        self.by = by
    }
}

/// Something said in a conversation, by anyone in it.
public struct Message: Codable, Equatable, Sendable, Identifiable {
    public let id: MessageID
    public let text: String
    /// Who said it: a person, a bot or an object; none for the space itself, as a reminder says.
    public let author: ParticipantSummary?
    /// Whom it names: none for no one in particular.
    public let to: [ParticipantRef]
    /// What it answers: none for something new.
    public let replyingTo: [MessageID]
    /// What it asks the space's admins for, when it asks: its buttons answer it.
    public let asking: AccessRequest?
    /// Its buttons: none for most.
    public let buttons: [MessageButton]
    /// How what it asks was answered, and by whom: none while it waits, or asks nothing.
    public let answered: RequestAnswer?
    /// Why what it asks closed with no answer: none while it waits, once it's answered, or when
    /// it asks nothing.
    public let closed: RequestClosing?
    /// Who read it.
    public let seenBy: [ParticipantRef]
    /// When it was said.
    public let at: Date

    public init(
        id: MessageID, text: String, author: ParticipantSummary? = nil, to: [ParticipantRef] = [],
        replyingTo: [MessageID] = [], asking: AccessRequest? = nil, buttons: [MessageButton] = [],
        answered: RequestAnswer? = nil, closed: RequestClosing? = nil, seenBy: [ParticipantRef] = [], at: Date
    ) {
        self.answered = answered
        self.closed = closed
        self.id = id
        self.text = text
        self.author = author
        self.to = to
        self.replyingTo = replyingTo
        self.asking = asking
        self.buttons = buttons
        self.seenBy = seenBy
        self.at = at
    }
}

/// A conversation to start: in the space `spaceID`, answered by its bot `botID`, or its main one.
public struct CreateConversationRequest: Codable, Equatable, Sendable {
    public let botID: BotID?
    /// The space it starts in.
    public let spaceID: SpaceID

    public init(botID: BotID? = nil, spaceID: SpaceID) {
        self.botID = botID
        self.spaceID = spaceID
    }
}

/// What was so when a message was said, as the app it's sent from tells it: facts its bot's agent
/// reads with the message, each of a kind only whoever sends it has to know.
public struct MessageContext: Codable, Equatable, Sendable {
    /// One thing that was so.
    public struct Fact: Codable, Equatable, Sendable {
        /// What kind of fact it is.
        public struct Kind: RawRepresentable, Codable, Hashable, Sendable {
            public let rawValue: String

            public init(rawValue: String) {
                self.rawValue = rawValue
            }

            public init(from decoder: Decoder) throws {
                rawValue = try decoder.singleValueContainer().decode(String.self)
            }

            public func encode(to encoder: Encoder) throws {
                var value = encoder.singleValueContainer()
                try value.encode(rawValue)
            }

            /// It was said in a call.
            public static let call = Kind(rawValue: "call")
        }

        public let kind: Kind
        /// It, as the agent reads it.
        public let description: String
        /// The id of what it points at, as the agent's tools take it: none when it points at nothing.
        public let reference: String?

        public init(kind: Kind, description: String, reference: String? = nil) {
            self.kind = kind
            self.description = description
            self.reference = reference
        }
    }

    public var facts: [Fact]

    public init(facts: [Fact] = []) {
        self.facts = facts
    }

    /// Nothing told: as a message typed with nothing pointed at.
    public static let none = MessageContext()
}

public struct SendMessageRequest: Codable, Equatable, Sendable, Identifiable {
    public let id: MessageID
    public let text: String
    /// Who it's said to: none for no one in particular, which the conversation's agent answers. Said
    /// only to people, no agent answers it.
    public let to: [ParticipantRef]
    /// What was so when it was said.
    public let context: MessageContext
    public let kind: MessageKind

    public init(
        id: MessageID, text: String, to: [ParticipantRef] = [], context: MessageContext = .none,
        kind: MessageKind = .written
    ) {
        self.id = id
        self.text = text
        self.to = to
        self.context = context
        self.kind = kind
    }

    private enum CodingKeys: String, CodingKey { case id, text, to, context, kind }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(MessageID.self, forKey: .id)
        text = try values.decode(String.self, forKey: .text)
        // Said to no one in particular unless it says who.
        to = try values.decodeIfPresent([ParticipantRef].self, forKey: .to) ?? []
        // Nothing told unless it tells.
        context = try values.decodeIfPresent(MessageContext.self, forKey: .context) ?? .none
        // Written unless it says it's spoken.
        kind = try values.decodeIfPresent(MessageKind.self, forKey: .kind) ?? .written
    }
}

public typealias ChatMessageRequest = SendMessageRequest

/// An admin's answer to an access request.
public enum AccessAnswer: String, Codable, Sendable {
    /// It runs once, the next time it's asked for.
    case once
    /// It runs whenever whoever asked asks, from now on.
    case always
    /// It runs whenever anyone in the conversation asks, from now on.
    case everyone
    /// Not this time: asked for again, it's asked again.
    case no
    /// It never runs, for whoever asked, and isn't asked again.
    case never
}

/// Someone in the conversation asked its admins to allow exactly what they may not do yet.
public struct AccessRequest: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    /// Exactly what was asked for, as people read it, such as `GET https://example.com`.
    public let request: String
    /// What answering it for good decides from then on, as people read it: for an HTTP request,
    /// its method at its site.
    public let fromNowOn: String
    /// What the work goes through to ask for it, as the space knows it: a page's id, or a bot's.
    /// None for work that goes through neither.
    public let through: String?
    /// What that's called, as people know it: a bot's name, or a page's.
    public let throughName: String?
    /// Each thing asked for, as people read it: one, or several that one piece of work needs
    /// together.
    public let requests: [String]
    /// What answering it for good decides from then on, for each thing it's about.
    public let lasting: [String]

    public init(
        id: UUID, requests: [String], lasting: [String], through: String? = nil, throughName: String? = nil
    ) {
        self.id = id
        self.request = requests.joined(separator: "\n")
        self.fromNowOn = lasting.joined(separator: "; ")
        self.through = through
        self.throughName = throughName
        self.requests = requests
        self.lasting = lasting
    }

    /// A request for one thing.
    public init(id: UUID, request: String, fromNowOn: String, through: String? = nil, throughName: String? = nil) {
        self.init(id: id, requests: [request], lasting: [fromNowOn], through: through, throughName: throughName)
    }

    private enum CodingKeys: String, CodingKey {
        case id, request, fromNowOn, through, throughName, requests, lasting
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        request = try values.decode(String.self, forKey: .request)
        fromNowOn = try values.decode(String.self, forKey: .fromNowOn)
        through = try values.decodeIfPresent(String.self, forKey: .through)
        throughName = try values.decodeIfPresent(String.self, forKey: .throughName)
        // Said as one before a request listed what it asks for.
        requests = try values.decodeIfPresent([String].self, forKey: .requests) ?? [request]
        lasting = try values.decodeIfPresent([String].self, forKey: .lasting) ?? [fromNowOn]
    }

    /// Who asks, as people read it: what the work goes through, or the space itself.
    public var asker: String { throughName ?? through ?? "This space" }
}

/// Why a request closed with no answer.
public enum RequestClosing: String, Codable, Sendable {
    /// What it asked was allowed some other way.
    case satisfied
    /// It isn't needed any more, or what it was for is gone.
    case withdrawn

    /// As people read it.
    public var words: String {
        switch self {
        case .satisfied: "Allowed another way."
        case .withdrawn: "No longer needed."
        }
    }
}

public struct ChatError: Codable, Equatable, Sendable {
    public let code: String
    public let message: String

    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }
}
