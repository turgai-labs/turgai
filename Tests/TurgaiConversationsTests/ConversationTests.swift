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
    /// Only its people add someone: a person or a bot; never a guest. Adding someone in it already
    /// changes nothing.
    @Test
    func onlyItsPeopleAddSomeone() throws {
        var record = ConversationState(conversationID: conversationID)
        for event in try record.starting(with: BotID.bot(), by: .ann) {
            record.apply(event)
        }
        #expect(throws: ConversationRefusal.notInIt) { try record.adding(.person(.cat), by: .bob) }
        #expect(throws: ConversationRefusal.guestsStayOut) { try record.adding(.person(.guest()), by: .ann) }

        for event in try record.adding(.person(.bob), by: .ann) { record.apply(event) }
        #expect(record.people == [.ann, .bob])
        #expect(try record.adding(.person(.bob), by: .ann).isEmpty)
    }

    /// What's said is kept once, with who said it and whom it names: a person's, and a bot's that
    /// answers it. Said by someone who isn't in it, or naming someone who isn't, it's refused.
    @Test
    func whatsSaidIsKeptOnceWithWhoSaidIt() throws {
        var record = ConversationState(conversationID: conversationID)
        let bot = BotID.bot()
        for event in try record.starting(with: bot, by: .ann) { record.apply(event) }
        for event in try record.adding(.person(.bob), by: .ann) { record.apply(event) }
        func said(by speaker: Participant, _ text: String, to: Set<Participant> = [], replyingTo: [MessageID] = [])
            -> Message
        {
            Message(
                conversationID: conversationID, by: .participant(speaker), text: text,
                at: Date(timeIntervalSince1970: 1), to: to, replyingTo: replyingTo)
        }

        let asked = said(by: .person(.ann), "plan dinner", to: [.person(.bob)])
        for event in try record.saying(asked) { record.apply(event) }
        let reply = said(by: .bot(bot), "pasta", replyingTo: [asked.id])
        for event in try record.saying(reply) { record.apply(event) }
        #expect(record.messages.map(\.by) == [.participant(.person(.ann)), .participant(.bot(bot))])
        #expect(record.messages.first?.to == [.person(.bob)])
        // Said once: the same message again changes nothing.
        #expect(try record.saying(asked).isEmpty)
        #expect(try record.saying(reply).isEmpty)

        #expect(throws: ConversationRefusal.notInIt) { try record.saying(said(by: .person(.cat), "me too")) }
        #expect(throws: ConversationRefusal.addresseeNotInIt) {
            try record.saying(said(by: .person(.ann), "pasta?", to: [.person(.cat)]))
        }
    }

    /// What's been said is read a page at a time: the last messages, then those before the first of
    /// a page, until none was said before; nothing before a message that wasn't said in it.
    @Test
    func whatsSaidIsReadInPagesFromItsEnd() throws {
        var record = ConversationState(conversationID: conversationID)
        for event in try record.starting(with: .bot(), by: .ann) { record.apply(event) }
        let said = (1...5).map { number in
            Message(
                conversationID: conversationID, by: .participant(.person(.ann)), text: "\(number)",
                at: Date(timeIntervalSince1970: Double(number)))
        }
        for message in said {
            for event in try record.saying(message) { record.apply(event) }
        }

        let last = record.page(limit: 2)
        #expect(last.messages.map(\.text) == ["4", "5"])
        #expect(last.hasEarlier)
        let before = record.page(before: last.messages.first?.id, limit: 2)
        #expect(before.messages.map(\.text) == ["2", "3"])
        #expect(before.hasEarlier)
        let first = record.page(before: before.messages.first?.id, limit: 2)
        #expect(first.messages.map(\.text) == ["1"])
        #expect(!first.hasEarlier)
        // All of it, when it's shorter than a page.
        #expect(record.page(limit: 50) == MessagePage(messages: said, hasEarlier: false))
        #expect(record.page(before: MessageID(), limit: 2) == MessagePage(messages: [], hasEarlier: false))
    }
}
