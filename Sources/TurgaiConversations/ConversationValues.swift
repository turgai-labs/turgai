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

/// Who says something in a conversation: one of its participants, one of its space's objects, or
/// its space, as a reminder it runs on its people's behalf says.
public enum Speaker: Hashable, Codable, Sendable {
    case participant(Participant)
    case object(ObjectPoster)
    case space

    /// The person who said it, when a person did.
    public var person: Person? {
        if case .participant(.person(let person)) = self { person } else { nil }
    }

    /// The bot that said it, when a bot did.
    public var bot: BotID? {
        if case .participant(.bot(let bot)) = self { bot } else { nil }
    }
}

/// A button on a message: whoever presses it sends its command.
public struct MessageAction: Hashable, Codable, Sendable {
    public let label: String
    public let command: String

    public init(label: String, command: String) {
        self.label = label
        self.command = command
    }
}

/// Something said in a conversation, by anyone in it, kept and told to everyone following it.
public struct Message: Hashable, Codable, Sendable {
    public let id: MessageID
    /// Its id in the channel it came through, when the channel gave it one.
    public let channelMessageID: ChannelMessageID?
    public let conversationID: ConversationID
    public let by: Speaker
    /// Who wrote it, as where it was said names them.
    public let author: MessageAuthor?
    public let text: String
    public let attachments: [Attachment]
    public let at: Date
    /// Whom it names: none for no one in particular.
    public let to: Set<Participant>
    /// What it answers: none for something new.
    public let replyingTo: [MessageID]
    /// What it asks its space's admins for, which they answer with buttons: none for most.
    public let asking: Request.Asked?
    /// Its buttons: none for most.
    public let actions: [MessageAction]
    /// How what it asks was answered, and by whom: none while it waits, or asks nothing.
    public let answered: MessageAnswer?
    /// Why what it asks closed with no answer: none while it waits, once it's answered, or when
    /// it asks nothing.
    public let closed: Request.Closing?
    /// The follower it came through, which shows it already: none from its writer's own apps.
    public let through: VirtualActorID?
    /// What was so when it was said.
    public let context: [MessageFact]
    public let kind: MessageKind

