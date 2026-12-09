import Testing

@testable import TurgaiConversations

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

struct ConversationTests {
    private let conversationID = ConversationID(
        channel: ChannelID("test"),
        externalAddress: ExternalConversationAddress("chat")
    )
    /// The bot that answers in these turns.
    private let answering = BotID.bot()

    /// A noted message keeps its mark until it's taken off: one a restart leaves is still known, to
    /// take off with the next message.
    @Test
    func aNotedMessageIsKeptUntilItsMarkIsTakenOff() {
        var record = ConversationState(conversationID: conversationID)
        let noted = NotedMessage(id: MessageID(), channelID: ChannelMessageID(rawValue: "123"))
        record.apply(.noted(noted))
        #expect(record.noted == noted)
        record.apply(.unnoted)
        #expect(record.noted == nil)
    }

    /// Only its people add someone: a person, or a bot while it has none; never a guest, either
    /// way. Adding someone in it already changes nothing.
    @Test
    func onlyItsPeopleAddSomeone() throws {
        var record = ConversationState(conversationID: conversationID)
        for event in try record.starting(with: BotID.bot(), by: .ann) {
            record.apply(event)
        }
        #expect(throws: ConversationRefusal.notInIt) { try record.adding(.person(.cat), by: .bob) }
        #expect(throws: ConversationRefusal.guestsStayOut) { try record.adding(.person(.guest()), by: .ann) }
        #expect(throws: ConversationRefusal.oneBotForNow) { try record.adding(.bot(BotID.bot()), by: .ann) }

        for event in try record.adding(.person(.bob), by: .ann) { record.apply(event) }
        #expect(record.people == [.ann, .bob])
        #expect(try record.adding(.person(.bob), by: .ann).isEmpty)
    }

    /// What's said to its bots has no answer until one replies, or its round ends with none: it's
    /// kept in the order it was said, for a bot that joins again. What's said to someone else never
    /// waits, and a reset, or its bot leaving, leaves nothing waiting.
    @Test
    func whatsSaidToItsBotsWaitsUntilItsAnswered() throws {
        var record = ConversationState(conversationID: conversationID)
        let bot = BotID.bot()
        for event in try record.starting(with: bot, by: .ann) { record.apply(event) }
        func say(_ text: String, in round: RoundID?) -> InboundMessage {
            let message = InboundMessage(
                conversationID: conversationID, participantID: ParticipantID("ann"), person: .ann, text: text,
                receivedAt: Date(timeIntervalSince1970: 1))
            for event in record.saying(message, answeredIn: round) { record.apply(event) }
            return message
        }
        let (first, second, third) = (RoundID(), RoundID(), RoundID())
        let dinner = say("plan dinner", in: first)
        let wine = say("and wine", in: second)
        _ = say("thanks, Bob", in: nil)
        #expect(record.unanswered == [UnansweredRound(id: first, message: dinner), UnansweredRound(id: second, message: wine)])

        let reply = BotReply(turnID: first, bot: bot, reply: ConversationReply("pasta")!, at: Date(timeIntervalSince1970: 2))
        for event in record.replying(reply) { record.apply(event) }
        #expect(record.unanswered.map(\.id) == [second])
        // The same reply again changes nothing.
        #expect(record.replying(reply).isEmpty)

        let failed = BotFailure(
            turnID: second, bot: bot, failure: ConversationFailure(kind: .model, message: "no model"),
            at: Date(timeIntervalSince1970: 3))
        for event in record.failing(failed) { record.apply(event) }
        #expect(record.unanswered.isEmpty)

        _ = say("dessert?", in: third)
        record.apply(.reset)
        #expect(record.unanswered.isEmpty)
        _ = say("dessert, then", in: RoundID())
        record.apply(.left(.bot(bot)))
        #expect(record.unanswered.isEmpty)
    }

    /// What's said is kept with who said it: the person who wrote it, and the bot that replied.
    @Test
    func historyKeepsWhoSaidIt() throws {
        var record = ConversationState(conversationID: conversationID)
        let bot = BotID.bot()
        for event in try record.starting(with: bot, by: .ann) { record.apply(event) }
        let turnID = RoundID()
        let asked = InboundMessage(
            conversationID: conversationID, participantID: ParticipantID("ann"), person: .ann, text: "plan dinner",
            receivedAt: Date(timeIntervalSince1970: 1))
        for event in record.saying(asked, answeredIn: turnID) { record.apply(event) }
        let reply = BotReply(
            turnID: turnID, bot: bot, reply: ConversationReply("pasta")!, at: Date(timeIntervalSince1970: 2))
        for event in record.replying(reply) { record.apply(event) }
        #expect(record.history.map(\.author) == [.person(.ann), .bot(bot)])
        #expect(record.pendingReplies == [reply])
        // Said once: a reply said again, or by a bot not in it, changes nothing.
        #expect(record.replying(reply).isEmpty)
        #expect(
            record.replying(
                BotReply(turnID: RoundID(), bot: .bot(), reply: reply.reply, at: reply.at)
            ).isEmpty)
    }

    /// Who a message is said to decides who answers: its agent, when it's said to no one in
    /// particular or to the agent too; no one, when it's said only to people, which is kept once.
    /// Said to someone not in it, it's refused.
    @Test
    func whoAMessageIsSaidToDecidesWhoAnswers() throws {
        var record = ConversationState(conversationID: conversationID)
        let agent = BotID.bot()
        for event in try record.starting(with: agent, by: .ann) { record.apply(event) }
        for event in try record.adding(.person(.bob), by: .ann) { record.apply(event) }
        func said(to people: Set<Participant>) -> InboundMessage {
            InboundMessage(
                conversationID: conversationID, participantID: ParticipantID("ann"), person: .ann, text: "pasta?",
                receivedAt: Date(timeIntervalSince1970: 1), to: people)
        }

        #expect(try record.answers(said(to: [])))
        #expect(try record.answers(said(to: [.bot(agent), .person(.bob)])))
        #expect(try !record.answers(said(to: [.person(.bob)])))
        #expect(throws: ConversationRefusal.addresseeNotInIt) { try record.answers(said(to: [.person(.cat)])) }

        let toBob = said(to: [.person(.bob)])
        for event in record.saying(toBob, answeredIn: nil) { record.apply(event) }
        #expect(record.history.last?.author == .person(.ann))
        #expect(record.history.last?.to == [.person(.bob)])
        #expect(record.saying(toBob, answeredIn: nil).isEmpty)
    }

    /// Why its bots' last turn ended with no reply is kept, until a bot replies again.
    @Test
    func aFailureIsKeptUntilABotReplies() throws {
        var record = ConversationState(conversationID: conversationID)
        let bot = BotID.bot()
        for event in try record.starting(with: bot, by: .ann) { record.apply(event) }
        let failure = ConversationFailure(kind: .model, message: "unavailable")
        for event in record.failing(
            BotFailure(
                turnID: RoundID(), bot: bot, failure: failure, at: Date(timeIntervalSince1970: 1)))
        {
            record.apply(event)
        }
        #expect(record.lastFailure == failure)
        for event in record.replying(
            BotReply(
                turnID: RoundID(), bot: bot, reply: ConversationReply("here")!,
                at: Date(timeIntervalSince1970: 2)))
        {
            record.apply(event)
        }
        #expect(record.lastFailure == nil)
    }
}
