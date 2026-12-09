import TurgaiCalls
import TurgaiEssentials
public import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Identity of a participant within one channel.
///
/// The channel is part of the value so Telegram user `42` cannot collide with
/// Discord user `42`. The unlabeled initializer remains a migration and test
/// convenience for values created before channel scoping was introduced.
public struct ParticipantID: RawRepresentable, Hashable, Codable, Sendable {
    public let channel: ChannelID
    public let rawValue: String

    public init(rawValue: String) {
        self.channel = ChannelID("unknown")
        self.rawValue = rawValue
    }

    public init(_ rawValue: String) {
        self.init(rawValue: rawValue)
    }

    public init(channel: ChannelID, rawValue: String) {
        self.channel = channel
        self.rawValue = rawValue
    }

    public var stableKey: String {
        "\(channel.rawValue):\(rawValue)"
    }

    public static func == (lhs: ParticipantID, rhs: ParticipantID) -> Bool {
        lhs.channel == rhs.channel && lhs.rawValue == rhs.rawValue
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(channel)
        hasher.combine(rawValue)
    }

    private enum CodingKeys: String, CodingKey {
        case channel
        case rawValue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.channel =
            try container.decodeIfPresent(ChannelID.self, forKey: .channel)
            ?? ChannelID("unknown")
        self.rawValue = try container.decode(String.self, forKey: .rawValue)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(channel, forKey: .channel)
        try container.encode(rawValue, forKey: .rawValue)
    }
}

public struct MessageID: Hashable, Codable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

public struct RoundID: Hashable, Codable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

extension RoundID {
    /// The round `message` opens: made from the message's id, so the same message always opens the
    /// same round, but not that id itself, which the message is known by. A round's own id is what
    /// its reply is known by.
    public init(openedBy message: MessageID) {
        self.init(rawValue: message.rawValue.counterpart)
    }
}

extension MessageID {
    /// The message that opens the round `round`: the other way round from ``RoundID/init(openedBy:)``.
    public init(opening round: RoundID) {
        self.init(rawValue: round.rawValue.counterpart)
    }
}

extension UUID {
    /// The id paired with this one: each is the other's, and never itself. It tells a message from
    /// the round it opens while either gives the other.
    fileprivate var counterpart: UUID {
        let mask: [UInt8] = Array("turgai-round-id!".utf8)
        var bytes = withUnsafeBytes(of: uuid) { Array($0) }
        for index in bytes.indices { bytes[index] ^= mask[index] }
        return UUID(
            uuid: (
                bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8], bytes[9],
                bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
            ))
    }
}

/// Stable event-store identity for a conversation.
///
/// The raw string is used only at the EventSourcing boundary. Keeping the
/// conversation identity alongside it prevents callers from passing an
/// arbitrary journal ID or duplicating the prefix/parsing rules.
public struct ConversationPersistenceID: RawRepresentable, Hashable, Codable, Sendable {
    public static let prefix = "turgai-conversation-"

    public let rawValue: String
    /// The space it's a conversation of: its journal is that space's.
    public let space: SpaceAddress
    public let conversationID: ConversationID

    public init(space: SpaceAddress, conversationID: ConversationID) {
        self.space = space
        self.conversationID = conversationID
        self.rawValue = "\(Self.prefix)\(space.name)/\(conversationID.stableKey)"
    }

    public init?(rawValue: String) {
        guard rawValue.hasPrefix(Self.prefix) else { return nil }
        let scoped = rawValue.dropFirst(Self.prefix.count)
        guard let slash = scoped.firstIndex(of: "/"), slash != scoped.startIndex,
            let conversationID = ConversationID(stableKey: String(scoped[scoped.index(after: slash)...]))
        else { return nil }
        self.init(space: SpaceAddress(String(scoped[..<slash])), conversationID: conversationID)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        guard let value = Self(rawValue: rawValue) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid conversation persistence ID"
            )
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum AttachmentKind: String, Codable, Sendable {
    case image
    case file
}

/// What a conversation's channel calls something attached to one of its messages: Telegram's
/// non-secret `file_id`. It names it only through the channel that conversation is in; credentials
/// and temporary download URLs never become part of it.
public struct AttachmentID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

/// A media reference attached to a conversation message.
///
/// Messages persist only its id and descriptive metadata. The conversation's
/// channel gets it when the agent asks for it; neither credentials, temporary
/// URLs, nor bytes are persisted here.
public struct Attachment: Hashable, Codable, Sendable {
    public let id: AttachmentID
    public let kind: AttachmentKind
    public let filename: String?
    public let mimeType: String?

