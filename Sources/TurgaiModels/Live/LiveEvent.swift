import Mosaic

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

public enum LiveEventKind: String, Codable, Sendable {
    case conversation
    case participantJoined = "participant.joined"
    case participantLeft = "participant.left"
    case message
    case frame
    case status
    case withdrawn
    case seen
    case settled
    case closed
    case notice
    case conversations
    case spaces
    case conversationJoined = "conversation.joined"
    case conversationSaid = "conversation.said"
    case conversationTitled = "conversation.titled"
    case conversationLeft = "conversation.left"
    case conversationDeleted = "conversation.deleted"
    case spaceJoined = "space.joined"
    case spaceListed = "space.listed"
    case spaceLeft = "space.left"
    case reply
    case memory
    case preferences
    case objects
    case pages
    case page
    case pageFailed = "page.failed"
    case pageRemoved = "page.removed"
    case tasks
    case taskKept = "task.kept"
    case taskEnded = "task.ended"
    case requests
    case people
    case bots
    case integrations
}

public struct LiveEvent: Codable, Equatable, Sendable {
    public enum Payload: Equatable, Sendable {
        /// The conversation as it is now: to a connection that joined ``LiveTopic/conversation(space:id:)``,
        /// in its join's answer. What happens in it follows as its own events.
        case conversation(ConversationShown)
        /// Someone is in it now: one more of those it shows.
        case participantJoined(conversationID: ConversationID, ParticipantSummary)
        /// Someone isn't in it any more.
        case participantLeft(conversationID: ConversationID, ParticipantRef)
        /// Something was said in it, by anyone in it.
        case message(conversationID: ConversationID, message: Message)
        /// A frame of the part `part` of the message `of`, being made in it: it comes as a message
        /// once it's said, under the same id.
        case frame(conversationID: ConversationID, Frame, of: MessageID, part: Int)
        /// `by` is doing what `status` says in it, now: never kept.
        case status(conversationID: ConversationID, by: ParticipantRef, status: ParticipantStatus)
        /// The message `messageID` that was being written won't come: its writer stopped.
        case withdrawn(conversationID: ConversationID, messageID: MessageID)
        /// `by` read the message `messageID`.
        case seen(conversationID: ConversationID, messageID: MessageID, by: ParticipantRef)
        /// An admin, `by`, answered what the request `requestID` asked: its message's buttons go, and
        /// it says how it was answered.
        case settled(conversationID: ConversationID, requestID: UUID, answer: AccessAnswer, by: ParticipantRef)
        /// What the request `requestID` asked closed with no answer, as `closing` says: its message's
        /// buttons go, and it says why.
        case closed(conversationID: ConversationID, requestID: UUID, closing: RequestClosing)
        /// Something went wrong: in a conversation, or none.
        case notice(conversationID: ConversationID?, error: ChatError)
        /// The conversations the person is in, as they're listed now, the one something was last
        /// said in first: to a connection that joined ``LiveTopic/conversations``, in its join's
        /// answer. Each change follows as its own event.
        case conversations([Conversation])
        /// The spaces the person is in, each as it lists itself for them now: to a connection that
        /// joined ``LiveTopic/spaces``, in its join's answer. Each change follows as its own event.
        case spaces([SpaceSummary])
        /// The person is in one more conversation, as it's listed now.
        case conversationJoined(Conversation)
        /// Something was said in one of the person's other conversations, as it's listed now.
        case conversationSaid(Conversation)
        /// One of the person's conversations is called something else, as it's listed now.
        case conversationTitled(Conversation)
        /// The person is no longer in one of their conversations.
        case conversationLeft(conversationID: ConversationID)
        /// It was deleted: it's gone from everyone's list, the one open too.
        case conversationDeleted(conversationID: ConversationID)
        /// The person is in one more space, as it lists itself for them now.
        case spaceJoined(SpaceSummary)
        /// One of the person's spaces lists itself differently for them now: renamed, archived, or
        /// what they may do in it.
        case spaceListed(SpaceSummary)
        /// The person is no longer in the space with this id.
        case spaceLeft(spaceID: SpaceID)
        /// The answer to the push `ref`.
        case response(to: LiveRequestID, LiveResponse)
        /// What's remembered about the person, and whether they're remembered, as it is now: to a
        /// connection that joined ``LiveTopic/memory``, in its join's answer and each time it changes.
        case memory(MemorySummary)
        /// How the person arranges what they see, as it is now: to a connection that joined
        /// ``LiveTopic/preferences``, in its join's answer and each time it changes.
        case preferences(Preferences)
        /// The objects of the space with this id the person may read, as they are now: to a
        /// connection that joined ``LiveTopic/objects(space:)``, as it joins and each time they change.
        case objects(space: SpaceID, objects: [ObjectListing])
        /// The pages of the space with this id the person may read, as they are now: to a connection
        /// that joined ``LiveTopic/pages(space:)``, as it joins and each time its objects change.
        case pages(space: SpaceID, pages: [PageListing])
        /// What one of the space's pages shows now: to a connection that joined
        /// ``LiveTopic/page(space:page:)``, as it joins and each time that changes.
        case page(space: SpaceID, page: MadeObjectID, shown: PageShown)
        /// One of the space's pages can't be shown now, and why: in place of what it shows.
        case pageFailed(space: SpaceID, page: MadeObjectID, reason: String)
        /// One of the space's pages was removed: wherever it's open, it closes.
        case pageRemoved(space: SpaceID, page: MadeObjectID)
        /// The tasks of the space with this id the person may change, as they are as a connection
        /// joins ``LiveTopic/tasks(space:)``: each change follows.
        case tasks(space: SpaceID, tasks: [TaskListing])
        /// One of them is kept due as it says now: new, or changed.
        case taskKept(space: SpaceID, task: TaskListing)
        /// The one with this id isn't due any more.
        case taskEnded(space: SpaceID, id: TaskListing.ID)
        /// What waits for an answer in the space with this id that the person may give, oldest first:
        /// to a connection that joined ``LiveTopic/requests(space:)``, as it joins and each time it
        /// changes.
        case requests(space: SpaceID, requests: [AccessRequest])
        /// The people of the space with this id, by name: to a connection that joined
        /// ``LiveTopic/people(space:)``, as it joins and each time they change.
        case people(space: SpaceID, people: [SpacePerson])
        /// The bots of the space with this id, the main first: to a connection that joined
        /// ``LiveTopic/bots(space:)``, as it joins and each time they change.
        case bots(space: SpaceID, bots: [SpaceBot])
        /// The integrations of the space with this id: to a connection that joined
        /// ``LiveTopic/integrations(space:)``, as it joins and each time they change.
        case integrations(space: SpaceID, integrations: [SpaceIntegration])

