import Hail
import TurgaiCalls
import TurgaiEssentials

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What a bot is answering: the rounds it gave its agent, for one party, and what the agent has
/// done with them so far. It decides, from each thing the agent does, what the bot does about it;
/// the bot only does it.
struct Answering: Equatable, Sendable {
    /// One of the agent's turns, as the bot shows it: under the first round it answers.
    struct Shown: Equatable, Sendable {
        var rounds: [Round.ID] = []
        var phase: Phase = .thinking
    }

    /// What the bot does about something its agent did.
    enum Effect: Equatable, Sendable {
        /// Tells its room: a reply, that rounds ended with none, or what's shown meanwhile.
        case tell(BotEvent)
        /// Keeps that rounds ended, once its room was told.
        case answered(Rounds)
        /// Hands what was said and answered to whoever keeps it, for its author's memory.
        case remember(Round.Message, by: Party, answered: String)
        /// Names its room from what was said and answered, if it has no title.
        case name(after: Round.Message, answered: String)
        /// Asks for exactly what a turn's scope didn't allow.
        case ask(ExactRequest)
        /// Gives its agent nothing more: every round has ended, and the agent is idle.
        case finish
    }

    /// Where a round the bot owes goes.
    enum Place: Equatable, Sendable {
        /// It's with the agent, or waiting, already.
        case known
        /// The bot answers nothing: it starts answering, with this round.
        case starts
        /// To the agent, with what it's answering: something said, for the same party.
        case joins
        /// After what it's answering: it's for someone else, or it's an admin's answer, which the
        /// work that goes on from it has in its scope only when that opens anew.
        case waits
    }

    /// How its agent is asked to answer.
    enum Asking: Equatable, Sendable {
        case text
        case aloud
    }

    /// How a bot asks its agent to answer what's made as `kind` says: aloud, what's spoken, when
    /// one of its models talks, as `talks` says; in text, anything else.
    static func asking(_ kind: Round.Kind, talks: Bool) -> Asking {
        kind == .spoken && talks ? .aloud : .text
    }

    let behalf: Party
    /// How what it started with was made: what it's given after is answered the same way.
    let kind: Round.Kind
    /// The rounds given to its agent that haven't ended, in the order given.
    private(set) var open: [Round]
    /// The agent's turns under way: which rounds each answers, as the agent says it took them.
    private(set) var turns: [Hail.TurnID: Shown] = [:]
    /// The agent's turn it showed something of last.
    private(set) var showing: Hail.TurnID?
    /// The rounds shown as started.
    private(set) var started: Set<Round.ID>
    /// Whether whoever it answers is giving it pieces of what they're saying: it isn't finished
    /// while they are.
    private(set) var given = false

    /// Answering started with `round`, which is shown as started as it's taken.
    init(_ round: Round) {
        self.behalf = round.behalf
        self.kind = round.kind
        self.open = [round]
        self.started = [round.id]
    }

    /// Answering started with what `behalf` is giving it in bytes, made as `kind` says.
    init(hearing behalf: Party, kind: Round.Kind) {
        self.behalf = behalf
        self.kind = kind
        self.open = []
        self.started = []
        self.given = true
    }

    /// Whoever it answers is giving it pieces of what they're saying.
    mutating func hears() {
        given = true
    }

    /// They've said all they will: finished, when nothing is open.
    mutating func heardAll() -> [Effect] {
        given = false
        return open.isEmpty && turns.isEmpty ? [.finish] : []
    }

    /// Where `round` goes, as `answering` and what's `waiting` are.
    static func place(_ round: Round, in answering: Answering?, waiting: [Round]) -> Place {
        if waiting.contains(where: { $0.id == round.id }) { return .known }
        guard let answering else { return .starts }
        if answering.open.contains(where: { $0.id == round.id }) { return .known }
        guard case .said = round.opening, answering.behalf == round.behalf else { return .waits }
        // Made another way, it's answered its own way: after this, not within it.
        guard round.kind == answering.kind else { return .waits }
        return .joins
    }

    /// `round` given to its agent too.
    mutating func join(_ round: Round) {
        open.append(round)
    }

