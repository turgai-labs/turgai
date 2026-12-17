import Distributed
public import DistributedCluster
public import Hail
public import TurgaiAgents
public import TurgaiBots
public import TurgaiCalls
public import TurgaiConversations
import TurgaiPeople
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension TurgaiConversations.BotID {
    /// The space's bot `bot`, as its conversations know it.
    public init(_ bot: TurgaiAgents.BotID) {
        self.init(rawValue: bot.role)
    }
}

extension TurgaiAgents.BotID {
    /// The space's bot a conversation knows as `bot`: refused for one that names none.
    public init(_ bot: TurgaiConversations.BotID) throws(NotASpacesBot) {
        guard let id = Self(role: bot.rawValue) else { throw NotASpacesBot(bot: bot) }
        self = id
    }
}

/// A bot a conversation names that isn't any space's.
public struct NotASpacesBot: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    public let bot: TurgaiConversations.BotID

    public var description: String { "\(bot) is no space's bot" }
}

extension Bots {
    /// The bot its conversations know as `bot`, when it has it.
    public subscript(inConversations bot: TurgaiConversations.BotID) -> Bot? {
        all.first { TurgaiConversations.BotID($0.id) == bot }
    }
}

// MARK: Where a bot meets what's around it
//
// A bot speaks of rounds, of what it tells its room, and of what it needs: its room, who decides
// what its work may do, who keeps what it heard. Here those are a conversation and its space, and
// each side's words are turned into the other's.

// MARK: A space's bots, as it names them

extension ConversationBot {
    /// Its id: its conversation's, then its own there.
    static func actorID(of bot: Role, in conversation: ConversationID, of space: SpaceAddress) -> VirtualActorID {
        VirtualActorID("answering", bot.rawValue, in: conversation.address(in: space).id)
    }

    /// What Hail calls `bot`'s agent in the conversation `conversation` of `space`: the bot's role,
    /// with the conversation as its context.
    public static func agentID(of bot: Role, in conversation: ConversationID, of space: SpaceAddress) -> AgentID {
        AgentID(role: bot, contextID: AgentContextID(conversation.address(in: space).description))
    }

    /// The conversation `agentID` answers in, and its space: none for an agent that's no
    /// conversation's bot.
    public static func place(ofAgent agentID: AgentID) -> (space: SpaceAddress, conversation: ConversationID)? {
        let context = agentID.contextID.rawValue
        guard let slash = context.firstIndex(of: "/"), slash != context.startIndex,
            let conversation = ConversationID(stableKey: String(context[context.index(after: slash)...]))
        else { return nil }
        return (SpaceAddress(String(context[..<slash])), conversation)
    }

    /// Where `bot`'s agent in the conversation `conversation` of `space` runs.
    static func agentActor(of bot: Role, in conversation: ConversationID, of space: SpaceAddress) -> VirtualActorID {
        VirtualActorID("bot", bot.rawValue, in: conversation.address(in: space).id)
    }

    /// `bot`'s agent in the conversation `conversation` of `space`, wherever and whenever it runs.
    public static func agent(
        of bot: Role, in conversation: ConversationID, of space: SpaceAddress, on system: ClusterSystem
    ) async throws -> Agent {
        try await system.virtualActors.getActor(
            identifiedBy: agentActor(of: bot, in: conversation, of: space),
            dependency: agentID(of: bot, in: conversation, of: space))
    }

    /// `bot` in the conversation `conversation`, wherever and whenever it runs, as its space, which
    /// `spaceReference` reaches, has it: the space decides what its work may do, and keeps what it
    /// heard.
    public static func of(
        _ bot: Role, in conversation: ConversationID, reachedBy spaceReference: StoredReference,
        on system: ClusterSystem
    ) async throws -> ConversationBot {
        let space = try spaceReference.space(on: system)
        let id = actorID(of: bot, in: conversation, of: space)
        return try await system.virtualActors.getActor(
            identifiedBy: id,
            dependency: Config(
                id: id, name: bot, agent: agentID(of: bot, in: conversation, of: space),
                agentActor: agentActor(of: bot, in: conversation, of: space), access: spaceReference,
                memory: spaceReference))
    }
}

// MARK: The space, as a bot needs it

extension Space: BotAccess {}

