import AnyLanguageModel
import Hail
import ScopedEffect
import Testing
import TurgaiCalls

@testable import TurgaiBots

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What a bot decides from what its agent does, with no actor and no model: the rounds a reply
/// answers, what's shown meanwhile, and when it's finished.
struct AnsweringTests {
    private let at = Date(timeIntervalSince1970: 10)

    private func said(_ text: String, by party: Party = .ann) -> Round {
        Round(opening: .said(Round.Message(text: text, at: Date(timeIntervalSince1970: 1))), behalf: party)
    }

    private func update(_ event: AgentRunEvent<AgentReply>, of turn: String) -> AgentRunUpdate<AgentReply> {
        AgentRunUpdate(turn: Hail.TurnID(turn), event: event)
    }

    /// What the agent says it was given: `round`, in its turn `turn`.
    private func received(_ round: Round, in turn: String) throws -> AgentRunUpdate<AgentReply> {
        // What the agent took of it, whole: its words, after what's said about it.
        guard let message = message(of: round) else { throw EmptyText() }
        let input = try round.input
        let words = try Content(message.text)
        let content = input.header.about.map { Content(.structured($0)).appending(words) } ?? words
        return update(.received(AgentHistory.Input(id: input.id, content: content, at: at), at: at), of: turn)
    }

    private func message(of round: Round) -> Round.Message? {
        if case .said(let message) = round.opening { message } else { nil }
    }

    /// What the agent says it received of what it's given in bytes: `text`, whole, under `id`, in
    /// its turn `turn`.
    private func heard(_ text: String, as id: Round.ID, in turn: String) throws -> AgentRunUpdate<AgentReply> {
        update(.received(AgentHistory.Input(id: InputID(id), content: try Content(text), at: at), at: at), of: turn)
    }

    private func started(_ turn: String) -> AgentRunUpdate<AgentReply> {
        update(.runStarted(agentID: AgentID(role: Role("bot"), contextID: AgentContextID("chat")), at: at), of: turn)
    }

    /// What someone says aloud is theirs, said, once it's received, which it is whole: a round as
    /// any typed one, which the reply answers.
    /// The bot isn't finished while they may say more.
    @Test
    func whatsHeardIsARoundOnceItsWhole() throws {
        var answering = Answering(hearing: .ann, kind: .spoken)
        let id = Round.ID()
        #expect(answering.open.isEmpty)

        let said = Round(
            id: id,
            opening: .said(Round.Message(id: id.rawValue, text: "What is the capital of France?", at: at, kind: .spoken)),
            behalf: .ann)
        #expect(
            try answering.saw(heard("What is the capital of France?", as: id, in: "t1"))
                == [.tell(.heard(said)), .tell(.started(id))])
        #expect(try answering.saw(started("t1")).isEmpty)
        #expect(answering.open == [said])
        // Told back as said in its room, it's the round the bot has already.
        #expect(Answering.place(said, in: answering, waiting: []) == .known)