    public init(
        id: MessageID = MessageID(), channelMessageID: ChannelMessageID? = nil, conversationID: ConversationID,
        by speaker: Speaker, author: MessageAuthor? = nil, text: String, attachments: [Attachment] = [], at: Date,
        to: Set<Participant> = [], replyingTo: [MessageID] = [], asking: Request.Asked? = nil,
        actions: [MessageAction] = [], answered: MessageAnswer? = nil, closed: Request.Closing? = nil,
        through: VirtualActorID? = nil, context: [MessageFact] = [], kind: MessageKind = .written
    ) {
        self.kind = kind
        self.answered = answered
        self.closed = closed
        self.id = id
        self.channelMessageID = channelMessageID
        self.conversationID = conversationID
        self.by = speaker
        self.author = author?.isEmpty == true ? nil : author
        self.text = text
        self.attachments = attachments
        self.at = at
        self.to = to
        self.replyingTo = replyingTo
        self.asking = asking
        self.actions = actions
        self.through = through
        self.context = context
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

    /// The bots in it.
    public var bots: Set<BotID> {
        Set(participants.compactMap { if case .bot(let bot) = $0 { bot } else { nil } })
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
    /// Someone is in it: a person or a bot, who reads it and says things in it.
    case joined(Participant)
    /// Someone left it: it's off their list, and they no longer read it.
    case left(Participant)
    /// It's called that now: one of its people titled it, or one of its bots named it.
    case titled(ConversationTitle)
    /// Something was said in it: kept until one of those following it takes it.
    case said(Message)
    /// `participant` read the message `message`.
    case seen(MessageID, by: Participant, at: Date)
    /// An admin answered what a message in it asked: its buttons go, and whoever asked goes on.
    case settled(Request.Asked, Request.Answer, by: Person)
    /// What a message in it asked closed with no answer: its buttons go.
    case closed(Request.ID, Request.Closing)
    /// One of those following it took the message `message`.
    case delivered(MessageID)
    case reset
    /// One of its people deleted it: no one reads it any more.
    case deleted(by: Person)
    /// The actor `follower` follows it from now on, reached by `reference` wherever and whenever
    /// it runs: told what happens in it as it happens.
    case followed(VirtualActorID, StoredReference)
    /// The actor `follower` no longer follows it.
    case unfollowed(VirtualActorID)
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
    /// What's been said in it, in order.
    public internal(set) var messages: [Message] = []
    /// Who read each message, and when.
    public internal(set) var seen: [MessageID: [Participant: Date]] = [:]
    /// The messages none of those following it has taken yet.
    public internal(set) var undelivered: [MessageID] = []
    /// Whether it goes on.
    public internal(set) var life: ConversationLife = .open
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

        case .said(let message):
            guard !messages.contains(where: { $0.id == message.id }) else { return }
            messages.append(message)
            undelivered.append(message.id)

        case .seen(let message, let participant, let at):
            seen[message, default: [:]][participant] = at

        case .settled(let request, let answer, let person):
            // What asked for it has no buttons any more, and says how it was answered.
            guard let index = messages.firstIndex(where: { $0.asking?.id == request.id }) else { return }
            messages[index] = messages[index].settled(MessageAnswer(answer, by: person))

        case .closed(let request, let closing):
            // What asked for it has no buttons any more, and says why.
            guard let index = messages.firstIndex(where: { $0.asking?.id == request }) else { return }
            messages[index] = messages[index].closed(closing)

        case .delivered(let message):
            undelivered.removeAll { $0 == message }

        case .reset:
            messages.removeAll(keepingCapacity: true)
            seen.removeAll(keepingCapacity: true)
            undelivered.removeAll(keepingCapacity: true)

        case .deleted:
            life = .deleted
            undelivered.removeAll(keepingCapacity: true)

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

    /// The bots in it.
    public var bots: Set<BotID> {
        Set(participants.compactMap { if case .bot(let bot) = $0 { bot } else { nil } })
    }

    /// It started, with `bot` and `person` its first participants: refused when it has started
    /// already.
    public func starting(with bot: BotID, by person: Person) throws(ConversationRefusal) -> [ConversationEvent] {
        guard !isStarted else { throw .alreadyStarted }
        return [.started, .joined(.bot(bot)), .joined(.person(person))]
    }

    /// `person` one of its people, as someone writing in its chat is: none for someone already in it.
    public func admitting(_ person: Person) -> ConversationEvent? {
        participants.contains(.person(person)) ? nil : .joined(.person(person))
    }

    /// `participant` in it, as `adder`, one of its people, adds them: refused for a guest either
    /// way; none for someone in it already.
    public func adding(_ participant: Participant, by adder: Person) throws(ConversationRefusal) -> [ConversationEvent]
    {
        _ = try reading(by: adder)
        guard !participants.contains(participant) else { return [] }
        if case .person(let person) = participant, adder.isGuest || person.isGuest { throw .guestsStayOut }
        return [.joined(participant)]
    }

    /// `message` said in it: none when it's been said already. Refused when it's said by a
    /// participant who isn't in it, or names someone who isn't.
    public func saying(_ message: Message) throws(ConversationRefusal) -> [ConversationEvent] {
        guard isStarted else { throw .notStarted }
        guard life == .open else { throw .deleted }
        if case .participant(let participant) = message.by, !participants.contains(participant) {
            throw .notInIt
        }
        guard message.to.isSubset(of: participants) else { throw .addresseeNotInIt }
        return messages.contains { $0.id == message.id } ? [] : [.said(message)]
    }

    /// `message` read by `participant`, one of its participants: none when they read it already,
    /// or it isn't one of its messages.
    public func seeing(_ message: MessageID, by participant: Participant, at: Date) throws(ConversationRefusal)
        -> [ConversationEvent]
    {
        guard participants.contains(participant) else { throw .notInIt }
        guard messages.contains(where: { $0.id == message }), seen[message]?[participant] == nil else { return [] }
        return [.seen(message, by: participant, at: at)]
    }

    /// `answer`, an admin's to `request`, which a message in it asked: none when it's not one of
    /// its messages' asks, or was answered already.
    public func settling(_ request: Request.Asked, _ answer: Request.Answer, by person: Person) -> [ConversationEvent] {
        messages.contains { $0.asking?.id == request.id && !$0.actions.isEmpty }
            ? [.settled(request, answer, by: person)] : []
    }

    /// `request`, which a message in it asked, closed with no answer, as `closing` says: none when
    /// it's not one of its messages' asks, or has no buttons any more.
    public func closing(_ request: Request.ID, as closing: Request.Closing) -> [ConversationEvent] {
        messages.contains { $0.asking?.id == request && !$0.actions.isEmpty } ? [.closed(request, closing)] : []
    }

    /// It deleted by `person`, one of its people: by the only one in it, or by someone its space
    /// lets delete anyone's, as `mayDeleteAny` says. Anyone else leaves it.
    public func deleting(by person: Person, mayDeleteAny: Bool) throws(ConversationRefusal) -> [ConversationEvent] {
        _ = try reading(by: person)
        guard people == [person] || mayDeleteAny else { throw .othersAreInIt }
        return [.deleted(by: person)]
    }

    /// `person` leaving it: refused unless they're one of its people.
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

    /// One of its bots naming it `title`: only while it has none, so a title one of its people gave
    /// it stays.
    public func naming(_ title: ConversationTitle) -> [ConversationEvent] {
        self.title == nil ? [.titled(title)] : []
    }

    /// It as `person` reads it or writes in it: refused when it hasn't started, was deleted, or
    /// they're not one of its people.
    public func reading(by person: Person) throws(ConversationRefusal) -> ConversationOutline {
        guard isStarted else { throw .notStarted }
        guard life == .open else { throw .deleted }
        guard participants.contains(.person(person)) else { throw .notInIt }
        let firstLine = messages.first { $0.by.person != nil }.flatMap { message in
            message.text.split(whereSeparator: \.isNewline).lazy.map { String($0).trimmed() }.first { !$0.isEmpty }
        }
        return ConversationOutline(
            participants: participants,
            title: title?.rawValue ?? firstLine.map { String($0.prefix(ConversationTitle.maximumLength)) })
    }
}

/// Some of what's been said in a conversation, in order: the messages one read gives, and whether
/// anything was said before them.
public struct MessagePage: Hashable, Codable, Sendable {
    public let messages: [Message]
    public let hasEarlier: Bool

    public init(messages: [Message], hasEarlier: Bool) {
        self.messages = messages
        self.hasEarlier = hasEarlier
    }
}

extension ConversationState {
    /// The last `limit` messages said in it before the message `before`, or the last `limit` said
    /// when it names none. Nothing before a message that wasn't said in it.
    public func page(before: MessageID? = nil, limit: Int) -> MessagePage {
        var earlier = messages[...]
        if let before {
            guard let index = messages.firstIndex(where: { $0.id == before }) else {
                return MessagePage(messages: [], hasEarlier: false)
            }
            earlier = messages[..<index]
        }
        let page = earlier.suffix(limit)
        return MessagePage(messages: Array(page), hasEarlier: page.startIndex > messages.startIndex)
    }
}

extension Message {
    /// It, its ask answered as `answered` says: no buttons any more.
    func settled(_ answered: MessageAnswer) -> Message {
        Message(
            id: id, channelMessageID: channelMessageID, conversationID: conversationID, by: by, author: author,
            text: text, attachments: attachments, at: at, to: to, replyingTo: replyingTo, asking: asking,
            actions: [], answered: answered, through: through, context: context, kind: kind)
    }

    /// It, its ask closed with no answer, as `closing` says: no buttons any more.
    func closed(_ closing: Request.Closing) -> Message {
        Message(
            id: id, channelMessageID: channelMessageID, conversationID: conversationID, by: by, author: author,
            text: text, attachments: attachments, at: at, to: to, replyingTo: replyingTo, asking: asking,
            actions: [], closed: closing, through: through, context: context, kind: kind)
    }
}

/// How what a message asks was answered, and by whom.
public struct MessageAnswer: Hashable, Codable, Sendable {
    public let answer: Request.Answer
    public let by: Person

    public init(_ answer: Request.Answer, by person: Person) {
        self.answer = answer
        self.by = person
    }
}

public enum OutboundEvent: Hashable, Codable, Sendable {
    /// Something was said in it.
    case said(Message)
    /// A frame of a message `by` is making in it: it's said once it's made.
    case frame(conversationID: ConversationID, Frame, of: MessageID, part: Int, by: Participant)
    /// `by` stopped making a message, which answered `replyingTo`, without saying it.
    case withdrawn(conversationID: ConversationID, MessageID, replyingTo: [MessageID], by: Participant)
    /// `participant` read the message `message`.
    case seen(conversationID: ConversationID, MessageID, by: Participant)
    /// An admin answered what a message in it asked: its buttons go, and whoever asked goes on.
    case settled(conversationID: ConversationID, Request.Asked, Request.Answer, by: Person)
    /// What a message in it asked closed with no answer: its buttons go.
    case closed(conversationID: ConversationID, Request.Asked, Request.Closing)
    /// One of its people asked everyone in it to stop what they're doing.
    case stopped(conversationID: ConversationID, by: Person)
    /// Someone is in it now.
    case joined(conversationID: ConversationID, Participant)
    /// `participant` isn't in it any more.
    case left(conversationID: ConversationID, Participant)
    /// It was emptied: everything said in it is gone.
    case reset(conversationID: ConversationID)
    /// It was deleted: no one reads it any more.
    case deleted(conversationID: ConversationID)
}

extension OutboundEvent {
    /// The conversation it's from.
    public var conversationID: ConversationID {
        switch self {
        case .said(let message): message.conversationID
        case .frame(let conversation, _, _, _, _), .withdrawn(let conversation, _, _, _), .seen(let conversation, _, _),
            .settled(let conversation, _, _, _), .closed(let conversation, _, _), .stopped(let conversation, _),
            .joined(let conversation, _), .left(let conversation, _), .reset(let conversation),
            .deleted(let conversation):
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