    public init(
        id: AttachmentID,
        kind: AttachmentKind,
        filename: String? = nil,
        mimeType: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.filename = filename
        self.mimeType = mimeType
    }
}

/// Human-facing metadata attached to an inbound message.
///
/// This is deliberately separate from ``Person``: names and handles can
/// change, while the identity used for persistence and memory must remain
/// stable.
public struct MessageAuthor: Hashable, Codable, Sendable {
    public let displayName: String?
    public let handle: String?

    public init(
        displayName: String? = nil,
        handle: String? = nil
    ) {
        self.displayName = Self.normalized(displayName)
        self.handle = Self.normalized(handle)
    }

    public var isEmpty: Bool {
        displayName == nil && handle == nil
    }

    private static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmed()
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// A person's message something was noted from for their memory: by its id, and by its id in its
/// channel, when the channel gave it one.
public struct NotedMessage: Hashable, Codable, Sendable {
    public let id: MessageID
    public let channelID: ChannelMessageID?

    public init(id: MessageID, channelID: ChannelMessageID?) {
        self.id = id
        self.channelID = channelID
    }
}

public struct InboundMessage: Hashable, Codable, Sendable {
    public let id: MessageID
    /// Its id in the channel it came through, when the channel gave it one.
    public let channelMessageID: ChannelMessageID?
    public let conversationID: ConversationID
    public let participantID: ParticipantID
    public let person: Person
    public let author: MessageAuthor?
    public let text: String
    public let attachments: [Attachment]
    public let receivedAt: Date
    /// Who it's said to: none for no one in particular, which its bots answer.
    public let to: Set<Participant>
    /// The follower it came through, which shows it already: none from its writer's own apps.
    public let through: VirtualActorID?
    /// What was so when it was said.
    public let context: [MessageFact]

    public init(
        id: MessageID = MessageID(),
        channelMessageID: ChannelMessageID? = nil,
        conversationID: ConversationID,
        participantID: ParticipantID,
        person: Person,
        author: MessageAuthor? = nil,
        text: String,
        attachments: [Attachment] = [],
        receivedAt: Date,
        to: Set<Participant> = [],
        through: VirtualActorID? = nil,
        context: [MessageFact] = []
    ) {
        self.id = id
        self.channelMessageID = channelMessageID
        self.conversationID = conversationID
        self.participantID = participantID
        self.person = person
        self.author = author?.isEmpty == true ? nil : author
        self.text = text
        self.attachments = attachments
        self.receivedAt = receivedAt
        self.to = to
        self.through = through
        self.context = context
    }

    private enum CodingKeys: String, CodingKey {
        case id, channelMessageID, conversationID, participantID, person, author, text, attachments, receivedAt
        case to, through, context
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(MessageID.self, forKey: .id)
        channelMessageID = try values.decodeIfPresent(ChannelMessageID.self, forKey: .channelMessageID)
        conversationID = try values.decode(ConversationID.self, forKey: .conversationID)
        participantID = try values.decode(ParticipantID.self, forKey: .participantID)
        person = try values.decode(Person.self, forKey: .person)
        author = try values.decodeIfPresent(MessageAuthor.self, forKey: .author)
        text = try values.decode(String.self, forKey: .text)
        attachments = try values.decode([Attachment].self, forKey: .attachments)
        receivedAt = try values.decode(Date.self, forKey: .receivedAt)
        to = try values.decode(Set<Participant>.self, forKey: .to)
        through = try values.decodeIfPresent(VirtualActorID.self, forKey: .through)
        // Nothing told of one said before a message could tell.
        context = try values.decodeIfPresent([MessageFact].self, forKey: .context) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(channelMessageID, forKey: .channelMessageID)
        try container.encode(conversationID, forKey: .conversationID)
        try container.encode(participantID, forKey: .participantID)
        try container.encode(person, forKey: .person)
        try container.encodeIfPresent(author, forKey: .author)
        try container.encode(text, forKey: .text)
        try container.encode(attachments, forKey: .attachments)
        try container.encode(receivedAt, forKey: .receivedAt)
        try container.encode(to, forKey: .to)
        try container.encodeIfPresent(through, forKey: .through)
        try container.encode(context, forKey: .context)
    }
}

/// A reply that satisfies the conversational channel contract.
public struct ConversationReply: Hashable, Codable, Sendable {
    public let text: String