        let effects = try answering.saw(update(.responseRecorded(content: AgentReply(text: "Paris."), at: at), of: "t1"))
        #expect(effects.first == .tell(.replied(Reply(text: "Paris.", rounds: Rounds(id), at: at))))
        // Answered, and idle, it goes on hearing; finished once they've said all they will.
        #expect(try answering.saw(update(.idle(at: at), of: "t1")).isEmpty)
        #expect(answering.heardAll() == [.finish])
    }

    /// What's said aloud while the agent answers joins its turn, whole as it's taken: the turn
    /// promised for it never opens, and one reply answers both.
    @Test
    func whatsHeardWhileAnsweringJoinsTheTurn() throws {
        var answering = Answering(hearing: .ann, kind: .spoken)
        let (first, more) = (Round.ID(), Round.ID())
        _ = try answering.saw(heard("Plan dinner", as: first, in: "t1"))
        _ = try answering.saw(started("t1"))

        let joined = try answering.saw(heard("and wine", as: more, in: "t1"))
        let wine = Round(
            id: more, opening: .said(Round.Message(id: more.rawValue, text: "and wine", at: at, kind: .spoken)),
            behalf: .ann)
        #expect(joined == [.tell(.heard(wine))])
        #expect(try answering.saw(update(.idle(at: at), of: "t2")).isEmpty)

        let effects = try answering.saw(
            update(.responseRecorded(content: AgentReply(text: "Pasta, and a red."), at: at), of: "t1"))
        #expect(effects.first == .tell(.replied(Reply(text: "Pasta, and a red.", rounds: Rounds(first, [more]), at: at))))
    }

    /// What's spoken is answered aloud by a bot with a model that talks, however it came: as the
    /// words heard, or as the voice itself. What's written is answered in text, and so is anything
    /// by a bot with none.
    @Test
    func whatsSpokenIsAnsweredAloudByABotThatTalks() {
        #expect(Answering.asking(.spoken, talks: true) == .aloud)
        #expect(Answering.asking(.spoken, talks: false) == .text)
        #expect(Answering.asking(.written, talks: true) == .text)
        #expect(Answering.asking(.written, talks: false) == .text)
        // Spoken words, sent as text, open answering that's spoken.
        let words = Round(
            opening: .said(Round.Message(text: "plan dinner", at: at, kind: .spoken)), behalf: .ann)
        #expect(Answering(words).kind == .spoken)
        #expect(Answering(said("plan dinner")).kind == .written)
    }

    /// What it's given in bytes that can't be made out is told in its room, once: nothing was said
    /// to answer.
    @Test
    func whatCantBeMadeOutIsTold() throws {
        var answering = Answering(hearing: .ann, kind: .spoken)
        let failed = try answering.saw(update(.runFailed(error: .modelUnavailable, at: at), of: "t1"))
        guard failed.count == 1, case .tell(.notice(let words)) = failed[0] else {
            Issue.record("It told \(failed)")
            return
        }
        #expect(words.hasPrefix("Couldn't make it out"))
        #expect(try answering.saw(update(.runFailed(error: .modelUnavailable, at: at), of: "t2")).isEmpty)
        #expect(try answering.saw(update(.idle(at: at), of: "t1")) == [.finish])
    }

    /// A round goes with what's being answered when it's for the same party, after it when it's
    /// for someone else, and nowhere when it's there already.
    @Test
    func aRoundJoinsWhatsAnsweredForTheSameParty() {
        let first = said("plan dinner")
        var answering = Answering(first)
        #expect(Answering.place(first, in: nil, waiting: []) == .starts)
        #expect(Answering.place(first, in: answering, waiting: []) == .known)

        let more = said("and wine")
        #expect(Answering.place(more, in: answering, waiting: []) == .joins)
        answering.join(more)
        #expect(Answering.place(more, in: answering, waiting: []) == .known)

        let bobs = said("what about me?", by: .bob)
        #expect(Answering.place(bobs, in: answering, waiting: []) == .waits)
        // Something of theirs made another way, spoken while what's written is answered, waits too:
        // it's answered its own way, aloud when the bot can talk.
        let spoken = Round(
            opening: .said(Round.Message(text: "and say it", at: Date(timeIntervalSince1970: 2), kind: .spoken)),
            behalf: .ann)
        #expect(Answering.place(spoken, in: answering, waiting: []) == .waits)
        #expect(Answering.place(bobs, in: answering, waiting: [bobs]) == .known)
    }

    /// An admin's answer never joins what's being answered, even for the same party: what it allows
    /// is in the scope of work that starts after it, so it waits and starts its own.
    @Test
    func anAdminsAnswerStartsWorkOfItsOwn() {
        let request = Request.Asked(
            id: Request.ID(UUID()),
            actions: [
                Action(
                    NetworkEffect(
                        host: "example.com", operation: "get",
                        request: NetworkRequest(url: "https://example.com/forecast")))
            ],
            by: .ann)
        let allowed = Round(opening: .answered(request, .once), behalf: .ann)
        #expect(Answering.place(allowed, in: Answering(said("forecast?")), waiting: []) == .waits)
        #expect(Answering.place(allowed, in: nil, waiting: []) == .starts)
    }

    /// What's said while the agent answers joins its turn, and the one reply answers all of it: it
    /// names every round, they're kept as answered once its room is told, and each message is its
    /// author's to remember. Idle after it with nothing open, the bot is finished.
    @Test
    func oneReplyAnswersEveryRoundOfItsTurn() throws {
        let first = said("plan dinner")
        let more = said("and wine")
        var answering = Answering(first)
        answering.join(more)

        // Started was shown as the first was taken; what joins the turn shows nothing of its own.
        #expect(try answering.saw(received(first, in: "t1")).isEmpty)
        #expect(try answering.saw(received(more, in: "t1")).isEmpty)

        let effects = try answering.saw(
            update(.responseRecorded(content: AgentReply(text: "Pasta, and a red."), at: at), of: "t1"))
        let rounds = Rounds(first.id, [more.id])
        let (dinner, wine) = (try #require(message(of: first)), try #require(message(of: more)))
        #expect(
            effects == [
                .tell(.replied(Reply(text: "Pasta, and a red.", rounds: rounds, at: at))), .answered(rounds),
                .remember(dinner, by: .ann, answered: "Pasta, and a red."),
                .remember(wine, by: .ann, answered: "Pasta, and a red."),
                .name(after: dinner, answered: "Pasta, and a red."),
            ])
        #expect(answering.open.isEmpty)
        #expect(try answering.saw(update(.runCompleted(at: at), of: "t1")).isEmpty)
        #expect(try answering.saw(update(.idle(at: at), of: "t1")) == [.finish])
    }

    /// What's said once a turn has its answer opens the agent's next turn, which shows it started;
    /// the bot isn't finished while it's open.
    @Test
    func whatComesAfterAnAnswerIsTheNextTurn() throws {
        let first = said("plan dinner")
        var answering = Answering(first)
        _ = try answering.saw(received(first, in: "t1"))
        _ = try answering.saw(update(.responseRecorded(content: AgentReply(text: "Pasta."), at: at), of: "t1"))

        let next = said("thanks, and dessert?")
        answering.join(next)
        #expect(try answering.saw(update(.idle(at: at), of: "t1")).isEmpty)
        #expect(try answering.saw(received(next, in: "t2")) == [.tell(.started(next.id))])
        #expect(answering.beat == .progress(next.id, .stillAnswering(.thinking)))
    }

    /// A turn that fails ends its rounds with no reply; one that was stopped says so. Rounds the
    /// agent never took end with how the answering ended.
    @Test
    func aFailedTurnEndsItsRoundsWithNoReply() throws {
        let first = said("plan dinner")
        let more = said("and wine")
        var answering = Answering(first)
        answering.join(more)
        _ = try answering.saw(received(first, in: "t1"))

        let effects = try answering.saw(update(.runFailed(error: .cancelled, at: at), of: "t1"))
        let ended = Rounds(first.id)
        #expect(effects == [.tell(.failed(Failure(reason: .stopped, rounds: ended, at: at))), .answered(ended)])
        // The same end told again changes nothing.
        #expect(try answering.saw(update(.runFailed(error: .cancelled, at: at), of: "t1")).isEmpty)

        // What it never took is still open, and ends with the answering.
        #expect(answering.open == [more])
        #expect(
            answering.ending(with: .model("no model"), at: at)
                == Failure(reason: .model("no model"), rounds: Rounds(more.id), at: at))
    }

    /// A reply that says nothing isn't one: its rounds end with no reply.
    @Test
    func anEmptyReplyIsNoReply() throws {
        let first = said("plan dinner")
        var answering = Answering(first)
        _ = try answering.saw(received(first, in: "t1"))
        let effects = try answering.saw(update(.responseRecorded(content: AgentReply(text: "  "), at: at), of: "t1"))
        guard case .tell(.failed(let failed))? = effects.first, case .model = failed.reason else {
            Issue.record("expected the rounds to fail, got \(effects)")
            return
        }
        #expect(effects.last == .answered(Rounds(first.id)))
    }

    /// What the agent does on the way is shown under its turn's first round: a tool it calls, and
    /// its phase once, as it changes. Before the agent says what a turn answers, nothing is shown.
    @Test
    func whatTheAgentDoesIsShownUnderItsFirstRound() throws {
        let first = said("weather?")
        var answering = Answering(first)
        let call = ToolCall(id: "c1", name: "weather", arguments: GeneratedContent(properties: [:]))
        #expect(try answering.saw(update(.toolRequested(toolCall: call, at: at), of: "t1")).isEmpty)

        _ = try answering.saw(received(first, in: "t1"))
        let shown = try answering.saw(update(.toolRequested(toolCall: call, at: at), of: "t1"))
        #expect(shown.count == 2)
        #expect(shown.first == .tell(.progress(first.id, .status("Using weather…"))))
        // Thinking is what it starts as: saying so again shows nothing.
        #expect(try answering.saw(update(.reasoning(GeneratedContent("hm"), at: at), of: "t1")).isEmpty)
    }
}

