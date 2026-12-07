import TurgaiCalls
import TurgaiConversations
import TurgaiEssentials

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// The answer a bot gives to a message, by its own id: the bot keeps what it's answering, and what
/// it answered, under it. It's the id of the conversation's round the answer is for, as the bot
/// holds it; the two are told apart, and converted where the bot and its conversation meet.
public struct AnswerID: Hashable, Codable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

/// One of the agent's turns, by the id its own history keeps it under: what a conversation's turn
/// links to, to find what the agent did.
public struct AgentTurnID: Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

/// A message a bot answers, in the turn its conversation named for it.
public struct PendingConversationMessage: Hashable, Codable, Sendable {
    public let message: InboundMessage
    public let turnID: AnswerID

    public init(message: InboundMessage, turnID: AnswerID) {
        self.message = message
        self.turnID = turnID
    }
}

/// The successful result of one model operation.
///
/// A model operation may complete without a conversational message. That is an
/// explicit domain outcome for work that intentionally has no reply; it is not
/// the representation of an empty model string.
public enum ConversationCompletion: Hashable, Codable, Sendable {
    /// The agent's reply, from the turn of its own that made it.
    case reply(ConversationReply, agentTurn: AgentTurnID)
    case `void`
}

/// A bot's inbox in a conversation: the messages waiting for it, the one it's answering, and how its
/// last turn ended. It answers one at a time.
public struct AgentInbox: Hashable, Codable, Sendable {
    /// What the bot is doing with its inbox: nothing, answering, or stopped at an answer that failed.
    public enum Status: Hashable, Codable, Sendable {
        case idle
        case running(AnswerID)
        case failed(ConversationFailure)
    }

    public internal(set) var status: Status = .idle
    /// The messages it took, the last 256: one sent again isn't taken twice.
    public internal(set) var acceptedMessageIDs: [MessageID] = []
    public internal(set) var pendingMessages: [PendingConversationMessage] = []
    public internal(set) var activeMessage: PendingConversationMessage?

    public init() {}

    public var activeTurnID: AnswerID? {
        guard case .running(let turnID) = status else { return nil }
        return turnID
    }

    /// The inbox after `event`: the one place it changes.
    public func applying(_ event: AgentInboxEvent) -> AgentInbox {
        var next = self
        switch event {
        case .queued(let pending):
            next.accept(pending.message.id)
            next.pendingMessages.append(pending)
        case .turnStarted(let pending):
            next.accept(pending.message.id)
            if let index = next.pendingMessages.firstIndex(where: { $0.turnID == pending.turnID }) {
                next.pendingMessages.remove(at: index)
            }
            next.activeMessage = pending
            next.status = .running(pending.turnID)
        case .turnCompleted(let turnID):
            guard activeTurnID == turnID else { return self }
            next.activeMessage = nil
            next.status = .idle
        case .turnFailed(let turnID, let failure, _, _):
            guard activeTurnID == turnID else { return self }
            next.activeMessage = nil
            next.status = .failed(failure)
        }
        return next
    }

    /// The inbox once the turn on `turnID` has its reply: the reply ends the turn, before its
    /// completion is journaled, so a crash between the two can't lose it.
    func answered(_ turnID: AnswerID) -> AgentInbox {
        guard activeTurnID == turnID else { return self }
        var next = self
        next.activeMessage = nil
        next.status = .idle
        return next
    }

    /// The inbox reset: nothing waiting, and no turn.
    func emptied() -> AgentInbox {
        var next = self
        next.activeMessage = nil
        next.pendingMessages.removeAll(keepingCapacity: true)
        next.status = .idle
        return next
    }

    private mutating func accept(_ messageID: MessageID) {
        guard !acceptedMessageIDs.contains(messageID) else { return }
        acceptedMessageIDs.append(messageID)
        if acceptedMessageIDs.count > 256 {
            acceptedMessageIDs.removeFirst(acceptedMessageIDs.count - 256)
        }
    }
}