    public init?(_ text: String) {
        let normalized = text.trimmed()
        guard !normalized.isEmpty else {
            return nil
        }
        self.text = normalized
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let reply = Self(text) else {
            throw DecodingError.dataCorrupted(
                .init(
                    codingPath: decoder.codingPath,
                    debugDescription: "Conversation reply cannot be empty"
                )
            )
        }
        self = reply
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

/// One of a conversation's people, as it tells them apart: by who they are in Turgai, and whether
/// they're a guest, whom no one signed in as, who stays out of everyone else's conversations.
public struct Person: Hashable, Codable, Sendable, CustomStringConvertible {
    /// Who they are in Turgai.
    public let id: String
    public let isGuest: Bool

    public init(_ id: String, isGuest: Bool) {
        self.id = id
        self.isGuest = isGuest
    }

    public var description: String { id }
}

/// One of a space's bots, as the conversations it's in know it: by its name there.
public struct BotID: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue }
}

/// Someone in a conversation: a person, or a bot, either one of its space's.
public enum Participant: Hashable, Codable, Sendable {
    case person(Person)
    case bot(BotID)
}

/// A conversation as one of its people reads it: who's in it, and what it's called.
public struct ConversationOutline: Hashable, Codable, Sendable {
    public let participants: Set<Participant>
    /// Its title, or else the first line of the first thing said in it: none until either.
    public let title: String?

    public init(participants: Set<Participant>, title: String? = nil) {
        self.participants = participants
        self.title = title
    }

    /// How many people are in it.
    public var people: Int {
        participants.count { if case .person = $0 { true } else { false } }
    }

    /// The bot that answers in it, when it has one: for now, a conversation has one at most.
    public var bot: BotID? {
        participants.lazy.compactMap { if case .bot(let bot) = $0 { bot } else { nil } }.first
    }
}

/// What a conversation is called, as one of its people titles it or one of its bots names it.
public struct ConversationTitle: Hashable, Codable, Sendable, CustomStringConvertible {
    public static let maximumLength = 80

    public let rawValue: String

    /// The title `written`, without the space around it: none when there's nothing, or too much.
    public init?(_ written: String) {
        let title = written.trimmed()
        guard !title.isEmpty, title.count <= Self.maximumLength else { return nil }
        self.rawValue = title
    }

    public var description: String { rawValue }
}

/// Why a conversation didn't do what it was asked.
public enum ConversationRefusal: Error, Equatable, Codable, Sendable, CustomStringConvertible {
    /// It hasn't started: nothing's in it yet.
    case notStarted
    /// It started already, once and for all.
    case alreadyStarted
    /// They're not one of its people.
    case notInIt
    /// A guest neither adds anyone to a conversation nor is added to one.
    case guestsStayOut
    /// It has its bot: for now, a conversation has one.
    case oneBotForNow
    /// Someone a message is said to isn't in it.
    case addresseeNotInIt
    /// It was deleted: no one reads it any more.
    case deleted
    /// Others are in it: only its space's admins delete it for everyone, and anyone leaves it.
    case othersAreInIt
    /// Its space is archived: what's in it is read, and nothing new is said.
    case spaceArchived