        public var type: LiveEventKind {
            switch self {
            case .conversation: .conversation
            case .participantJoined: .participantJoined
            case .participantLeft: .participantLeft
            case .message: .message
            case .frame: .frame
            case .status: .status
            case .withdrawn: .withdrawn
            case .seen: .seen
            case .settled: .settled
            case .closed: .closed
            case .notice: .notice
            case .conversations: .conversations
            case .spaces: .spaces
            case .conversationJoined: .conversationJoined
            case .conversationSaid: .conversationSaid
            case .conversationTitled: .conversationTitled
            case .conversationLeft: .conversationLeft
            case .conversationDeleted: .conversationDeleted
            case .spaceJoined: .spaceJoined
            case .spaceListed: .spaceListed
            case .spaceLeft: .spaceLeft
            case .response: .reply
            case .memory: .memory
            case .preferences: .preferences
            case .objects: .objects
            case .pages: .pages
            case .page: .page
            case .pageFailed: .pageFailed
            case .pageRemoved: .pageRemoved
            case .tasks: .tasks
            case .taskKept: .taskKept
            case .taskEnded: .taskEnded
            case .requests: .requests
            case .people: .people
            case .bots: .bots
            case .integrations: .integrations
            }
        }
    }

    public let payload: Payload

    public init(payload: Payload) {
        self.payload = payload
    }

    public var type: LiveEventKind { payload.type }

    private enum CodingKeys: String, CodingKey {
        case type, conversationID, you, messageID, by, requestID, answer, closing
        case message, messages, error, reply, status
        case conversation
        case ref, memory, preferences, tasks, task, id, space, listing
        case objects, pages, shown, reason, state, conversations, spaces, requests
        case participant, people, bots, integrations, frame, part, page
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let type = try values.decode(LiveEventKind.self, forKey: .type)