/// What a bot keeps: where it is, and what it owes.
struct BotFactsTests {
    private func said(_ text: String) -> Round {
        Round(opening: .said(Round.Message(text: text, at: Date(timeIntervalSince1970: 1))), behalf: .ann)
    }

    /// A round it's given is owed until it's answered, in the order given; given again, or
    /// answered again, nothing new is kept. Brought back, what it owes is what it goes on with.
    @Test
    func aRoundIsOwedUntilItsAnswered() {
        var state = BotState()
        let (dinner, wine) = (said("plan dinner"), said("and wine"))
        for fact in state.given(dinner) + state.given(wine) { state.apply(fact) }
        #expect(state.owed == [dinner, wine])
        #expect(state.given(dinner).isEmpty)

        let answered = state.answering(Rounds(dinner.id))
        #expect(answered == [.answered(Rounds(dinner.id))])
        state = state.applying(answered)
        #expect(state.owed == [wine])
        #expect(state.answering(Rounds(dinner.id)).isEmpty)

        // One reply for several rounds ends them all.
        state = state.applying(state.given(dinner))
        #expect(state.applying([.answered(Rounds(wine.id, [dinner.id]))]).owed.isEmpty)
    }

    /// Its room emptied, or left, it owes nothing.
    @Test
    func anEmptiedRoomLeavesNothingOwed() {
        let state = BotState().applying([.given(said("plan dinner"))])
        #expect(state.applying([.emptied]).owed.isEmpty)
        #expect(state.applying([.left]).owed.isEmpty)
    }
}