    public var description: String {
        switch self {
        case .notStarted: "This conversation hasn't started."
        case .alreadyStarted: "This conversation has started already."
        case .notInIt: "You're not in this conversation."
        case .guestsStayOut: "A guest can't add anyone to a conversation, or be added to one."
        case .oneBotForNow: "This conversation has its bot: for now, a conversation has one."
        case .addresseeNotInIt: "Someone it's said to isn't in this conversation."
        case .deleted: "This conversation was deleted."
        case .othersAreInIt: "Others are in this conversation: only its space's admins can delete it. You can leave it."
        case .spaceArchived: "This conversation's space is archived: it can be read, and nothing new is said in it."
        }
    }
}

public enum ConversationEvent: Codable, Sendable, Equatable {
    /// It started.
    case started
    /// Someone is in it: a person, who reads it and writes in it, or an agent, who answers in it.
    case joined(Participant)
    /// Someone left it: it's off their list, and they no longer read it.
    case left(Participant)
    /// It's called that now: one of its people titled it, or one of its bots named it.
    case titled(ConversationTitle)
    /// One of its people said something in it: answered by its bots in the turn `answeredIn` when
    /// it's said to them, or to no one in particular; by no one otherwise.
    case said(InboundMessage, answeredIn: RoundID?)
    /// An admin answered what one of its bots asked its space: the bot goes on from it in a round.
    case answered(AccessRequest, AccessAnswer, by: Person, answeredIn: RoundID)
    /// One of its bots replied, in a turn of its own: kept until one of those following it takes it.
    case replied(BotReply)
    /// One of its bots' turns ended with no reply, as it says why.
    case unanswered(BotFailure)
    /// One of those following it took the reply of the turn `turnID`.
    case replyDelivered(RoundID)
    case reset
    /// One of its people deleted it: no one reads it any more.
    case deleted(by: Person)
    /// Something was noted from `message` for its author's memory: it's marked until it's unmarked.
    case noted(NotedMessage)
    /// The noted message's mark was taken off.
    case unnoted
    /// The actor `follower` follows it from now on, reached by `reference` wherever and whenever
    /// it runs: told what happens in it as it happens.
    case followed(VirtualActorID, StoredReference)
    /// The actor `follower` no longer follows it.
    case unfollowed(VirtualActorID)
    /// One of its space's objects posted in it, as its code says: kept, as what's said is.
    case posted(ObjectPost)
}

/// One of a space's objects, as what it posts in a conversation is shown: by its name there.
public struct ObjectPoster: Hashable, Codable, Sendable {
    public let object: SpaceActor
    public let name: String

    public init(_ object: SpaceActor, named name: String) {
        self.object = object
        self.name = name
    }
}

/// What one of a space's objects posted in a conversation, and when.
public struct ObjectPost: Hashable, Codable, Sendable {
    public let id: MessageID
    public let by: ObjectPoster
    public let text: String
    public let at: Date

    public init(id: MessageID = MessageID(), by poster: ObjectPoster, text: String, at: Date) {
        self.id = id
        self.by = poster
        self.text = text
        self.at = at
    }
}

public enum ConversationFailureKind: String, Codable, Sendable {
    case model
    case cancelled
    case invalidInput
    case unknown
}

public struct ConversationFailure: Error, Hashable, Codable, Sendable {
    public let kind: ConversationFailureKind
    public let message: String

    public init(kind: ConversationFailureKind, message: String) {
        self.kind = kind
        self.message = message
    }
}

public enum ConversationStatus: Hashable, Codable, Sendable {
    case idle
    case running(RoundID)
    case failed(ConversationFailure)
}

public enum ConversationHistoryRole: String, Codable, Sendable {
    case user
    case assistant
}

public struct ConversationHistoryEntry: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let role: ConversationHistoryRole
    public let text: String
    /// Who said it: the person who wrote it, or the agent that answered; none for what no one said,
    /// such as a turn that failed, or what an object posted.
    public let author: Participant?
    /// The object that posted it, when one of its space's objects did.
    public let postedBy: ObjectPoster?
    /// Who it was said to: none for no one in particular.
    public let to: Set<Participant>
    /// When it was said.
    public let at: Date