extension Space: BotMemory {
    /// `message`, said by `party` at `place`, which its bot `bot` answered with `response`: its
    /// person's to remember. What one of its own actors asked is no one's.
    public distributed func heard(
        _ message: Round.Message, by party: Party, at place: ConversationAddress, answered response: String,
        from bot: Role
    ) async throws {
        guard let asker = party.person else { return }
        let conversation = try ConversationID(place)
        let person = Person(try TurgaiPeople.UserID(asker))
        try await heard(
            TurgaiConversations.Message(
                id: MessageID(rawValue: message.id),
                channelMessageID: message.reference.map { ChannelMessageID(rawValue: $0) },
                conversationID: conversation, by: .participant(.person(person)), text: message.text, at: message.at),
            answered: response, by: bot)
    }
}

// MARK: The conversation, as a bot's room

extension Conversation: BotRoom {
    /// `bot` follows it from now on, as the participant it is there.
    public distributed func join(_ bot: ConversationBot) async throws {
        try await receive(ConversationMessage.join, from: bot)
    }

    /// What `bot` says in it, as anyone in it says something: its answer as it's written, then
    /// whole, replying to what it answers, or withdrawn when it's stopped; that it couldn't answer;
    /// what it asks its space's admins for; or that it read a message. What it's doing meanwhile
    /// shows on it, not in the room.
    public distributed func hear(_ event: BotEvent, from bot: ConversationBot) async throws {
        let said: ConversationMessage
        switch event {
        case .progress(let round, .frame(let frame, let part)):
            // A frame of its answer, as it's made: its text says, as it starts, what the answer is.
            let passed: TurgaiConversations.Frame =
                switch frame {
                case .start(let mediaType):
                    .start(
                        TurgaiConversations.Header(
                            mediaType,
                            about: part == 0
                                ? TurgaiConversations.About(replyingTo: [MessageID(rawValue: round.rawValue)]) : nil))
                case .chunk(let data): .chunk(data)
                case .end: .end
                }
            said = .frame(passed, of: try await Self.answer(to: round, by: bot), part: part)
        case .started, .progress:
            return
        case .heard(let round):
            // What one of its people said aloud, which the bot heard: theirs, said, as if typed.
            guard case .said(let message) = round.opening, let asker = round.behalf.person else { return }
            try await say(
                MessageID(rawValue: message.id), message.text, at: message.at,
                by: Person(try TurgaiPeople.UserID(asker)), kind: message.kind == .spoken ? .spoken : .written)
            return
        case .read(let message):
            said = .seen(MessageID(rawValue: message))
        case .asked(let request):
            // Named after the request, so what it goes on from once it's answered replies to it.
            said = .message(
                Said(id: MessageID(rawValue: request.id.rawValue), text: Self.words(asking: request), asking: request))
        case .notice(let text):
            said = .message(Said(text: text))
        case .replied(let reply):
            said = .message(
                Said(
                    id: try await Self.answer(to: reply.rounds.first, by: bot), text: reply.text, at: reply.at,
                    replyingTo: reply.rounds.all.map { MessageID(rawValue: $0.rawValue) }))
        case .failed(let failed):
            let answer = try await Self.answer(to: failed.rounds.first, by: bot)
            // Stopped, it's what was asked: what it was writing is withdrawn, with nothing to say.
            guard let words = Self.words(failing: failed.reason) else {
                said = .withdrawn(answer)
                break
            }
            said = .message(
                Said(
                    id: answer, text: words, at: failed.at,
                    replyingTo: failed.rounds.all.map { MessageID(rawValue: $0.rawValue) }))
        }
        try await receive(said, from: bot)
    }

    /// The id of `bot`'s answer to what opened the round `round`: the same as it's written and as
    /// it's said, each time it gives it.
    private static func answer(to round: Round.ID, by bot: ConversationBot) async throws -> MessageID {
        MessageID(rawValue: turgaiDeterministicUUID("answer:\(try await bot.participant):\(round.rawValue)"))
    }

    /// What a bot asking for `request` says.
    private static func words(asking request: AccessRequest) -> String {
        "May I: \(request.request.description)?"
    }

    /// What a bot that couldn't answer, as `reason` says, says: nothing when it was stopped.
    private static func words(failing reason: Failure.Reason) -> String? {
        switch reason {
        case .stopped: nil
        case .model(let words), .unknown(let words): "Couldn't answer: \(words)"
        }
    }

