import Hail
import Testing
import TurgaiBots
import TurgaiCalls
import TurgaiConversations

@testable import TurgaiSpaces

/// How a space names its bots' agents: by the bot's role, with the conversation as its context.
struct BotNamingTests {
    @Test
    func stableAgentIdentityUsesConversationAddress() {
        let conversationID = ConversationID(
            channel: ChannelID("telegram"),
            externalAddress: ExternalConversationAddress("chat-42")
        )
        let space = SpaceAddress("family")
        let bot = Role("helper")
        let agentID = ConversationBot.agentID(of: bot, in: conversationID, of: space)

        #expect(agentID.role == bot)
        #expect(agentID.contextID.rawValue == "\(space.name)/telegram:chat-42")
        #expect(ConversationBot.place(ofAgent: agentID)?.space == space)
        #expect(ConversationBot.place(ofAgent: agentID)?.conversation == conversationID)
    }
}