    public init(
        id: String, role: ConversationHistoryRole, text: String, author: Participant? = nil,
        postedBy: ObjectPoster? = nil, to: Set<Participant> = [], at: Date
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.author = author
        self.postedBy = postedBy
        self.to = to
        self.at = at
    }
}

/// Whether a conversation goes on, or was deleted.
public enum ConversationLife: String, Hashable, Codable, Sendable {
    case open
    case deleted
}

public struct ConversationState: Hashable, Codable, Sendable {
    public let conversationID: ConversationID
    /// Whether it has started.
    public internal(set) var isStarted = false
    /// Who's in it: its people, and its bots.
    public internal(set) var participants: Set<Participant> = []
    /// What it's called, once one of its people titled it.
    public internal(set) var title: ConversationTitle?
    /// Its bots' replies none of those following it has taken yet.
    public internal(set) var pendingReplies: [BotReply] = []
    public internal(set) var history: [ConversationHistoryEntry] = []
    /// Why its bots' last turn ended with no reply, until one replies again.
    public internal(set) var lastFailure: ConversationFailure?
    /// Whether it goes on.
    public internal(set) var life: ConversationLife = .open
    /// The message marked as noted for its author's memory, until its mark is taken off.
    public internal(set) var noted: NotedMessage?
    /// Who follows it, each with what reaches them: told what happens in it as it happens.
    public internal(set) var followers: [VirtualActorID: StoredReference] = [:]

    public init(conversationID: ConversationID) {
        self.conversationID = conversationID
    }

    public mutating func apply(_ event: ConversationEvent) {
        switch event {
        case .started:
            isStarted = true

        case .joined(let participant):
            participants.insert(participant)

        case .left(let participant):
            participants.remove(participant)

        case .titled(let title):
            self.title = title

        case .said(let message, _):
            appendUserMessage(message)

        case .answered:
            // Kept as what happened: its bot goes on from it, in the round it names.
            break

        case .replied(let reply):
            if !pendingReplies.contains(where: { $0.turnID == reply.turnID }) { pendingReplies.append(reply) }
            lastFailure = nil
            appendHistory(
                ConversationHistoryEntry(
                    id: "reply:\(reply.turnID.rawValue.uuidString)", role: .assistant, text: reply.text,
                    author: .bot(reply.bot), at: reply.at))

        case .unanswered(let failed):
            lastFailure = failed.failure
            appendHistory(
                ConversationHistoryEntry(
                    id: "failure:\(failed.turnID.rawValue.uuidString)", role: .assistant, text: failed.failure.message,
                    at: failed.at))

        case .replyDelivered(let turnID):
            pendingReplies.removeAll { $0.turnID == turnID }

        case .posted(let post):
            appendHistory(
                ConversationHistoryEntry(
                    id: "post:\(post.id.rawValue.uuidString)", role: .assistant, text: post.text, postedBy: post.by,
                    at: post.at))

        case .reset:
            pendingReplies.removeAll(keepingCapacity: true)
            history.removeAll(keepingCapacity: true)
            lastFailure = nil

        case .deleted:
            life = .deleted
            pendingReplies.removeAll(keepingCapacity: true)

        case .noted(let message):
            noted = message

        case .unnoted:
            noted = nil

        case .followed(let follower, let reference):
            followers[follower] = reference

        case .unfollowed(let follower):
            followers[follower] = nil
        }
    }

    /// The people in it: who reads it and writes in it.
    public var people: Set<Person> {
        Set(participants.compactMap { if case .person(let person) = $0 { person } else { nil } })
    }

    /// The bots in it: who answers in it. For now, one at most.
    public var bots: Set<BotID> {
        Set(participants.compactMap { if case .bot(let bot) = $0 { bot } else { nil } })
    }

    /// It started, with `bot` answering in it and `person` the first of its people: refused when it
    /// has started already.
    public func starting(with bot: BotID, by person: Person) throws(ConversationRefusal) -> [ConversationEvent] {
        guard !isStarted else { throw .alreadyStarted }
        return [.started, .joined(.bot(bot)), .joined(.person(person))]
    }