        switch type {
        case .conversation:
            payload = .conversation(try values.decode(ConversationShown.self, forKey: .conversation))
        case .participantJoined:
            payload = .participantJoined(
                conversationID: try values.decode(ConversationID.self, forKey: .conversationID),
                try values.decode(ParticipantSummary.self, forKey: .participant))
        case .participantLeft:
            payload = .participantLeft(
                conversationID: try values.decode(ConversationID.self, forKey: .conversationID),
                try values.decode(ParticipantRef.self, forKey: .participant))
        case .message:
            payload = .message(
                conversationID: try values.decode(ConversationID.self, forKey: .conversationID),
                message: try values.decode(Message.self, forKey: .message))
        case .frame:
            payload = .frame(
                conversationID: try values.decode(ConversationID.self, forKey: .conversationID),
                try values.decode(Frame.self, forKey: .frame),
                of: try values.decode(MessageID.self, forKey: .messageID),
                part: try values.decodeIfPresent(Int.self, forKey: .part) ?? 0)
        case .status:
            payload = .status(
                conversationID: try values.decode(ConversationID.self, forKey: .conversationID),
                by: try values.decode(ParticipantRef.self, forKey: .by),
                status: try values.decode(ParticipantStatus.self, forKey: .status))
        case .withdrawn:
            payload = .withdrawn(
                conversationID: try values.decode(ConversationID.self, forKey: .conversationID),
                messageID: try values.decode(MessageID.self, forKey: .messageID))
        case .seen:
            payload = .seen(
                conversationID: try values.decode(ConversationID.self, forKey: .conversationID),
                messageID: try values.decode(MessageID.self, forKey: .messageID),
                by: try values.decode(ParticipantRef.self, forKey: .by))
        case .settled:
            payload = .settled(
                conversationID: try values.decode(ConversationID.self, forKey: .conversationID),
                requestID: try values.decode(UUID.self, forKey: .requestID),
                answer: try values.decode(AccessAnswer.self, forKey: .answer),
                by: try values.decode(ParticipantRef.self, forKey: .by))
        case .closed:
            payload = .closed(
                conversationID: try values.decode(ConversationID.self, forKey: .conversationID),
                requestID: try values.decode(UUID.self, forKey: .requestID),
                closing: try values.decode(RequestClosing.self, forKey: .closing))
        case .notice:
            payload = .notice(
                conversationID: try values.decodeIfPresent(ConversationID.self, forKey: .conversationID),
                error: try values.decode(ChatError.self, forKey: .error))
        case .conversations:
            payload = .conversations(try values.decode([Conversation].self, forKey: .conversations))
        case .spaces:
            payload = .spaces(try values.decode([SpaceSummary].self, forKey: .spaces))
        case .conversationJoined:
            payload = .conversationJoined(try values.decode(Conversation.self, forKey: .conversation))
        case .conversationSaid:
            payload = .conversationSaid(try values.decode(Conversation.self, forKey: .conversation))
        case .conversationTitled:
            payload = .conversationTitled(try values.decode(Conversation.self, forKey: .conversation))
        case .conversationLeft:
            payload = .conversationLeft(conversationID: try values.decode(ConversationID.self, forKey: .conversationID))
        case .conversationDeleted:
            payload = .conversationDeleted(
                conversationID: try values.decode(ConversationID.self, forKey: .conversationID))
        case .spaceJoined:
            payload = .spaceJoined(try values.decode(SpaceSummary.self, forKey: .listing))
        case .spaceListed:
            payload = .spaceListed(try values.decode(SpaceSummary.self, forKey: .listing))
        case .spaceLeft:
            payload = .spaceLeft(spaceID: try values.decode(SpaceID.self, forKey: .space))
        case .reply:
            let reply: LiveResponse =
                switch try values.decode(LiveResponse.Status.self, forKey: .status) {
                case .ok:
                    if let state = try values.decodeIfPresent(LiveEvent.self, forKey: .state) {
                        .joined(state)
                    } else if let page = try values.decodeIfPresent(MessagePage.self, forKey: .page) {
                        .messages(page)
                    } else {
                        try values.decodeIfPresent(MemorySummary.self, forKey: .memory).map(LiveResponse.memory) ?? .ok
                    }
                case .asked: .asked(try values.decode(UUID.self, forKey: .requestID))
                case .failed: .failed(try values.decode(ChatError.self, forKey: .error))
                }
            payload = .response(to: try values.decode(LiveRequestID.self, forKey: .ref), reply)
        case .memory:
            payload = .memory(try values.decode(MemorySummary.self, forKey: .memory))
        case .preferences:
            payload = .preferences(try values.decode(Preferences.self, forKey: .preferences))
        case .requests:
            payload = .requests(
                space: try values.decode(SpaceID.self, forKey: .space),
                requests: try values.decode([AccessRequest].self, forKey: .requests))
        case .people:
            payload = .people(
                space: try values.decode(SpaceID.self, forKey: .space),
                people: try values.decode([SpacePerson].self, forKey: .people))
        case .bots:
            payload = .bots(
                space: try values.decode(SpaceID.self, forKey: .space),
                bots: try values.decode([SpaceBot].self, forKey: .bots))
        case .integrations:
            payload = .integrations(
                space: try values.decode(SpaceID.self, forKey: .space),
                integrations: try values.decode([SpaceIntegration].self, forKey: .integrations))
        case .objects:
            payload = .objects(
                space: try values.decode(SpaceID.self, forKey: .space),
                objects: try values.decode([ObjectListing].self, forKey: .objects))
        case .pages:
            payload = .pages(
                space: try values.decode(SpaceID.self, forKey: .space),
                pages: try values.decode([PageListing].self, forKey: .pages))
        case .page:
            payload = .page(
                space: try values.decode(SpaceID.self, forKey: .space),
                page: MadeObjectID(rawValue: try values.decode(String.self, forKey: .id)),
                shown: try values.decode(PageShown.self, forKey: .shown))
        case .pageFailed:
            payload = .pageFailed(
                space: try values.decode(SpaceID.self, forKey: .space),
                page: MadeObjectID(rawValue: try values.decode(String.self, forKey: .id)),
                reason: try values.decode(String.self, forKey: .reason))
        case .pageRemoved:
            payload = .pageRemoved(
                space: try values.decode(SpaceID.self, forKey: .space),
                page: MadeObjectID(rawValue: try values.decode(String.self, forKey: .id)))
        case .tasks:
            payload = .tasks(
                space: try values.decode(SpaceID.self, forKey: .space),
                tasks: try values.decode([TaskListing].self, forKey: .tasks))
        case .taskKept:
            payload = .taskKept(
                space: try values.decode(SpaceID.self, forKey: .space),
                task: try values.decode(TaskListing.self, forKey: .task))
        case .taskEnded:
            payload = .taskEnded(
                space: try values.decode(SpaceID.self, forKey: .space),
                id: try values.decode(TaskListing.ID.self, forKey: .id))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(type, forKey: .type)

        switch payload {
        case .conversation(let shown):
            try values.encode(shown, forKey: .conversation)
        case .participantJoined(let conversationID, let participant):
            try values.encode(conversationID, forKey: .conversationID)
            try values.encode(participant, forKey: .participant)
        case .participantLeft(let conversationID, let participant):
            try values.encode(conversationID, forKey: .conversationID)
            try values.encode(participant, forKey: .participant)
        case .message(let conversationID, let message):
            try values.encode(conversationID, forKey: .conversationID)
            try values.encode(message, forKey: .message)
        case .frame(let conversationID, let frame, let message, let part):
            try values.encode(conversationID, forKey: .conversationID)
            try values.encode(message, forKey: .messageID)
            try values.encode(part, forKey: .part)
            try values.encode(frame, forKey: .frame)
        case .status(let conversationID, let by, let status):
            try values.encode(conversationID, forKey: .conversationID)
            try values.encode(by, forKey: .by)
            try values.encode(status, forKey: .status)
        case .withdrawn(let conversationID, let messageID):
            try values.encode(conversationID, forKey: .conversationID)
            try values.encode(messageID, forKey: .messageID)
        case .seen(let conversationID, let messageID, let by):
            try values.encode(conversationID, forKey: .conversationID)
            try values.encode(messageID, forKey: .messageID)
            try values.encode(by, forKey: .by)
        case .settled(let conversationID, let requestID, let answer, let by):
            try values.encode(conversationID, forKey: .conversationID)
            try values.encode(requestID, forKey: .requestID)
            try values.encode(answer, forKey: .answer)
            try values.encode(by, forKey: .by)
        case .closed(let conversationID, let requestID, let closing):
            try values.encode(conversationID, forKey: .conversationID)
            try values.encode(requestID, forKey: .requestID)
            try values.encode(closing, forKey: .closing)
        case .notice(let conversationID, let error):
            try values.encodeIfPresent(conversationID, forKey: .conversationID)
            try values.encode(error, forKey: .error)
        case .conversations(let conversations):
            try values.encode(conversations, forKey: .conversations)
        case .spaces(let spaces):
            try values.encode(spaces, forKey: .spaces)
        case .conversationJoined(let conversation), .conversationSaid(let conversation),
            .conversationTitled(let conversation):
            try values.encode(conversation, forKey: .conversation)
        case .conversationLeft(let conversationID), .conversationDeleted(let conversationID):
            try values.encode(conversationID, forKey: .conversationID)
        case .spaceJoined(let space), .spaceListed(let space):
            try values.encode(space, forKey: .listing)
        case .spaceLeft(let spaceID):
            try values.encode(spaceID, forKey: .space)
        case .response(let ref, let reply):
            try values.encode(ref, forKey: .ref)
            switch reply {
            case .ok:
                try values.encode(LiveResponse.Status.ok, forKey: .status)
            case .memory(let memory):
                try values.encode(LiveResponse.Status.ok, forKey: .status)
                try values.encode(memory, forKey: .memory)
            case .joined(let state):
                try values.encode(LiveResponse.Status.ok, forKey: .status)
                try values.encode(state, forKey: .state)
            case .messages(let page):
                try values.encode(LiveResponse.Status.ok, forKey: .status)
                try values.encode(page, forKey: .page)
            case .asked(let id):
                try values.encode(LiveResponse.Status.asked, forKey: .status)
                try values.encode(id, forKey: .requestID)
            case .failed(let error):
                try values.encode(LiveResponse.Status.failed, forKey: .status)
                try values.encode(error, forKey: .error)
            }
        case .memory(let memory):
            try values.encode(memory, forKey: .memory)
        case .preferences(let preferences):
            try values.encode(preferences, forKey: .preferences)
        case .objects(let space, let objects):
            try values.encode(space, forKey: .space)
            try values.encode(objects, forKey: .objects)
        case .requests(let space, let requests):
            try values.encode(space, forKey: .space)
            try values.encode(requests, forKey: .requests)
        case .people(let space, let people):
            try values.encode(space, forKey: .space)
            try values.encode(people, forKey: .people)
        case .bots(let space, let bots):
            try values.encode(space, forKey: .space)
            try values.encode(bots, forKey: .bots)
        case .integrations(let space, let integrations):
            try values.encode(space, forKey: .space)
            try values.encode(integrations, forKey: .integrations)
        case .pages(let space, let pages):
            try values.encode(space, forKey: .space)
            try values.encode(pages, forKey: .pages)
        case .page(let space, let page, let shown):
            try values.encode(space, forKey: .space)
            try values.encode(page.rawValue, forKey: .id)
            try values.encode(shown, forKey: .shown)
        case .pageFailed(let space, let page, let reason):
            try values.encode(space, forKey: .space)
            try values.encode(page.rawValue, forKey: .id)
            try values.encode(reason, forKey: .reason)
        case .pageRemoved(let space, let page):
            try values.encode(space, forKey: .space)
            try values.encode(page.rawValue, forKey: .id)
        case .tasks(let space, let tasks):
            try values.encode(space, forKey: .space)
            try values.encode(tasks, forKey: .tasks)
        case .taskKept(let space, let task):
            try values.encode(space, forKey: .space)
            try values.encode(task, forKey: .task)
        case .taskEnded(let space, let id):
            try values.encode(space, forKey: .space)
            try values.encode(id, forKey: .id)
        }
    }
}
