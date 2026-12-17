public import Distributed
public import DistributedCluster
public import TurgaiCalls
public import VirtualActors

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// Whoever follows a conversation, as swift-chat's room tells its participants: one of its people
/// for their apps, a way in that shows it elsewhere, such as a chat on a platform. Told what happens
/// in it as it happens, while they follow it.
@Resolvable
public protocol ConversationFollower: DistributedActor, Codable where ActorSystem == ClusterSystem {
    /// `event`, in `conversation`: whether they showed it, or no longer follow it.
    distributed func told(_ event: OutboundEvent, in conversation: ConversationAddress) async throws -> Told
}

/// What a follower did with what it was told.
public enum Told: Hashable, Codable, Sendable {
    /// Shown where it shows the conversation.
    case taken
    /// Not shown now, though it still follows: what must reach it comes again.
    case missed
    /// Read, by one who shows the conversation to no one, as its bots read it: it doesn't count as
    /// taken.
    case read
    /// It no longer follows the conversation.
    case unfollowed
}

/// One of a conversation's participants, following it: who says things in it, as swift-chat's
/// participant does.
@Resolvable
public protocol ConversationParticipant: ConversationFollower {
    /// Who they are in it.
    distributed var participant: Participant { get }
}

/// What a follower sends to a conversation, as swift-chat's participant sends its room: that it
/// follows it now, or no longer does.
public enum Following: Hashable, Codable, Sendable {
    case join
    case disconnect
}

/// What a participant sends to a conversation: what a follower sends; something they say in it; a
/// frame of a message they're making, or that it won't come; or that they read one of its messages.
public enum ConversationMessage: Hashable, Codable, Sendable {
    case join
    case message(Said)
    /// A frame of the message `of` they're making, under the id it'll be said with: of its part
    /// `part`. Its text is its first part; what else it has, such as its sound, comes after.
    case frame(Frame, of: MessageID, part: Int)
    case withdrawn(MessageID)
    case seen(MessageID)
    case disconnect
}

/// How a message is made: written; or spoken, as what's said in a call is, whether it's sent as the
/// words heard or as the voice itself.
public enum MessageKind: String, Hashable, Codable, Sendable {
    case written
    case spoken
}

/// One frame of a part of a message being made, as a WebSocket's frames are, with what a WebSocket
/// leaves to whoever uses it: the part starts, saying what it is; its chunks follow; and it ends.
/// No one keeps it: whoever follows the conversation takes it as it comes.
public enum Frame: Hashable, Codable, Sendable {
    /// The part begins: what it is.
    case start(Header)
    /// More of it.
    case chunk(Data)
    /// It's all there.
    case end
}

/// What a part of a message is, said once, as it starts: how its chunks read, and, with the
/// message's first part, what the message is.
public struct Header: Hashable, Codable, Sendable {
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

/// What a message being made is: how it's made, whom it names, what it answers, and who's making
/// it, by name, as wherever it's made names them.
public struct About: Hashable, Codable, Sendable {
    public let kind: MessageKind
    /// Whom it names: none for no one in particular.
    public let to: Set<Participant>
    /// What it answers: none for something new.
    public let replyingTo: [MessageID]
    public let author: MessageAuthor?

    public init(
        kind: MessageKind = .written, to: Set<Participant> = [], replyingTo: [MessageID] = [],
        author: MessageAuthor? = nil
    ) {
        self.kind = kind
        self.to = to
        self.replyingTo = replyingTo
        self.author = author
    }
}

/// Something that was so when a message was said, as whoever sent it tells it: the conversation
/// keeps it with the message, for those the message is said to, and reads nothing into it.
public struct MessageFact: Hashable, Codable, Sendable {
    public let kind: String
    /// It, in words.
    public let description: String
    /// The id of what it points at: none when it points at nothing.
    public let reference: String?

    public init(kind: String, description: String, reference: String? = nil) {
        self.kind = kind
        self.description = description
        self.reference = reference
    }
}

/// Something a participant says in a conversation, as it was said.
public struct Said: Hashable, Codable, Sendable {
    public let id: MessageID
    /// Its id where it was said, when that gave it one.
    public let channelMessageID: ChannelMessageID?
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
    public let asking: AccessRequest?
    /// The follower it came through, which shows it already: none from a participant's own apps.
    public let through: VirtualActorID?
    /// What was so when it was said.
    public let context: [MessageFact]
    public let kind: MessageKind

    public init(
        id: MessageID = MessageID(), channelMessageID: ChannelMessageID? = nil, author: MessageAuthor? = nil,
        text: String, attachments: [Attachment] = [], at: Date = Date(), to: Set<Participant> = [],
        replyingTo: [MessageID] = [], asking: AccessRequest? = nil, through: VirtualActorID? = nil,
        context: [MessageFact] = [], kind: MessageKind = .written
    ) {
        self.kind = kind
        self.id = id
        self.channelMessageID = channelMessageID
        self.author = author
        self.text = text
        self.attachments = attachments
        self.at = at
        self.to = to
        self.replyingTo = replyingTo
        self.asking = asking
        self.through = through
        self.context = context
    }
}