    /// `person` one of its people, as someone writing in its chat is: none for someone already in it.
    public func admitting(_ person: Person) -> ConversationEvent? {
        participants.contains(.person(person)) ? nil : .joined(.person(person))
    }

    /// `participant` in it, as `adder`, one of its people, adds them: refused for a guest either
    /// way, and for a second agent; none for someone in it already.
    public func adding(_ participant: Participant, by adder: Person) throws(ConversationRefusal) -> [ConversationEvent]
    {
        _ = try reading(by: adder)
        guard !participants.contains(participant) else { return [] }
        switch participant {
        case .person(let person):
            guard !adder.isGuest, !person.isGuest else { throw .guestsStayOut }
        case .bot:
            guard bots.isEmpty else { throw .oneBotForNow }
        }
        return [.joined(participant)]
    }

    /// Whether its bots answer `message`, said by one of its people: when it's said to no one in
    /// particular, or to one of its bots among others. Refused when it's said to someone not in it.
    public func answers(_ message: InboundMessage) throws(ConversationRefusal) -> Bool {
        _ = try reading(by: message.person)
        guard message.to.isSubset(of: participants) else { throw .addresseeNotInIt }
        return message.to.isEmpty || message.to.contains { if case .bot = $0 { true } else { false } }
    }

    /// `message` said in it, answered in the turn `answeredIn` when its bots answer it: none when
    /// it's been said already.
    public func saying(_ message: InboundMessage, answeredIn turnID: RoundID?) -> [ConversationEvent] {
        history.contains { $0.id == "message:\(message.id.rawValue.uuidString)" }
            ? [] : [.said(message, answeredIn: turnID)]
    }

    /// The round `answer`, an admin's to `request`, opens for its bots, under the request's own id:
    /// none when it has no bot to go on from it, or the round has its reply already.
    public func answering(_ request: AccessRequest, _ answer: AccessAnswer, by person: Person) -> [ConversationEvent] {
        let round = RoundID(rawValue: request.id.rawValue)
        let key = round.rawValue.uuidString
        guard !bots.isEmpty, !history.contains(where: { $0.id == "reply:\(key)" || $0.id == "failure:\(key)" })
        else { return [] }
        return [.answered(request, answer, by: person, answeredIn: round)]
    }

    /// `reply`, one of its bots' in a turn of its own: none when it's been said already, or the bot
    /// isn't in it.
    public func replying(_ reply: BotReply) -> [ConversationEvent] {
        guard bots.contains(reply.bot),
            !history.contains(where: { $0.id == "reply:\(reply.turnID.rawValue.uuidString)" })
        else { return [] }
        return [.replied(reply)]
    }

    /// `failed`, one of its bots' turns with no reply: none when it's been said already, or the bot
    /// isn't in it.
    public func failing(_ failed: BotFailure) -> [ConversationEvent] {
        guard bots.contains(failed.bot),
            !history.contains(where: { $0.id == "failure:\(failed.turnID.rawValue.uuidString)" })
        else { return [] }
        return [.unanswered(failed)]
    }

    /// It deleted by `person`, one of its people: by the only one in it, or by someone its space
    /// lets delete anyone's, as `mayDeleteAny` says. Anyone else leaves it.
    public func deleting(by person: Person, mayDeleteAny: Bool) throws(ConversationRefusal) -> [ConversationEvent] {
        _ = try reading(by: person)
        guard people == [person] || mayDeleteAny else { throw .othersAreInIt }
        return [.deleted(by: person)]
    }

    /// `person` leaving it: refused unless they're one of its people. Its agent stays.
    public func leaving(_ person: Person) throws(ConversationRefusal) -> [ConversationEvent] {
        _ = try reading(by: person)
        return [.left(.person(person))]
    }