/// What happened in a bot's inbox.
public enum AgentInboxEvent: Hashable, Codable, Sendable {
    /// A message waits while another is answered.
    case queued(PendingConversationMessage)
    case turnStarted(PendingConversationMessage)
    case turnCompleted(AnswerID)
    /// The turn failed, `at` then: in the agent's turn `agentTurn`, when the agent had opened one.
    case turnFailed(AnswerID, ConversationFailure, agentTurn: AgentTurnID?, at: Date)
}

/// The turn a bot runs to answer a message, on behalf of whoever said it.
public struct ConversationTurnRequest: Hashable, Codable, Sendable {
    public let conversationID: ConversationID
    public let turnID: AnswerID
    public let message: InboundMessage

    public init(conversationID: ConversationID, turnID: AnswerID, message: InboundMessage) {
        self.conversationID = conversationID
        self.turnID = turnID
        self.message = message
    }

    init(_ pending: PendingConversationMessage, in conversationID: ConversationID) {
        self.init(conversationID: conversationID, turnID: pending.turnID, message: pending.message)
    }
}

/// Which of a conversation's turns each of a bot's agent's turns was: how what the agent did is
/// found again.
public struct ConversationAgentTurns: Hashable, Codable, Sendable {
    public let links: [AgentTurnID: AnswerID]

    public init(links: [AgentTurnID: AnswerID]) {
        self.links = links
    }
}

/// What a bot keeps happening in a conversation.
public enum BotEvent: Codable, Sendable, Equatable {
    /// Its inbox: a message waiting, or a turn starting or ending.
    case inbox(AgentInboxEvent)
    /// The turn answering `message` needed what its scope didn't allow, which its space's admins
    /// are asked for: the answer continues it.
    case awaiting(AccessRequestID, PendingConversationMessage)
    /// The answer to it came, and continues the turn that waited.
    case answered(AccessRequestID)
    /// What it says in its conversation, kept until the conversation takes it: a reply, made in its
    /// agent's turn `agentTurn`, or that a turn ended with none.
    case saying(BotMessage, agentTurn: AgentTurnID?)
    /// Its conversation took what it said in the turn `turnID`.
    case said(AnswerID)
    /// Its conversation was emptied: nothing waits, and no turn runs.
    case reset
}

/// What a bot keeps of a conversation it's in: its inbox, the turns waiting for an answer from its
/// space's admins, what it said that its conversation hasn't taken yet, and its agent's turns.
public struct BotState: Hashable, Codable, Sendable {
    public internal(set) var inbox = AgentInbox()
    /// The turns that wait for an answer from its space's admins, by what each asked for.
    public internal(set) var awaiting: [AccessRequestID: PendingConversationMessage] = [:]
    /// What it said that its conversation hasn't taken yet, in the order it said it.
    public internal(set) var unsaid: [BotMessage] = []
    /// Which of its conversation's turns each of its agent's turns was.
    public internal(set) var agentTurns: [AgentTurnID: AnswerID] = [:]

    public init() {}

    public mutating func apply(_ event: BotEvent) {
        switch event {
        case .inbox(let event):
            if case .turnFailed(let turnID, _, let agentTurn?, _) = event, inbox.activeTurnID == turnID {
                agentTurns[agentTurn] = turnID
            }
            inbox = inbox.applying(event)
        case .awaiting(let id, let message):
            awaiting[id] = message
        case .answered(let id):
            awaiting[id] = nil
        case .saying(let message, let agentTurn):
            guard let turnID = message.turnID else { return }
            if !unsaid.contains(where: { $0.turnID == turnID }) { unsaid.append(message) }
            if let agentTurn { agentTurns[agentTurn] = turnID }
            if case .reply = message { inbox = inbox.answered(turnID) }
        case .said(let turnID):
            unsaid.removeAll { $0.turnID == turnID }
        case .reset:
            inbox = inbox.emptied()
            awaiting.removeAll()
            unsaid.removeAll()
            agentTurns.removeAll()
        }
    }

