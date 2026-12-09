import AnyLanguageModel
import Foundation
import Hail

/// What an agent did in the rounds it was given, as its history has them.
public enum RoundRecords {
    /// The rounds `history` tells: each of the agent's turns that a round opened, under the round's
    /// id, as the agent was given it. A turn no round opened wasn't one of its bot's, and of a round
    /// answered again, as after a restart, the last answer is the one it has.
    public static func records(from history: AgentHistory) -> [RoundRecord] {
        var records: [Round.ID: RoundRecord] = [:]
        var order: [Round.ID] = []
        func keep(_ input: AgentHistory.Input, _ steps: [AgentHistory.Step], _ outcome: RoundRecord.Outcome) {
            guard let round = input.id.flatMap(Round.ID.init) else { return }
            if records[round] == nil { order.append(round) }
            records[round] = RoundRecord(
                id: round, message: text(input.content), startedAt: input.at, steps: steps.map(step), outcome: outcome)
        }
        for turn in history.closed { keep(turn.input, turn.steps, outcome(turn.outcome)) }
        if let turn = history.open { keep(turn.input, turn.steps, .running) }
        return order.compactMap { records[$0] }
    }

    private static func step(_ step: AgentHistory.Step) -> Step {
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
            // More said while the turn ran: shown as what the turn was told, until rounds show it
            // as their own kind of step.
            .noticed(words: text(more.content), at: more.at)
        }
    }

    private static func outcome(_ outcome: AgentHistory.Outcome) -> RoundRecord.Outcome {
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