    /// It called `title`, as `person`, one of its people, titles it: none when it's called that.
    public func titling(_ title: ConversationTitle, by person: Person) throws(ConversationRefusal)
        -> [ConversationEvent]
    {
        _ = try reading(by: person)
        return self.title == title ? [] : [.titled(title)]
    }

    /// Its agent naming it `title`: only while it has none, so a title one of its people gave it
    /// stays.
    public func naming(_ title: ConversationTitle) -> [ConversationEvent] {
        self.title == nil ? [.titled(title)] : []
    }

    /// It as `person` reads it or writes in it: refused when it hasn't started, was deleted, or
    /// they're not one of its people.
    public func reading(by person: Person) throws(ConversationRefusal) -> ConversationOutline {
        guard isStarted else { throw .notStarted }
        guard life == .open else { throw .deleted }
        guard participants.contains(.person(person)) else { throw .notInIt }
        let firstLine = history.first { $0.role == .user }.flatMap { entry in
            entry.text.split(whereSeparator: \.isNewline).lazy.map { String($0).trimmed() }.first { !$0.isEmpty }
        }
        return ConversationOutline(
            participants: participants,
            title: title?.rawValue ?? firstLine.map { String($0.prefix(ConversationTitle.maximumLength)) })
    }

    private mutating func appendUserMessage(_ message: InboundMessage) {
        appendHistory(
            ConversationHistoryEntry(
                id: "message:\(message.id.rawValue.uuidString)",
                role: .user,
                text: message.text,
                author: .person(message.person),
                to: message.to,
                at: message.receivedAt
            )
        )
    }

    private mutating func appendHistory(_ entry: ConversationHistoryEntry) {
        guard !history.contains(where: { $0.id == entry.id }) else { return }
        history.append(entry)
    }
}

public enum ReplyPhase: String, Hashable, Codable, Sendable {
    case thinking
    case typing
}

public enum ReplyEvent: Hashable, Codable, Sendable {
    case started(conversationID: ConversationID, turnID: RoundID)
    case phase(conversationID: ConversationID, turnID: RoundID, phase: ReplyPhase)
    case status(conversationID: ConversationID, turnID: RoundID, message: String)
    /// One thing the agent did, for those watching the turn step by step.
    case step(conversationID: ConversationID, turnID: RoundID, step: ReplyStep)
    case partial(conversationID: ConversationID, turnID: RoundID, text: String)
    case keepAlive(conversationID: ConversationID, turnID: RoundID, phase: ReplyPhase)
    /// The reply, said `at` then.
    case finished(conversationID: ConversationID, turnID: RoundID, text: String, at: Date)
    case completed(conversationID: ConversationID, turnID: RoundID)
    case failed(conversationID: ConversationID, turnID: RoundID?, message: String)
}

extension ReplyEvent {
    /// The conversation it happened in.
    public var conversationID: ConversationID {
        switch self {
        case .started(let conversation, _),
            .phase(let conversation, _, _), .status(let conversation, _, _), .step(let conversation, _, _),
            .partial(let conversation, _, _), .keepAlive(let conversation, _, _), .finished(let conversation, _, _, _),
            .completed(let conversation, _), .failed(let conversation, _, _):
            conversation
        }
    }
}

public struct ConversationRound: Hashable, Codable, Sendable {
    public enum Outcome: Hashable, Codable, Sendable {
        case running
        case replied(String, at: Date)
        case failed(String, at: Date)
        case cancelled(at: Date)
        /// Cut off by a restart, and closed instead of resumed.
        case interrupted(at: Date)
    }

    /// The turn's own ID, as its turn events carry it: two turns for one message are two turns.
    public let id: RoundID
    public let message: String
    public let startedAt: Date
    public var steps: [ReplyStep]
    public var outcome: Outcome