    /// What the bot does about `update`, one thing its agent did. What the agent was given says
    /// which rounds a turn answers; its reply, or its failure, ends them all; the rest is shown
    /// under the turn's first round. Once the agent is idle and no round is open, it's finished.
    /// Refused when a call's refusal carries a request that doesn't read.
    mutating func saw<Answer: BotAnswer>(_ update: AgentRunUpdate<Answer>) throws -> [Effect] {
        switch update.event {
        case .received(let input, let at):
            guard let round = input.id.flatMap(Round.ID.init) else { return [] }
            guard open.contains(where: { $0.id == round }) else {
                // No round it gave: what its agent made of what it was given in bytes, whole. It's
                // theirs, said, and a round as any other, which shows it started when it's its
                // turn's first.
                let heard = Round(
                    id: round,
                    opening: .said(Round.Message(id: round.rawValue, text: Self.words(of: input.content), at: at, kind: kind)),
                    behalf: behalf)
                open.append(heard)
                turns[update.turn, default: Shown()].rounds.append(round)
                let begins = turns[update.turn]?.rounds.first == round
                started.insert(round)
                return [.tell(.heard(heard))] + (begins ? [.tell(.started(round))] : [])
            }
            guard turns[update.turn]?.rounds.contains(round) != true else { return [] }
            turns[update.turn, default: Shown()].rounds.append(round)
            // A turn's first round shows it started, unless it showed that as it was taken.
            guard turns[update.turn]?.rounds.first == round, started.insert(round).inserted else { return [] }
            return [.tell(.started(round))]

        case .responseRecorded(let reply, let at):
            guard let rounds = turns[update.turn].flatMap({ Rounds($0.rounds) }) else { return [] }
            let answered = close(rounds)
            let text = reply.text.trimmed()
            guard !text.isEmpty else {
                let reason = Failure.Reason.model(ConversationBot.failureWords(for: HailAdapterError.emptyResponse))
                return [.tell(.failed(Failure(reason: reason, rounds: rounds, at: at))), .answered(rounds)]
            }
            // What was said and answered is its author's to remember, and names the room.
            let heard = answered.compactMap { round -> (Round.Message, Party)? in
                if case .said(let message) = round.opening { (message, round.behalf) } else { nil }
            }
            return [.tell(.replied(Reply(text: text, rounds: rounds, at: at))), .answered(rounds)]
                + heard.filter { !$0.0.text.trimmed().isEmpty }.map { .remember($0.0, by: $0.1, answered: text) }
                + (heard.first.map { [.name(after: $0.0, answered: text)] } ?? [])

        case .runFailed(let error, let at):
            guard let rounds = turns[update.turn].flatMap({ Rounds($0.rounds) }), !close(rounds).isEmpty
            else {
                // What it was given in bytes couldn't be made out: nothing was said to answer, and
                // its room is told why.
                guard given, turns[update.turn] == nil, error != .cancelled else { return [] }
                given = false
                return [.tell(.notice("Couldn't make it out: \(ConversationBot.failureWords(for: error))"))]
            }
            let reason: Failure.Reason =
                error == .cancelled ? .stopped : .model(ConversationBot.failureWords(for: error))
            return [.tell(.failed(Failure(reason: reason, rounds: rounds, at: at))), .answered(rounds)]

        case .idle:
            turns[update.turn] = nil
            return open.isEmpty && !given ? [.finish] : []

        case .modelOutputAdded(let frame, let part, _):
            // A frame of what the reply has besides its text, such as its sound: its room's, as it
            // comes.
            guard let round = turns[update.turn]?.rounds.first else { return [] }
            let passed: Round.Frame =
                switch frame {
                case .start(let header): .start(mediaType: header.mediaType.rawValue)
                case .chunk(let data): .chunk(data)
                case .end: .end
                }
            return [.tell(.progress(round, .frame(passed, part: part)))]

        case .runStarted, .runCompleted, .modelOutputGenerated, .modelOutputDiscarded, .modelOutputPartialUpdated,
            .toolRequested, .toolCompleted, .status, .reasoning:
            guard let round = turns[update.turn]?.rounds.first else { return [] }
            showing = update.turn
            return try HailRunMapper.map(update).flatMap { follow($0, of: update.turn, as: round) }
        }
    }

    /// One thing the agent did in its turn `turn`, shown as part of the round `round`.
    private mutating func follow(_ event: HailModelEvent, of turn: Hail.TurnID, as round: Round.ID) -> [Effect] {
        switch event {
        case .reasoning:
            return phase(.thinking, of: turn, as: round)
        case .status(let message):
            return [.tell(.progress(round, .status(message)))]
        case .toolCalled(let name, let arguments, let at):
            return [
                .tell(.progress(round, .status("Using \(name)…"))),
                .tell(.progress(round, .step(.toolCalled(name: name, arguments: arguments, at: at)))),
            ]
        case .toolFinished(let name, let output, let failure, let at):
            return [
                .tell(.progress(round, .step(.toolFinished(name: name, output: output, failure: failure, at: at))))
            ]
        case .reply(let text):
            // Its text starts as it's first written, and comes whole each time: its reply's first part.
            let typing = phase(.typing, of: turn, as: round)
            let starts: [Effect] = typing.isEmpty ? [] : [.tell(.progress(round, .frame(.start(mediaType: Self.text), part: 0)))]
            return typing + starts + [.tell(.progress(round, .frame(.chunk(Data(text.utf8)), part: 0)))]
        case .replyWithdrawn:
            // What it was writing goes, and its next reply starts again, as its first did.
            return [.tell(.progress(round, .withdrawn))] + phase(.thinking, of: turn, as: round)
        case .needed(let request):
            return [.ask(request)]
        case .started, .completed:
            return []
        }
    }

    /// What text is, as a media type says it.
    static let text = "text/plain;charset=utf-8"

    /// The words of `content`, something said to the agent: its text, without what's said about it.
    static func words(of content: Content) -> String {
        content.parts.compactMap { if case .text(let text) = $0 { text.rawValue } else { nil } }.joined(separator: "\n")
    }

    /// The turn `turn` shown in `phase`, once, as it gets there.
    private mutating func phase(_ phase: Phase, of turn: Hail.TurnID, as round: Round.ID) -> [Effect] {
        guard turns[turn]?.phase != phase else { return [] }
        turns[turn]?.phase = phase
        return [.tell(.progress(round, .phase(phase)))]
    }

    /// `rounds` ended: those of them that were open, which no longer are.
    private mutating func close(_ rounds: Rounds) -> [Round] {
        let closed = open.filter { rounds.all.contains($0.id) }
        open.removeAll { rounds.all.contains($0.id) }
        return closed
    }

    /// That it's still answering, shown now and then: the round it showed something of last, or the
    /// first it was given. None once nothing is open.
    var beat: BotEvent? {
        let turn = showing.flatMap { turns[$0] }
        guard let round = turn?.rounds.first ?? open.first?.id else { return nil }
        return .progress(round, .stillAnswering(turn?.phase ?? .thinking))
    }

    /// The rounds still open when it's over, ended with no reply, for `reason`: none when every
    /// round has ended.
    func ending(with reason: Failure.Reason?, at: Date) -> Failure? {
        Rounds(open.map(\.id)).map {
            Failure(reason: reason ?? .unknown("The turn ended without a reply."), rounds: $0, at: at)
        }
    }
}
