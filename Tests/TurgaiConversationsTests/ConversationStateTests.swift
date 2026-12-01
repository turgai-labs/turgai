import Testing
import TurgaiCalls

@testable import TurgaiConversations

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A conversation's own rules, as its state decides them.
struct ConversationStateTests {
    private let conversationID = ConversationID(
        channel: ChannelID("test"),
        externalAddress: ExternalConversationAddress("conversation-1")
    )
    private let person = Person.ann

    /// The only one in a conversation, or someone who may delete any in its space, deletes it; anyone else may only
    /// leave it. Deleted, no one reads it.
    @Test
    func theOnlyOneOrWhoeverMayDeleteAnyDeletesIt() throws {
        let other = Person.bob
        var state = ConversationState(conversationID: conversationID)
        state = state.applying(try state.starting(with: BotID.bot(), by: person))
        #expect(throws: ConversationRefusal.notInIt) { try state.deleting(by: other, mayDeleteAny: true) }

        let alone = state
        #expect(try alone.deleting(by: person, mayDeleteAny: false) == [.deleted(by: person)])

        state = state.applying([.joined(.person(other))])
        #expect(throws: ConversationRefusal.othersAreInIt) { try state.deleting(by: person, mayDeleteAny: false) }
        state = state.applying(try state.deleting(by: other, mayDeleteAny: true))
        #expect(throws: ConversationRefusal.deleted) { try state.reading(by: person) }
        #expect(throws: ConversationRefusal.deleted) { try state.leaving(person) }
    }

    /// What one of its space's objects posts is kept in its history, said by that object, by its
    /// name: no person's and no bot's.
    @Test
    func whatAnObjectPostsIsKept() throws {
        let space = SpaceAddress("family")
        let object = SpaceActor(in: space, SpaceActor.Step("object", "open-meteo"))
        let post = ObjectPost(by: ObjectPoster(object, named: "open-meteo"), text: "Berlin: 4°", at: Date())
        let state = ConversationState(conversationID: conversationID).applying([.posted(post)])
        let kept = try #require(state.history.last)
        #expect(kept.text == "Berlin: 4°")
        #expect(kept.role == .assistant)
        #expect(kept.postedBy == ObjectPoster(object, named: "open-meteo"))
        #expect(kept.author == nil)
    }

    /// What `/link` asks for, however the code is typed.
    @Test
    func participantIdentityIsChannelScoped() {
        let telegram = ParticipantID(channel: ChannelID("telegram"), rawValue: "42")
        let discord = ParticipantID(channel: ChannelID("discord"), rawValue: "42")

        #expect(telegram != discord)
        #expect(telegram.stableKey == "telegram:42")
    }

    @Test
    func conversationIDRoundTripsItsStableKey() {
        let original = ConversationID(
            channel: ChannelID("telegram"),
            externalAddress: ExternalConversationAddress("chat:42")
        )

        #expect(ConversationID(stableKey: original.stableKey) == original)
        #expect(ConversationID(stableKey: "missing-separator") == nil)
    }

    @Test
    func conversationPersistenceIDRoundTripsItsRawValue() {
        let original = ConversationID(
            channel: ChannelID("telegram"),
            externalAddress: ExternalConversationAddress("chat:42")
        )
        let space = SpaceAddress.new()
        let persistenceID = ConversationPersistenceID(space: space, conversationID: original)

        #expect(ConversationPersistenceID(rawValue: persistenceID.rawValue)?.space == space)
        #expect(
            ConversationPersistenceID(rawValue: persistenceID.rawValue)?.conversationID
                == original
        )
        #expect(ConversationPersistenceID(rawValue: "other-journal") == nil)
    }

    @Test
    func itsAgentNamesItOnlyWhileUntitled() {
        let untitled = ConversationState(conversationID: conversationID)
        let dinner = ConversationTitle("Dinner")!
        #expect(untitled.naming(dinner) == [.titled(dinner)])
        let titled = untitled.applying([.titled(ConversationTitle("Plans")!)])
        #expect(titled.naming(dinner).isEmpty)
    }
}
