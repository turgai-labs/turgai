import AnyLanguageModel
import Foundation
import Hail
import TurgaiConversations

/// What an agent did in a conversation's turns, as its history has them: every turn, a compaction
/// or not, under the conversation's own ids.
public enum ConversationTurns {
    /// The rounds `history` tells: each of the agent's turns that a round opened, under the round's
    /// id, as the agent was given it. A turn no round opened wasn't one of the conversation's, and
    /// of a round answered again, as after a restart, the last answer is the one it has.
    public static func turns(from history: AgentHistory) -> [ConversationRound] {
        var rounds: [RoundID: ConversationRound] = [:]
        var order: [RoundID] = []
        func keep(_ id: Hail.TurnID, _ input: AgentHistory.Input, _ steps: [AgentHistory.Step], _ outcome: ConversationRound.Outcome) {
            guard let round = input.id.flatMap(RoundID.init) else { return }
            if rounds[round] == nil { order.append(round) }
            rounds[round] = ConversationRound(
                id: round, message: text(input.content), startedAt: input.at, steps: steps.map(step), outcome: outcome)
        }
        for turn in history.closed { keep(turn.id, turn.input, turn.steps, outcome(turn.outcome)) }
        if let turn = history.open { keep(turn.id, turn.input, turn.steps, .running) }
        return order.compactMap { rounds[$0] }
    }

    private static func step(_ step: AgentHistory.Step) -> ReplyStep {
        switch step {
        case .called(let call, let at):
            .toolCalled(name: call.name, arguments: call.arguments.jsonString, at: at)
        case .resulted(let result, let at):
            .toolFinished(
                name: result.name, output: result.output.textRepresentation,
                failure: result.failureKind.map(HailRunMapper.failure),
                at: at)
        case .noticed(let notice, let at):
            .noticed(words: notice.words, at: at)
        case .said(let more):
            // More said while the turn ran: shown as what the turn was told, until turns show it
            // as their own kind of step.
            .noticed(words: text(more.content), at: more.at)
        }
    }

    private static func outcome(_ outcome: AgentHistory.Outcome) -> ConversationRound.Outcome {
        switch outcome {
        case .replied(let reply): .replied(text(reply.content), at: reply.at)
        case .failed(let failure): .failed(String(describing: failure.error), at: failure.at)
        case .cancelled(let at): .cancelled(at: at)
        case .interrupted(let at): .interrupted(at: at)
        }
    }

    private static func text(_ content: GeneratedContent) -> String {
        if case .string(let value) = content.kind { return value }
        return content.jsonString
    }
}
