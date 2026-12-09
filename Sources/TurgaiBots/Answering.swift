import Hail
import TurgaiCalls
import TurgaiConversations
import TurgaiEssentials

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What a bot is answering: the rounds it gave its agent, for one of its conversation's people, and
/// what the agent has done with them so far. It decides, from each thing the agent does, what the
/// bot does about it; the bot only does it.
struct Answering: Equatable, Sendable {
    /// One of the agent's turns, as the bot shows it: under the first round it answers.
    struct Shown: Equatable, Sendable {
        var rounds: [RoundID] = []
        var phase: ReplyPhase = .thinking
    }

    /// What the bot does about something its agent did.
    enum Effect: Equatable, Sendable {
        /// Tells its conversation: a reply, that rounds ended with none, or what's shown meanwhile.
        case tell(BotMessage)
        /// Hands what was said and answered to its space, for its author's memory.
        case remember(InboundMessage, answered: String)
        /// Names its conversation from what was said and answered, if it has no title.
        case name(after: InboundMessage, answered: String)
        /// Asks its space for exactly what a turn's scope didn't allow.
        case ask(ExactRequest)
        /// Gives its agent nothing more: every round has ended, and the agent is idle.
        case finish
    }

    /// Where a round its conversation told the bot goes.
    enum Place: Equatable, Sendable {
        /// The bot has it already: told again, it changes nothing.
        case known
        /// The bot answers nothing: it starts answering, with this round.
        case starts
        /// To the agent, with what it's answering, for the same person.
        case joins
        /// After what it's answering, which is for someone else.
        case waits
    }

    let bot: BotID
    let conversation: ConversationID
    let behalf: Round.Behalf
    /// The rounds given to its agent that haven't ended, in the order given.
    private(set) var open: [Round]
    /// The agent's turns under way: which rounds each answers, as the agent says it took them.
    private(set) var turns: [Hail.TurnID: Shown] = [:]
    /// The agent's turn it showed something of last.
    private(set) var showing: Hail.TurnID?
    /// The rounds shown as started.
    private(set) var started: Set<RoundID>

    /// Answering started with `round`, which is shown as started as it's taken.
    init(_ round: Round, by bot: BotID, in conversation: ConversationID) {
        self.bot = bot
        self.conversation = conversation
        self.behalf = round.behalf
        self.open = [round]
        self.started = [round.id]
    }

    /// Where `round` goes, as `answering` and what's `waiting` are.
    static func place(_ round: Round, in answering: Answering?, waiting: [Round]) -> Place {
        if waiting.contains(where: { $0.id == round.id }) { return .known }
        guard let answering else { return .starts }
        if answering.open.contains(where: { $0.id == round.id }) { return .known }
        return answering.behalf == round.behalf ? .joins : .waits
    }

    /// `round` given to its agent too.
    mutating func join(_ round: Round) {
        open.append(round)
    }

    /// What the bot does about `update`, one thing its agent did. What the agent was given says
    /// which rounds a turn answers; its reply, or its failure, ends them all; the rest is shown
    /// under the turn's first round. Once the agent is idle and no round is open, it's finished.
    /// Refused when a call's refusal carries a request that doesn't read.
    mutating func saw(_ update: AgentRunUpdate<AgentReply>) throws -> [Effect] {
        switch update.event {
        case .received(let input, _):
            guard let round = input.id.flatMap(RoundID.init), open.contains(where: { $0.id == round }),
                turns[update.turn]?.rounds.contains(round) != true
            else { return [] }
            turns[update.turn, default: Shown()].rounds.append(round)
            // A turn's first round shows it started, unless it showed that as it was taken.
            guard turns[update.turn]?.rounds.first == round, started.insert(round).inserted else { return [] }
            return [.tell(.show(.reply(.started(conversationID: conversation, turnID: round))))]

        case .responseRecorded(let reply, let at):
            guard let rounds = turns[update.turn]?.rounds, let first = rounds.first else { return [] }
            let answered = close(rounds)
            let also = Array(rounds.dropFirst())
            guard let said = ConversationReply(reply.text) else {
                let failure = ConversationBot.modelFailure(for: HailAdapterError.emptyResponse)
                return [.tell(.failure(BotFailure(turnID: first, bot: bot, failure: failure, at: at, also: also)))]
            }
            // What was said and answered is its author's to remember, and names the conversation.
            let heard = answered.compactMap { if case .said(let message) = $0.opening { message } else { nil } }
            return [.tell(.reply(BotReply(turnID: first, bot: bot, reply: said, at: at, also: also)))]
                + heard.filter { !$0.text.trimmed().isEmpty }.map { .remember($0, answered: said.text) }
                + (heard.first.map { [.name(after: $0, answered: said.text)] } ?? [])

        case .runFailed(let error, let at):
            guard let rounds = turns[update.turn]?.rounds, let first = rounds.first, !close(rounds).isEmpty
            else { return [] }
            let failure = error == .cancelled ? Self.stopped : ConversationBot.modelFailure(for: error)
            return [
                .tell(
                    .failure(
                        BotFailure(turnID: first, bot: bot, failure: failure, at: at, also: Array(rounds.dropFirst()))))
            ]

        case .idle:
            turns[update.turn] = nil
            return open.isEmpty ? [.finish] : []

        case .runStarted, .runCompleted, .modelOutputGenerated, .modelOutputDiscarded, .modelOutputPartialUpdated,
            .toolRequested, .toolCompleted, .status, .reasoning:
            guard let round = turns[update.turn]?.rounds.first else { return [] }
            showing = update.turn
            return try HailRunMapper.map(update).flatMap { follow($0, of: update.turn, as: round) }
        }
    }

