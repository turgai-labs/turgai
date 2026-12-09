import AnyLanguageModel
import Hail
import Testing

@testable import TurgaiBots
@testable import TurgaiConversations

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What the agent did in a conversation's turns, read from the agent's journal.
struct ConversationTurnsTests {
    private func input(_ text: String, in round: RoundID? = nil, at seconds: TimeInterval) -> AgentHistory.Input {
        AgentHistory.Input(
            id: round.map { InputID(rawValue: $0.rawValue.uuidString) }, content: GeneratedContent(text),
            at: Date(timeIntervalSince1970: seconds))
    }

    private func reply(_ text: String, at seconds: TimeInterval) -> AgentEvent {
        .history(
            .replied(AgentHistory.Reply(content: GeneratedContent(text), at: Date(timeIntervalSince1970: seconds))))
    }

    /// Each turn a round opened comes back under the round's id, as the agent was given it, with
    /// its steps, even one a compaction folded away; a round answered again after a restart has its
    /// last answer, and a turn no round opened isn't one of the conversation's.
    @Test
    func turnsComeBackUnderTheirRoundsIds() throws {
        let call = ToolCall(id: "call-1", name: "weather", arguments: GeneratedContent(properties: [:]))
        let result = ToolResult(toolCallID: "call-1", name: "weather", output: .text("fog"))
        let first = RoundID()
        let second = RoundID()
        let events: [AgentEvent] = [
            .history(.received(input("weather?", in: first, at: 1), turn: Hail.TurnID("a1"))),
            .history(.called(call, at: Date(timeIntervalSince1970: 2))),
            .history(.resulted(result, at: Date(timeIntervalSince1970: 3))),
            reply("Foggy.", at: 4),
            .history(.received(input("thanks", in: second, at: 5), turn: Hail.TurnID("a2"))),
            .history(.interrupted(at: Date(timeIntervalSince1970: 6))),
            .history(.received(input("thanks", in: second, at: 7), turn: Hail.TurnID("a3"))),
            reply("Anytime.", at: 8),
            .history(.received(input("someone else's", at: 9), turn: Hail.TurnID("a4"))),
            reply("Not the conversation's.", at: 10),
            .history(
                .compacted(
                    .init(context: GeneratedContent("s"), report: GeneratedContent("s")),
                    through: .after(Hail.TurnID("a1")),
                    kept: .all)),
        ]

        let turns = ConversationTurns.turns(from: try AgentHistory(journal: events))

        #expect(turns.map(\.id) == [first, second])
        #expect(turns.first?.message == "weather?")
        #expect(turns.first?.steps.count == 2)
        #expect(turns.first?.outcome == .replied("Foggy.", at: Date(timeIntervalSince1970: 4)))
        #expect(turns.last?.outcome == .replied("Anytime.", at: Date(timeIntervalSince1970: 8)))
    }
}