    /// It after `events`, in order.
    public func applying(_ events: [BotEvent]) -> BotState {
        var next = self
        for event in events { next.apply(event) }
        return next
    }
}

extension BotMessage {
    /// The turn it's of: none for what's only shown.
    var turnID: AnswerID? {
        switch self {
        case .reply(let reply): AnswerID(reply.turnID)
        case .failure(let failed): AnswerID(failed.turnID)
        case .show: nil
        }
    }
}

/// What a bot does once an action's events are kept.
public enum BotEffect: Hashable, Sendable {
    /// Runs the turn that answers the request.
    case runReply(ConversationTurnRequest)
    /// Tells its conversation what it says or shows.
    case tell(BotMessage)
    case cancelModel(AnswerID)
}

/// What happens to a bot in a conversation.
public enum BotAction: Sendable {
    /// Its conversation says `message`, which it answers in the turn `turnID`.
    case receive(message: InboundMessage, turnID: AnswerID)
    /// The turn running now needed what its scope didn't allow, which its space's admins are asked
    /// for, as `id`.
    case awaiting(AccessRequestID)
    /// An admin answered `request`: the turn that waited for it continues, as `turnID`, with the
    /// answer, on behalf of whoever asked.
    case answered(AccessRequest, AccessAnswer, turnID: AnswerID, at: Date)
    /// The model finished the turn `at` then.
    case modelCompleted(turnID: AnswerID, completion: ConversationCompletion, at: Date)
    /// The model failed the turn `at` then, in the agent's turn `agentTurn` when it had opened one.
    case modelFailed(turnID: AnswerID, failure: ConversationFailure, agentTurn: AgentTurnID?, at: Date)
    /// Its conversation took what it said in the turn `turnID`.
    case said(AnswerID)
    case reset
    /// The turn running now stopped, the conversation kept: the model's failure, as cancelled,
    /// closes the turn.
    case stop
    /// Brought back: the turn it was answering goes on, and what it said that wasn't taken is said
    /// again.
    case resume
}

// MARK: Deciding

/// What an action comes to: the events it journals, in order, and what's done once they are.
public struct BotDecision: Equatable, Sendable {
    public let events: [BotEvent]
    public let effects: [BotEffect]

    public init(events: [BotEvent] = [], effects: [BotEffect] = []) {
        self.events = events
        self.effects = effects
    }
}

extension BotDecision {
    /// What `action` comes to for `bot`, in the conversation `conversationID`, as `state` is. Only
    /// applying its events changes the bot.
    public init(_ action: BotAction, for bot: BotID, in conversationID: ConversationID, as state: BotState) {
        self = Self.deciding(action, for: bot, in: conversationID, as: state)
    }

