public import Distributed
public import DistributedCluster
public import Hail
public import TurgaiAgents
public import TurgaiBots
public import TurgaiCalls
public import TurgaiConversations
import TurgaiPeople
public import VirtualActors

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
            InboundMessage(
                id: MessageID(rawValue: message.id),
                channelMessageID: message.reference.map { ChannelMessageID(rawValue: $0) },
                conversationID: conversation,
                participantID: ParticipantID(channel: conversation.channel, rawValue: person.id), person: person,
                text: message.text, receivedAt: message.at),
            answered: response, by: bot)
    }
}

// MARK: The conversation, as a bot's room

extension Conversation: BotRoom {
    /// `bot` follows it from now on, as the participant it is there.
    public distributed func join(_ bot: ConversationBot) async throws {
        try await receive(ConversationMessage.join, from: bot)
    }

    /// What `bot` says or shows in it, in the conversation's own words.
    public distributed func hear(_ event: BotEvent, from bot: ConversationBot) async throws {
        let conversationID = state.conversationID
        let message: BotMessage
        switch event {
        case .started(let round):
            message = .show(.reply(.started(conversationID: conversationID, turnID: RoundID(round))))
        case .progress(let round, let progress):
            message = .show(.reply(ReplyEvent(progress, of: RoundID(round), in: conversationID)))
        case .asked(let request):
            message = .show(.asked(conversationID: conversationID, request))
        case .notice(let text):
            message = .show(.notice(conversationID: conversationID, turnID: nil, text: text))
        case .replied(let reply):
            guard case .bot(let id) = try await bot.participant else { throw ConversationRefusal.notInIt }
            guard let said = ConversationReply(reply.text) else { throw ConversationActorError.emptyMessage }
            message = .reply(BotReply(turnID: RoundID(reply.rounds.first), bot: id, reply: said, at: reply.at))
        case .failed(let failed):
            guard case .bot(let id) = try await bot.participant else { throw ConversationRefusal.notInIt }
            message = .failure(
                BotFailure(
                    turnID: RoundID(failed.rounds.first), bot: id, failure: ConversationFailure(failed.reason),
                    at: failed.at))
        }
        try await receive(message, from: bot)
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

    /// `event`, in its conversation, read: a round opened for it, by what's said to it or to no one
    /// in particular, or by an admin's answer to what it asked, is its to answer; what's reset or
    /// stopped stops what it's answering. It shows nothing to anyone, so nothing it reads counts as
    /// taken. Once it's no longer in its conversation, or that's deleted, it stops and no longer
    /// follows it.
    public distributed func told(_ event: OutboundEvent, in conversation: ConversationAddress) async throws -> Told {
        let bot = TurgaiConversations.BotID(rawValue: config.name.rawValue)
        switch event {
        case .said(let message, let round?)
        where message.to.isEmpty || message.to.contains(.bot(bot)):
            try await take(
                Round(
                    id: Round.ID(round), opening: .said(Round.Message(message)),
                    behalf: .person(UserAddress(message.person.id))))
        case .answered(_, let request, let answer, _, let round?):
            try await take(Round(id: Round.ID(round), opening: .answered(request, answer), behalf: request.by))
        case .reset:
            try await stop(.emptied)
        case .stopped:
            try await stop(.stopped)
        case .left(_, .bot(bot)), .deleted:
            try await stop(.left)
            return .unfollowed
        case .said, .answered, .reply, .asked, .notice, .noticeWithActions, .noted, .unnoted, .left, .posted:
            break
        }
        return .read
    }
}

// MARK: Each side's words, as the other's

extension Round.ID {
    /// The bot's round for the conversation's round `round`.
    init(_ round: RoundID) {
        self.init(rawValue: round.rawValue)
    }
}

extension RoundID {
    /// The conversation's round the bot calls `round`.
    init(_ round: Round.ID) {
        self.init(rawValue: round.rawValue)
    }
}

extension Round.Message {
    /// What was said in a conversation, as its bot reads it.
    init(_ message: InboundMessage) {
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
            at: message.receivedAt)
    }
}

extension ReplyPhase {
    init(_ phase: Phase) {
        switch phase {
        case .thinking: self = .thinking
        case .typing: self = .typing
        }
    }
}

extension ReplyStep {
    init(_ step: Step) {
        switch step {
        case .toolCalled(let name, let arguments, let at): self = .toolCalled(name: name, arguments: arguments, at: at)
        case .toolFinished(let name, let output, let failure, let at):
            self = .toolFinished(name: name, output: output, failure: failure, at: at)
        case .noticed(let words, let at): self = .noticed(words: words, at: at)
        }
    }
}

extension ReplyEvent {
    /// What a bot shows of the round `round` while it answers it, as its conversation shows it.
    init(_ progress: Round.Progress, of round: RoundID, in conversationID: ConversationID) {
        switch progress {
        case .phase(let phase): self = .phase(conversationID: conversationID, turnID: round, phase: ReplyPhase(phase))
        case .status(let message): self = .status(conversationID: conversationID, turnID: round, message: message)
        case .step(let step): self = .step(conversationID: conversationID, turnID: round, step: ReplyStep(step))
        case .partial(let text): self = .partial(conversationID: conversationID, turnID: round, text: text)
        case .stillAnswering(let phase):
            self = .keepAlive(conversationID: conversationID, turnID: round, phase: ReplyPhase(phase))
        }
    }
}

extension ConversationFailure {
    /// Why a bot's rounds have no reply, as its conversation keeps it.
    init(_ reason: Failure.Reason) {
        switch reason {
        case .stopped: self.init(kind: .cancelled, message: "Stopped.")
        case .model(let words): self.init(kind: .model, message: words)
        case .unknown(let words): self.init(kind: .unknown, message: words)
        }
    }
}

extension ConversationRound {
    /// A round as a bot's agent answered it, as its conversation's people read it.
    init(_ record: RoundRecord) {
        let outcome: Outcome =
            switch record.outcome {
            case .running: .running
            case .replied(let text, let at): .replied(text, at: at)
            case .failed(let why, let at): .failed(why, at: at)
            case .cancelled(let at): .cancelled(at: at)
            case .interrupted(let at): .interrupted(at: at)
            }
        self.init(
            id: RoundID(record.id), message: record.message, startedAt: record.startedAt,
            steps: record.steps.map(ReplyStep.init), outcome: outcome)
    }
}
