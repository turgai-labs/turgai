import AnyLanguageModel
import Hail
import Testing
import TurgaiCalls

@testable import TurgaiBots
@testable import TurgaiConversations

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What a bot decides from what its agent does, with no actor and no model: the rounds a reply
/// answers, what's shown meanwhile, and when it's finished.
struct AnsweringTests {
    private let conversation = ConversationID(
        channel: ChannelID("test"), externalAddress: ExternalConversationAddress("chat"))
    private let bot = BotID(rawValue: "helper")
    private let at = Date(timeIntervalSince1970: 10)

    private func said(_ text: String, by person: Person = .ann) -> Round {
        Round(
            id: RoundID(),
            opening: .said(
                InboundMessage(
                    conversationID: conversation, participantID: ParticipantID(person.id), person: person,
                    text: text, receivedAt: Date(timeIntervalSince1970: 1))))
    }

    private func update(_ event: AgentRunEvent<AgentReply>, of turn: String) -> AgentRunUpdate<AgentReply> {
        AgentRunUpdate(turn: Hail.TurnID(turn), event: event)
    }

    /// What the agent says it was given: `round`, in its turn `turn`.
    private func received(_ round: Round, in turn: String) -> AgentRunUpdate<AgentReply> {
        update(
            .received(
                AgentHistory.Input(id: round.input.id, content: round.input.generatedContent, at: at), at: at),
            of: turn)
    }

    private func message(of round: Round) -> InboundMessage? {
        if case .said(let message) = round.opening { message } else { nil }
    }

    /// A round goes with what's being answered when it's for the same person, after it when it's
    /// for someone else, and nowhere when the bot has it already.
    @Test
    func aRoundJoinsWhatsAnsweredForTheSamePerson() {
        let first = said("plan dinner")
        var answering = Answering(first, by: bot, in: conversation)
        #expect(Answering.place(first, in: nil, waiting: []) == .starts)
        #expect(Answering.place(first, in: answering, waiting: []) == .known)

        let more = said("and wine")
        #expect(Answering.place(more, in: answering, waiting: []) == .joins)
        answering.join(more)
        #expect(Answering.place(more, in: answering, waiting: []) == .known)

        let bobs = said("what about me?", by: .bob)
        #expect(Answering.place(bobs, in: answering, waiting: []) == .waits)
        #expect(Answering.place(bobs, in: answering, waiting: [bobs]) == .known)
    }

    /// What's said while the agent answers joins its turn, and the one reply answers all of it: it's
    /// kept under the first round, names the other, and each message is its author's to remember.
    /// Idle after it with nothing open, the bot is finished.
    @Test
    func oneReplyAnswersEveryRoundOfItsTurn() throws {
        let first = said("plan dinner")
        let more = said("and wine")
        var answering = Answering(first, by: bot, in: conversation)
        answering.join(more)

        // Started was shown as the first was taken; what joins the turn shows nothing of its own.
        #expect(try answering.saw(received(first, in: "t1")).isEmpty)
        #expect(try answering.saw(received(more, in: "t1")).isEmpty)

        let effects = try answering.saw(update(.responseRecorded(content: AgentReply(text: "Pasta, and a red."), at: at), of: "t1"))
        let reply = BotReply(
            turnID: first.id, bot: bot, reply: ConversationReply("Pasta, and a red.")!, at: at, also: [more.id])
        let (dinner, wine) = (try #require(message(of: first)), try #require(message(of: more)))
        #expect(
            effects == [
                .tell(.reply(reply)), .remember(dinner, answered: "Pasta, and a red."),
                .remember(wine, answered: "Pasta, and a red."), .name(after: dinner, answered: "Pasta, and a red."),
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
        var answering = Answering(first, by: bot, in: conversation)
        _ = try answering.saw(received(first, in: "t1"))
        _ = try answering.saw(update(.responseRecorded(content: AgentReply(text: "Pasta."), at: at), of: "t1"))

        let next = said("thanks, and dessert?")
        answering.join(next)
        #expect(try answering.saw(update(.idle(at: at), of: "t1")).isEmpty)
        #expect(
            try answering.saw(received(next, in: "t2"))
                == [.tell(.show(.reply(.started(conversationID: conversation, turnID: next.id))))])
        #expect(answering.beat == .keepAlive(conversationID: conversation, turnID: next.id, phase: .thinking))
    }

    /// A turn that fails ends its rounds with no reply, in words for whoever asked; one that was
    /// stopped says so. Rounds the agent never took end with how the answering ended.
    @Test
    func aFailedTurnEndsItsRoundsWithNoReply() throws {
        let first = said("plan dinner")
        let more = said("and wine")
        var answering = Answering(first, by: bot, in: conversation)
        answering.join(more)
        _ = try answering.saw(received(first, in: "t1"))

        let effects = try answering.saw(update(.runFailed(error: .cancelled, at: at), of: "t1"))
        #expect(
            effects == [.tell(.failure(BotFailure(turnID: first.id, bot: bot, failure: Answering.stopped, at: at)))])
        // The same end told again changes nothing.
        #expect(try answering.saw(update(.runFailed(error: .cancelled, at: at), of: "t1")).isEmpty)

        // What it never took is still open, and ends with the answering.
        #expect(answering.open == [more])
        let unavailable = ConversationBot.modelFailure(for: AgentRuntimeError.modelUnavailable)
        #expect(
            answering.ending(with: unavailable, at: at)
                == .failure(BotFailure(turnID: more.id, bot: bot, failure: unavailable, at: at)))
    }

    /// What the agent does on the way is shown under its turn's first round: a tool it calls, and
    /// its phase once, as it changes. Before the agent says what a turn answers, nothing is shown.
    @Test
    func whatTheAgentDoesIsShownUnderItsFirstRound() throws {
        let first = said("weather?")
        var answering = Answering(first, by: bot, in: conversation)
        let call = ToolCall(id: "c1", name: "weather", arguments: GeneratedContent(properties: [:]))
        #expect(try answering.saw(update(.toolRequested(toolCall: call, at: at), of: "t1")).isEmpty)

        _ = try answering.saw(received(first, in: "t1"))
        let shown = try answering.saw(update(.toolRequested(toolCall: call, at: at), of: "t1"))
        #expect(shown.count == 2)
        #expect(
            shown.first
                == .tell(.show(.reply(.status(conversationID: conversation, turnID: first.id, message: "Using weather…")))))
        // Thinking is what it starts as: saying so again shows nothing.
        #expect(try answering.saw(update(.reasoning(GeneratedContent("hm"), at: at), of: "t1")).isEmpty)
    }
}
