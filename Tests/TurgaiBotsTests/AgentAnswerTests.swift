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

/// What a conversation makes of its agent's run: its reply, its failures in words, and the agent's id.
struct AgentAnswerTests {
    @Test
    func modelTransportFailureHasHumanFacingMessage() {
        let message = ConversationBot.failureWords(
            for: AgentRuntimeError.modelMisbehavior(
                "internal detail"
            )
        )

        #expect(
            message == "The model's answer couldn't be used: internal detail"
        )
    }

    @Test
    func modelUnavailableHasHumanFacingMessage() {
        let message = ConversationBot.failureWords(
            for: AgentRuntimeError.modelUnavailable
        )

        #expect(
            message == "I’m having trouble reaching my main systems right now. Please try again in a moment."
        )
    }

    @Test
    func emptyResponsesCannotCrossTheHailBoundary() {
        #expect(throws: HailAdapterError.emptyResponse) {
            try HailResponse(AgentReply(text: "   "), of: AgentTurnID(rawValue: "agent-turn"))
        }
        #expect(
            ConversationBot.failureWords(for: HailAdapterError.emptyResponse)
                == "I couldn’t produce a reply to that message. Please try again."
        )
    }

    @Test
    func theStartNamesTheAgentsTurn() throws {
        let update = AgentRunUpdate<AgentReply>(
            turn: Hail.TurnID("agent-turn"),
            event: .runStarted(agentID: AgentID(role: Role("turgai"), contextID: AgentContextID("c")), at: Date()))

        guard case .started(let agentTurn)? = try HailRunMapper.map(update).first else {
            Issue.record("Expected the start")
            return
        }
        #expect(agentTurn == AgentTurnID(rawValue: "agent-turn"))
    }

    @Test
    func mapsTheReplySoFarWithoutLeakingHailValues() throws {
        let update = AgentRunUpdate<AgentReply>(
            turn: Hail.TurnID("agent-turn"),
            event: .modelOutputPartialUpdated(
                content: try AgentReply.PartiallyGenerated(try GeneratedContent(json: #"{"text":"hel"}"#)),
                at: Date(timeIntervalSince1970: 1)
            )
        )

        let events = try HailRunMapper.map(update)
        try #require(events.count == 1)
        guard case .reply(let text) = events[0] else {
            Issue.record("Expected the reply so far, got \(events)")
            return
        }
        #expect(text == "hel")
    }

    @Test
    func stableAgentIdentityUsesConversationAddress() {
        let conversationID = ConversationID(
            channel: ChannelID("telegram"),
            externalAddress: ExternalConversationAddress("chat-42")
        )

        let space = SpaceAddress.new()
        let bot = Role.bot()
        let agentID = ConversationBot.agentID(of: bot, in: conversationID, of: space)

        #expect(agentID.role == bot)
        #expect(agentID.contextID.rawValue == "\(space.name)/telegram:chat-42")
        #expect(ConversationBot.place(ofAgent: agentID)?.space == space)
        #expect(ConversationBot.place(ofAgent: agentID)?.conversation == conversationID)
    }
}
