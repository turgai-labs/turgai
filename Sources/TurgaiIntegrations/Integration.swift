public import TurgaiCalls

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

// What a chat platform and whoever it's integrated with say to each other, in words that are no
// platform's: what's heard in a chat, and what's shown in one. A platform's own module meets them
// with what it does: how its updates arrive, how a reply looks while it's written, what it limits.

/// A chat on a platform, by the platform's own id for it.
public struct ChatID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue }
}

/// A message in a chat, by the platform's own id for it.
public struct ChatMessageID: Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

/// Someone in a chat, as the platform knows them.
public struct ChatUser: Hashable, Codable, Sendable {
    public let id: String
    public let displayName: String?
    public let handle: String?

    public init(id: String, displayName: String?, handle: String?) {
        self.id = id
        self.displayName = displayName
        self.handle = handle
    }
}

/// An answer shown in a chat: everything shown of it, from its start to its end, names the same
/// one, so the platform keeps it together, as a reply to the message that asked for it.
public struct AnswerID: Hashable, Codable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

/// Something attached to a message: got from its platform by its id.
public struct ChatAttachment: Hashable, Codable, Sendable {
    public enum Kind: String, Hashable, Codable, Sendable {
        case image
        case file
    }

    public let id: String
    public let kind: Kind
    public let filename: String?
    public let mimeType: String?

    public init(id: String, kind: Kind, filename: String?, mimeType: String?) {
        self.id = id
        self.kind = kind
        self.filename = filename
        self.mimeType = mimeType
    }
}

/// Something said in a chat.
public struct ChatMessage: Hashable, Sendable {
    /// Who a message is said to, as its platform tells: no one in particular, which whoever
    /// answers in the chat takes as said to it; or the people it names.
    public enum Addressees: Hashable, Sendable {
        case anyone
        case users([ChatUser])
    }

    public let id: ChatMessageID
    public let chat: ChatID
    public let by: ChatUser
    public let text: String
    public let attachments: [ChatAttachment]
    public let at: Date
    public let to: Addressees
    /// The answer to it, as what's shown of that answer names it: the same for the same message,
    /// however often its platform gives it, so given again it's known as the same.
    public let answer: AnswerID

    public init(
        id: ChatMessageID, chat: ChatID, by: ChatUser, text: String, attachments: [ChatAttachment], at: Date,
        to: Addressees, answer: AnswerID
    ) {
        self.id = id
        self.chat = chat
        self.by = by
        self.text = text
        self.attachments = attachments
        self.at = at
        self.to = to
        self.answer = answer
    }
}

/// What happened in a chat.
public enum Heard: Hashable, Sendable {
    case message(ChatMessage)
    /// A command given in the chat, by its name and what follows it: whoever the platform is
    /// integrated with says what it means.
    case command(name: String, argument: String?, in: ChatID, by: ChatUser)
    /// Someone answered an access request, as the platform let them, such as by a button.
    case answered(Request.ID, Request.Answer, in: ChatID, by: ChatUser)
}

/// What an answer is at, while it's written.
public enum AnswerPhase: String, Hashable, Codable, Sendable {
    case thinking
    case typing
}

/// Something a chat's reader can choose, under what's shown: what choosing it says is given back
/// as a command.
public struct ChatButton: Hashable, Codable, Sendable {
    public let label: String
    public let command: String

    public init(label: String, command: String) {
        self.label = label
        self.command = command
    }
}

/// What's shown in a chat.
public enum Showing: Hashable, Sendable {
    /// An answer is under way.
    case started(AnswerID)
    case phase(AnswerID, AnswerPhase)
    /// The answer is still being worked on: said as it does something, and now and then meanwhile.
    case working(AnswerID, AnswerPhase?)
    /// The answer so far, whole: it replaces what was shown of it before.
    case preview(AnswerID, text: String)
    /// The answer, whole.
    case finished(AnswerID, text: String)
    /// The answer ended with nothing to say.
    case ended(AnswerID)
    /// Why there's no answer.
    case failed(AnswerID?, text: String)
    /// Something said in the chat by something with a name of its own.
    case posted(by: String, text: String)
    /// Something told to the chat, with what its reader can choose under it: as part of an answer,
    /// or of none.
    case notice(String, of: AnswerID?, buttons: [ChatButton])
    /// The chat is asked to answer an access request.
    case asked(Request.Asked)
    /// An access request was answered.
    case answered(Request.Asked, Request.Answer)
    /// An access request closed with no answer.
    case closed(Request.Asked, Request.Closing)
    /// What asked for the answer was read by whoever answers it.
    case seen(AnswerID)
    /// The chat's conversation was emptied: nothing of earlier answers is kept for it.
    case emptied

    /// Whether it must reach the chat, not only be shown while it's live.
    public var mustArrive: Bool {
        switch self {
        case .finished, .notice, .posted: true
        case .started, .phase, .working, .preview, .ended, .failed, .asked, .answered, .closed, .seen, .emptied:
            false
        }
    }

    /// The answer it's of, if it's of one.
    public var answer: AnswerID? {
        switch self {
        case .started(let answer), .phase(let answer, _), .working(let answer, _), .preview(let answer, _),
            .finished(let answer, _), .ended(let answer), .seen(let answer):
            answer
        case .failed(let answer, _), .notice(_, let answer, _): answer
        case .posted, .asked, .answered, .closed, .emptied: nil
        }
    }
}

/// What a platform gives for a file of one of its chats.
public struct ChatFile: Sendable {
    public let body: Data
    public let contentType: String?

    public init(body: Data, contentType: String?) {
        self.body = body
        self.contentType = contentType
    }
}

/// Whether a chat showed what it was given.
public enum Shown: Hashable, Sendable {
    /// It's in the chat, or on its way there.
    case shown
    /// It didn't get there: what must arrive is given again.
    case missed
    /// The chat isn't one the platform serves.
    case noSuchChat
}

/// A chat platform something is integrated with: Telegram, and others like it. It says what
/// happens in its chats, shows in them what it's given, and gets their files.
public protocol IntegrationProvider: Sendable {
    /// Serves its chats until it's stopped: each thing that happens in one is handed to `hear`,
    /// which it waits for before it takes the next. What `hear` throws is shown in the chat, once,
    /// and what was heard isn't handed over again.
    func run(hearing hear: @escaping @Sendable (Heard) async throws -> Void) async throws
    /// `showing`, shown in `chat`: once it's there, when it must arrive.
    func show(_ showing: Showing, in chat: ChatID) async -> Shown
    /// The file `attachment` of one of its chats.
    func fetch(_ attachment: String) async throws -> ChatFile
}
