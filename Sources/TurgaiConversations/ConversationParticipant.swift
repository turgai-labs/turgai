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

/// What a participant sends to a conversation: what a follower sends; something they say in it, or
/// are writing, or stopped writing; or that they read one of its messages.
public enum ConversationMessage: Hashable, Codable, Sendable {
    case join
    case message(Said)
    case writing(Writing)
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

/// A message a participant is making, as far as it's made: under the id it'll be said with. No
/// one keeps it: whoever follows the conversation takes it as it comes.
public struct Writing: Hashable, Codable, Sendable {
    /// What a message being made has so far, or has more of.
    public enum Content: Hashable, Codable, Sendable {
        /// Its text so far, whole: it takes the place of what came before.
        case text(String)
        /// The first bytes of what it has that isn't text, such as what's said aloud, what they
        /// are, as a media type says it, and whether they're all of it: as a WebSocket's first
        /// frame of a message.
        case bytes(Data, of: String, final: Bool)
        /// More bytes of what its first bytes began, and whether they're the last.
        case continuation(Data, final: Bool)
    }

    public let id: MessageID
    public let kind: MessageKind
    public let content: Content
    /// Whom it names: none for no one in particular.
    public let to: Set<Participant>
    /// What it answers: none for something new.
    public let replyingTo: [MessageID]

    public init(
        id: MessageID, kind: MessageKind = .written, content: Content, to: Set<Participant> = [],
        replyingTo: [MessageID] = []
    ) {
        self.id = id
        self.kind = kind
        self.content = content
        self.to = to
        self.replyingTo = replyingTo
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