    /// One thing the agent did in its turn `turn`, shown as part of the round `round`.
    private mutating func follow(_ event: HailModelEvent, of turn: Hail.TurnID, as round: RoundID) -> [Effect] {
        func show(_ reply: ReplyEvent) -> Effect { .tell(.show(.reply(reply))) }
        switch event {
        case .reasoning:
            return phase(.thinking, of: turn, as: round)
        case .status(let message):
            return [show(.status(conversationID: conversation, turnID: round, message: message))]
        case .toolCalled(let name, let arguments, let at):
            return [
                show(.status(conversationID: conversation, turnID: round, message: "Using \(name)…")),
                show(
                    .step(
                        conversationID: conversation, turnID: round,
                        step: .toolCalled(name: name, arguments: arguments, at: at))),
            ]
        case .toolFinished(let name, let output, let failure, let at):
            return [
                show(
                    .step(
                        conversationID: conversation, turnID: round,
                        step: .toolFinished(name: name, output: output, failure: failure, at: at)))
            ]
        case .reply(let text):
            return phase(.typing, of: turn, as: round)
                + [show(.partial(conversationID: conversation, turnID: round, text: text))]
        case .needed(let request):
            return [.ask(request)]
        case .started, .completed:
            return []
        }
    }

    /// The turn `turn` shown in `phase`, once, as it gets there.
    private mutating func phase(_ phase: ReplyPhase, of turn: Hail.TurnID, as round: RoundID) -> [Effect] {
        guard turns[turn]?.phase != phase else { return [] }
        turns[turn]?.phase = phase
        return [.tell(.show(.reply(.phase(conversationID: conversation, turnID: round, phase: phase))))]
    }

    /// `rounds` ended: those of them that were open, which no longer are.
    private mutating func close(_ rounds: [RoundID]) -> [Round] {
        let closed = open.filter { rounds.contains($0.id) }
        open.removeAll { rounds.contains($0.id) }
        return closed
    }

    /// That it's still answering, shown now and then: the round it showed something of last, or the
    /// first it was given. None once nothing is open.
    var beat: ReplyEvent? {
        let turn = showing.flatMap { turns[$0] }
        guard let round = turn?.rounds.first ?? open.first?.id else { return nil }
        return .keepAlive(conversationID: conversation, turnID: round, phase: turn?.phase ?? .thinking)
    }

    /// What its conversation is told when it's over with rounds still open: that they ended with no
    /// reply, for `failure`. None when every round has ended.
    func ending(with failure: ConversationFailure?, at: Date) -> BotMessage? {
        guard let first = open.first else { return nil }
        return .failure(
            BotFailure(
                turnID: first.id, bot: bot,
                failure: failure ?? ConversationFailure(kind: .unknown, message: "The turn ended without a reply."),
                at: at, also: open.dropFirst().map(\.id)))
    }

    /// Why rounds someone stopped have no reply.
    static let stopped = ConversationFailure(kind: .cancelled, message: "Stopped.")
}