    public init(id: RoundID, message: String, startedAt: Date, steps: [ReplyStep] = [], outcome: Outcome = .running) {
        self.id = id
        self.message = message
        self.startedAt = startedAt
        self.steps = steps
        self.outcome = outcome
    }
}

/// One thing the agent did during a turn.
public enum ReplyStep: Hashable, Codable, Sendable {
    /// A tool it called, with its arguments as the model wrote them.
    case toolCalled(name: String, arguments: String, at: Date)
    /// A tool call's result; `failure` says why it failed, when it did.
    case toolFinished(name: String, output: String, failure: String?, at: Date)
    /// What the runtime told the model in the turn, in the words it was told.
    case noticed(words: String, at: Date)
}

public struct OutboundAction: Hashable, Codable, Sendable {
    public let label: String
    public let command: String

    public init(label: String, command: String) {
        self.label = label
        self.command = command
    }
}

public enum OutboundEvent: Hashable, Codable, Sendable {
    /// One of its people said `message`: answered by its bots in the turn `answeredIn` when it's
    /// said to them.
    case said(InboundMessage, answeredIn: RoundID?)
    case reply(ReplyEvent)
    /// Someone asked its space's admins for access: each link shows it to them.
    case asked(conversationID: ConversationID, AccessRequest)
    /// An admin answered it: every link hears the answer, so each stops asking.
    case answered(conversationID: ConversationID, AccessRequest, AccessAnswer, by: Person, answeredIn: RoundID?)
    case notice(conversationID: ConversationID, turnID: RoundID?, text: String)
    /// One of its space's objects posted in it.
    case posted(conversationID: ConversationID, ObjectPost)
    case noticeWithActions(
        conversationID: ConversationID,
        turnID: RoundID?,
        text: String,
        actions: [OutboundAction]
    )
    case reset(conversationID: ConversationID)
    /// Something was noted from `message` for its author's memory: it's marked so for a moment.
    case noted(conversationID: ConversationID, NotedMessage)
    /// The mark on `message` is taken off.
    case unnoted(conversationID: ConversationID, NotedMessage)
    /// One of its people stopped what its bots are doing.
    case stopped(conversationID: ConversationID, by: Person)
    /// `participant` isn't in it any more.
    case left(conversationID: ConversationID, Participant)
    /// It was deleted: no one reads it any more.
    case deleted(conversationID: ConversationID)
}

extension OutboundEvent {
    /// The conversation it's from.
    public var conversationID: ConversationID {
        switch self {
        case .said(let message, _): message.conversationID
        case .reply(let reply): reply.conversationID
        case .asked(let conversation, _), .answered(let conversation, _, _, _, _), .notice(let conversation, _, _),
            .noticeWithActions(let conversation, _, _, _), .reset(let conversation), .noted(let conversation, _),
            .unnoted(let conversation, _), .stopped(let conversation, _), .left(let conversation, _),
            .deleted(let conversation), .posted(let conversation, _):
            conversation
        }
    }
}

extension ConversationState {
    /// The conversation after `events`, in order.
    public func applying(_ events: [ConversationEvent]) -> ConversationState {
        var next = self
        for event in events { next.apply(event) }
        return next
    }
}

/// A reply one of its bots said in a conversation, in a turn of its own.
public struct BotReply: Hashable, Codable, Sendable {
    public let turnID: RoundID
    public let bot: BotID
    public let reply: ConversationReply
    /// When it was said.
    public let at: Date

    public init(turnID: RoundID, bot: BotID, reply: ConversationReply, at: Date) {
        self.turnID = turnID
        self.bot = bot
        self.reply = reply
        self.at = at
    }

    public var text: String { reply.text }
}

/// One of a conversation's bots' turns that ended with no reply, and why.
public struct BotFailure: Hashable, Codable, Sendable {
    public let turnID: RoundID
    public let bot: BotID
    public let failure: ConversationFailure
    /// When it ended.
    public let at: Date

    public init(turnID: RoundID, bot: BotID, failure: ConversationFailure, at: Date) {
        self.turnID = turnID
        self.bot = bot
        self.failure = failure
        self.at = at
    }
}

/// What one of a conversation's bots sends it: its reply, or that its turn ended with none, kept
/// in it; or what it's doing meanwhile, shown to those following it.
public enum BotMessage: Hashable, Codable, Sendable {
    case reply(BotReply)
    case failure(BotFailure)
    case show(OutboundEvent)
}
