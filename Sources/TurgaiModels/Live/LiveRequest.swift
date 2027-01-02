import Mosaic

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A push's id, which its reply carries back.
public struct LiveRequestID: Codable, Hashable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

/// What a connection can hear about besides the conversation it shows: once it joins one, it's
/// told what it is now, then as it changes, until it leaves.
public enum LiveTopic: Hashable, Sendable {
    /// The spaces the person is in, each as it lists itself for them.
    case spaces
    /// The conversations the person is in, in Turgai's apps.
    case conversations
    /// What's remembered about the person, and whether they're remembered.
    case memory
    /// How the person arranges what they see.
    case preferences
    /// The tasks of the space with this id that the person may change: what they are as it's
    /// joined, then each change.
    case tasks(space: SpaceID)
    /// The objects of the space with this id that the person may read: what they are as it's
    /// joined, then again each time one is made, removed, shared or installed.
    case objects(space: SpaceID)
    /// The pages of the space with this id that the person may read: what they are as it's joined,
    /// then again each time its objects change.
    case pages(space: SpaceID)
    /// One of the space's pages: what it shows as it's joined, then again each time that changes.
    case page(space: SpaceID, page: MadeObjectID)
    /// What waits for an answer in the space with this id that the person may give: what it is as
    /// it's joined, then again each time something is asked or answered.
    case requests(space: SpaceID)
    /// The people of the space with this id, with their groups: who they are as it's joined, then
    /// again each time someone joins, leaves or is placed in other groups.
    case people(space: SpaceID)
    /// The bots of the space with this id, the main first, as the person may use them: what they are
    /// as it's joined, then again each time one is added, changed, removed or made the main.
    case bots(space: SpaceID)
    /// The integrations of the space with this id, as the person may configure them: what they are
    /// as it's joined, then again each time one is added, changed or removed, or runs differently.
    case integrations(space: SpaceID)
    /// One of the space's conversations: what it is as it's joined, then what happens in it.
    /// Several can be followed at once.
    case conversation(space: SpaceID, id: ConversationID)

    /// What it is, as the socket names it.
    enum Name: String, Codable {
        case spaces
        case conversations
        case memory
        case preferences
        case tasks
        case objects
        case pages
        case page
        case requests
        case people
        case bots
        case integrations
        case conversation
    }

    var name: Name {
        switch self {
        case .spaces: .spaces
        case .conversations: .conversations
        case .memory: .memory
        case .preferences: .preferences
        case .tasks: .tasks
        case .objects: .objects
        case .pages: .pages
        case .page: .page
        case .requests: .requests
        case .people: .people
        case .bots: .bots
        case .integrations: .integrations
        case .conversation: .conversation
        }
    }
}

/// What a connection asks, each answered by a reply.
public enum LiveRequest: Equatable, Sendable {
    /// Told about `topic` from now on.
    case join(LiveTopic)
    /// No longer told about `topic`.
    case leave(LiveTopic)
    /// What's remembered about the person, and whether they're remembered.
    case memory
    /// Everything remembered about them, forgotten; their conversations stay.
    case forgetMemory
    /// What they say remembered from now on, or not.
    case setRemembering(MemorySummary.Remembering)
    /// What's set in these over how they arrange what they see; what's left unset stays.
    case setPreferences(Preferences)
    /// The space with this id archived, by one of its admins.
    case archiveSpace(SpaceID)
    /// The space with this id in use again, by one of its admins.
    case unarchiveSpace(SpaceID)
    /// The conversation of the space off the asker's list: they no longer read it, and the rest
    /// stay in it.
    case leaveConversation(ConversationID, of: SpaceID)
    /// The conversation of the space deleted for everyone: by the only person in it, or someone
    /// the space lets delete anyone's.
    case deleteConversation(ConversationID, of: SpaceID)
    /// The reply the conversation of the space is working on stopped; everything said in it stays.
    case stopConversation(ConversationID, of: SpaceID)
    /// What was said in the conversation of the space before the message `before`: a page of it.
    case messages(in: ConversationID, of: SpaceID, before: MessageID)
    /// The schedule with this name in the space's chat changed, by whoever made it or someone who
    /// manages the space's tasks.
    case changeSchedule(in: TaskListing.Chat, of: SpaceID, named: String, ScheduleChange)
    /// The reminder with this name in the space's chat cancelled, by whoever made it or someone
    /// who manages the space's tasks.
    case cancelReminder(in: TaskListing.Chat, of: SpaceID, named: String)
    /// `event` done to the piece at `path` of the page, on the layout it showed as `version`: a
    /// button pressed, a field typed in, a toggle switched, an option or a date chosen. Not taken
    /// once that layout is replaced.
    case actOnPage(space: SpaceID, page: MadeObjectID, path: PiecePath, version: Int, event: PieceEvent)
    /// The request with this id, waiting in the space, answered by one of those who may answer it.
    case answerRequest(space: SpaceID, id: UUID, answer: AccessAnswer)
}

/// The answer to a push.
public enum LiveResponse: Equatable, Sendable {
    /// Done.
    case ok
    /// A topic joined, with what it is now: the event that tells it, as the topic's later events
    /// tell each change.
    indirect case joined(LiveEvent)
    /// What's remembered about the person.
    case memory(MemorySummary)
    /// A page of what's been said in a conversation.
    case messages(MessagePage)
    /// Neither done nor refused: whoever decides was asked whether it may be, as the request
    /// `id` on ``LiveTopic/requests`` says. Done again once they allow it, it's done.
    case asked(UUID)
    /// It couldn't be done, and why.
    case failed(ChatError)
}

extension LiveResponse: CustomStringConvertible {
    /// What it is, in short: what a join answers named by its kind, not written out.
    public var description: String {
        switch self {
        case .ok: "ok"
        case .joined(let now): "joined \(now.type.rawValue)"
        case .memory: "memory"
        case .messages(let page): "messages \(page.messages.count)"
        case .asked(let id): "asked \(id)"
        case .failed(let error): "failed \(error.code)"
        }
    }
}

extension LiveRequest {
    /// What it asks, as the socket names it.
    enum Name: String, Codable {
        case join
        case leave
        case memory
        case forgetMemory = "memory.forget"
        case setRemembering = "memory.remembering"
        case setPreferences = "preferences.set"
        case archiveSpace = "space.archive"
        case unarchiveSpace = "space.unarchive"
        case leaveConversation = "conversation.leave"
        case deleteConversation = "conversation.delete"
        case stopConversation = "conversation.stop"
        case messages = "conversation.messages"
        case changeSchedule = "schedule.change"
        case cancelReminder = "reminder.cancel"
        case actOnPage = "page.act"
        case answerRequest = "request.answer"
    }

    var name: Name {
        switch self {
        case .join: .join
        case .leave: .leave
        case .memory: .memory
        case .forgetMemory: .forgetMemory
        case .setRemembering: .setRemembering
        case .setPreferences: .setPreferences
        case .archiveSpace: .archiveSpace
        case .unarchiveSpace: .unarchiveSpace
        case .leaveConversation: .leaveConversation
        case .deleteConversation: .deleteConversation
        case .stopConversation: .stopConversation
        case .messages: .messages
        case .changeSchedule: .changeSchedule
        case .cancelReminder: .cancelReminder
        case .actOnPage: .actOnPage
        case .answerRequest: .answerRequest
        }
    }
}

extension LiveResponse {
    /// How it went, as the socket says it.
    enum Status: String, Codable {
        case ok
        case asked
        case failed
    }
}
