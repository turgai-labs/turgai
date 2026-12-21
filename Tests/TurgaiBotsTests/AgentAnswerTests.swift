import AnyLanguageModel
import Hail
import Testing
import TurgaiCalls

@testable import TurgaiBots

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

    /// A reply set aside is taken back: what was shown of it goes, rather than staying while the
    /// turn works on.
    @Test
    func aDiscardedReplyIsWithdrawn() throws {
        let update = AgentRunUpdate<AgentReply>(
            turn: Hail.TurnID("agent-turn"), event: .modelOutputDiscarded(at: Date(timeIntervalSince1970: 1)))
        let events = try HailRunMapper.map(update)
        guard events.count == 1, case .replyWithdrawn = events[0] else {
            Issue.record("Expected the reply withdrawn, got \(events)")
            return
        }
    }
}
