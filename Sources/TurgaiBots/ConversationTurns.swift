import AnyLanguageModel
import Foundation
import Hail
import TurgaiConversations

/// What an agent did in a conversation's turns, as its history has them: every turn, a compaction
/// or not, under the conversation's own ids.
public enum ConversationTurns {
    /// The turns `history` tells that `links` names, each as the conversation's turn it was. One
    /// with no link, as a rerun after a restart leaves, wasn't one of the conversation's turns.
    public static func turns(
        from history: AgentHistory, links: [AgentTurnID: AnswerID]
    ) -> [ConversationRound] {
        let closed = history.closed.compactMap { turn in
            links[AgentTurnID(turn.id)].map { id in
                ConversationRound(
                    id: RoundID(id), message: text(turn.input.content), startedAt: turn.input.at, steps: turn.steps.map(step),
                    outcome: outcome(turn.outcome))
            }
        }
        let open = history.open.flatMap { turn in
            links[AgentTurnID(turn.id)].map { id in
                ConversationRound(
                    id: RoundID(id), message: text(turn.input.content), startedAt: turn.input.at, steps: turn.steps.map(step),
                    outcome: .running)
            }
        }
        return closed + (open.map { [$0] } ?? [])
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