    public distributed func needsTitle() -> Bool {
        state.title == nil
    }

    /// `title` for it, unless it has one by now: one that isn't a title is left.
    public distributed func suggest(title: String) async throws {
        guard let title = ConversationTitle(title) else { return }
        try await name(title)
    }
}

// MARK: The bot, as one of a conversation's participants

extension ConversationBot: ConversationParticipant {
    /// Who it is in its conversation.
    public distributed var participant: Participant { .bot(TurgaiConversations.BotID(rawValue: config.name.rawValue)) }

    /// `event`, in its conversation, read, as anyone in it reads it: what's said it reads, and
    /// answers when it's named, or, as its space's main bot, when no one is; it goes on once an
    /// admin answers what it asked; what's reset or stopped stops what it's doing. It shows nothing
    /// to anyone, so nothing it reads counts as taken. Once it's no longer in its conversation, or
    /// that's deleted, it stops and no longer follows it.
    public distributed func told(_ event: OutboundEvent, in conversation: ConversationAddress) async throws -> Told {
        let bot = TurgaiConversations.BotID(rawValue: config.name.rawValue)
        switch event {
        case .said(let message) where message.by != .participant(.bot(bot)):
            try await read(message.id.rawValue)
            guard let person = message.by.person, try await isItsOwn(saidTo: message.to) else { break }
            try await take(
                Round(
                    id: Round.ID(rawValue: message.id.rawValue), opening: .said(Round.Message(message)),
                    behalf: .person(UserAddress(person.id))))
        case .settled(_, let request, let answer, _):
            // Its own when it asked for it: it goes on from the answer, replying to what asked.
            guard asked(request.id) else { break }
            try await take(
                Round(
                    id: Round.ID(rawValue: request.id.rawValue), opening: .answered(request, answer),
                    behalf: request.by))
        case .reset:
            try await stop(.emptied)
        case .stopped:
            try await stop(.stopped)
        case .left(_, .bot(bot)), .deleted:
            try await stop(.left)
            return .unfollowed
        case .frame(_, let frame, let message, let part, .person(let person)):
            // What someone is making that isn't its text, such as their voice, its agent is given
            // as it comes, from the start that names it or no one; its text is read once it's said.
            let behalf = Party.person(UserAddress(person.id))
            switch frame {
            case .start(let header):
                guard !header.isText, try await isItsOwn(saidTo: header.about?.to ?? []) else { return .read }
                try await take(
                    .start(mediaType: header.mediaType), of: message.rawValue, part: part, by: behalf,
                    made: header.about?.kind == .written ? .written : .spoken, from: header.about?.author?.displayName)
            case .chunk(let data):
                try await take(.chunk(data), of: message.rawValue, part: part, by: behalf)
            case .end:
                try await take(.end, of: message.rawValue, part: part, by: behalf)
            }
        case .withdrawn(_, _, _, .person(let person)):
            try await heardAll(by: .person(UserAddress(person.id)))
        case .said, .frame, .withdrawn, .seen, .joined, .left:
            break
        }
        return .read
    }
}

extension ConversationBot {
    /// Whether what's said to `named` is its own to answer: when it's named, or, as its space's
    /// main bot, when no one is. Anything else it leaves.
    fileprivate func isItsOwn(saidTo named: Set<Participant>) async throws -> Bool {
        if named.contains(.bot(TurgaiConversations.BotID(rawValue: config.name.rawValue))) { return true }
        guard named.isEmpty else { return false }
        return try await isMain()
    }
}

// MARK: Each side's words, as the other's

extension Round.Message {
    /// What was said in a conversation, as its bot reads it.
    init(_ message: TurgaiConversations.Message) {
        self.init(
            id: message.id.rawValue, reference: message.channelMessageID?.rawValue, text: message.text,
            attachments: message.attachments.map {
                TurgaiBots.Attachment(
                    id: $0.id.rawValue, kind: $0.kind == .image ? .image : .file, filename: $0.filename,
                    mimeType: $0.mimeType)
            },
            context: message.context.map {
                Round.Fact(kind: $0.kind, description: $0.description, reference: $0.reference)
            },
            at: message.at, kind: message.kind == .spoken ? .spoken : .written, from: message.author?.displayName)
    }
}