    private static func deciding(
        _ action: BotAction, for bot: BotID, in conversationID: ConversationID, as state: BotState
    ) -> BotDecision {
        switch action {
        case .receive(let message, let turnID):
            guard message.conversationID == conversationID,
                !state.inbox.acceptedMessageIDs.contains(message.id)
            else { return BotDecision() }
            // Its model reads what was said, without the space around it.
            let pending = PendingConversationMessage(
                message: InboundMessage(
                    id: message.id, channelMessageID: message.channelMessageID, conversationID: message.conversationID,
                    participantID: message.participantID, person: message.person, author: message.author,
                    text: message.text.trimmed(), attachments: message.attachments, receivedAt: message.receivedAt,
                    to: message.to, through: message.through),
                turnID: turnID)
            guard case .running = state.inbox.status else {
                // Idle, or failed: the oldest waiting message starts, which is this one if none waits.
                let next = state.inbox.pendingMessages.first ?? pending
                let queued: [BotEvent] = next == pending ? [] : [.inbox(.queued(pending))]
                return BotDecision(
                    events: queued + [.inbox(.turnStarted(next))],
                    effects: starting(next, in: conversationID))
            }
            return BotDecision(events: [.inbox(.queued(pending))])

        case .awaiting(let id):
            guard let active = state.inbox.activeMessage, state.awaiting[id] == nil else { return BotDecision() }
            return BotDecision(events: [.awaiting(id, active)])

        case .answered(let request, let answer, let turnID, let at):
            guard let waited = state.awaiting[request.id] else { return BotDecision() }
            // The turn that waited continues: its asker is told the answer, as their next message.
            let told = InboundMessage(
                id: MessageID(rawValue: request.id.rawValue), conversationID: conversationID,
                participantID: waited.message.participantID, person: waited.message.person,
                author: waited.message.author, text: answer.said(about: request.request), receivedAt: at)
            let answered = BotEvent.answered(request.id)
            let continued = deciding(
                .receive(message: told, turnID: turnID), for: bot, in: conversationID,
                as: state.applying([answered]))
            return BotDecision(events: [answered] + continued.events, effects: continued.effects)

        case .modelCompleted(let turnID, let completion, let at):
            guard state.inbox.activeTurnID == turnID else { return BotDecision() }
            var events: [BotEvent] = []
            var effects: [BotEffect] = []
            switch completion {
            case .reply(let reply, let agentTurn):
                let said = BotMessage.reply(BotReply(turnID: RoundID(turnID), bot: bot, reply: reply, at: at))
                events.append(.saying(said, agentTurn: agentTurn))
                effects.append(.tell(said))
            case .void:
                effects.append(.tell(.show(.reply(.completed(conversationID: conversationID, turnID: RoundID(turnID))))))
            }
            events.append(.inbox(.turnCompleted(turnID)))
            let next = startingNext(in: conversationID, as: state)
            return BotDecision(events: events + next.events, effects: effects + next.effects)

        case .modelFailed(let turnID, let failure, let agentTurn, let at):
            guard state.inbox.activeTurnID == turnID else { return BotDecision() }
            let said = BotMessage.failure(BotFailure(turnID: RoundID(turnID), bot: bot, failure: failure, at: at))
            // A message already waiting is the person's next word: it starts now, as after a reply.
            let next = startingNext(in: conversationID, as: state)
            return BotDecision(
                events: [
                    .inbox(.turnFailed(turnID, failure, agentTurn: agentTurn, at: at)),
                    .saying(said, agentTurn: agentTurn),
                ] + next.events,
                effects: [.tell(said)] + next.effects)

        case .said(let turnID):
            guard state.unsaid.contains(where: { $0.turnID == turnID }) else { return BotDecision() }
            return BotDecision(events: [.said(turnID)])

        case .reset:
            let cancel = state.inbox.activeTurnID.map { [BotEffect.cancelModel($0)] } ?? []
            return BotDecision(events: [.reset], effects: cancel)

        case .stop:
            return BotDecision(effects: state.inbox.activeTurnID.map { [.cancelModel($0)] } ?? [])

        case .resume:
            let retold = state.unsaid.map(BotEffect.tell)
            switch state.inbox.status {
            case .idle, .failed:
                let next = startingNext(in: conversationID, as: state)
                return BotDecision(events: next.events, effects: retold + next.effects)
            case .running:
                guard let active = state.inbox.activeMessage else { return BotDecision(effects: retold) }
                return BotDecision(effects: retold + [.runReply(ConversationTurnRequest(active, in: conversationID))])
            }
        }
    }

    /// The turn answering `pending` starting: shown as it starts, and run.
    private static func starting(_ pending: PendingConversationMessage, in conversationID: ConversationID)
        -> [BotEffect]
    {
        [
            .tell(.show(.reply(.started(conversationID: conversationID, turnID: RoundID(pending.turnID))))),
            .runReply(ConversationTurnRequest(pending, in: conversationID)),
        ]
    }

    /// The oldest waiting message's turn starting, if one waits.
    private static func startingNext(in conversationID: ConversationID, as state: BotState) -> BotDecision {
        guard let next = state.inbox.pendingMessages.first else { return BotDecision() }
        return BotDecision(events: [.inbox(.turnStarted(next))], effects: starting(next, in: conversationID))
    }
}
