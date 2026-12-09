import Testing
import TurgaiCalls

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

    /// An admin's answer to what its bot asked its space opens a round of its own, under the
    /// request's id, kept as it was answered: the request, the answer and who gave it. With no bot
    /// in it, none opens, and none once the round has its reply.
    @Test
    func anAdminsAnswerOpensARoundForItsBot() throws {
        var record = ConversationState(conversationID: conversationID)
        let bot = BotID.bot()
        let request = AccessRequest(
            id: AccessRequestID(UUID()),
            request: .http(method: "GET", url: "https://example.com/forecast", body: Data()),
            by: .person(UserAddress(Person.ann.id)), place: nil, standing: .waiting)
        #expect(record.answering(request, .once, by: .bob).isEmpty)

        for event in try record.starting(with: bot, by: .ann) { record.apply(event) }
        let round = RoundID(rawValue: request.id.rawValue)
        let opened = record.answering(request, .once, by: .bob)
        #expect(opened == [.answered(request, .once, by: .bob, answeredIn: round)])
        for event in opened { record.apply(event) }

        let reply = BotReply(turnID: round, bot: bot, reply: ConversationReply("Sunny")!, at: Date(timeIntervalSince1970: 2))
        for event in record.replying(reply) { record.apply(event) }
        // The same reply again changes nothing, and neither does the answer told again.
        #expect(record.replying(reply).isEmpty)
        #expect(record.answering(request, .once, by: .bob).isEmpty)
    }

    /// A round is made from the message that opens it: the same message always opens the same
    /// round, and each gives the other; but a round's id is never its message's, since its reply is
    /// known by the round's and must be told from the message.
    @Test
    func aRoundIsMadeFromItsMessageAndIsntItsId() {
        let message = MessageID()
        let round = RoundID(openedBy: message)
        #expect(round == RoundID(openedBy: message))
        #expect(round.rawValue != message.rawValue)
        #expect(MessageID(opening: round) == message)
        #expect(RoundID(openedBy: MessageID()) != round)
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
