import AnyLanguageModel
import DistributedCluster
import Hail
import TurgaiCalls
import TurgaiEssentials
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// One of the agent's turns, by the id its own history keeps it under.
public struct AgentTurnID: Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

/// What a conversation's agent replies with.
@Generable
public struct AgentReply: Codable, Sendable {
    /// What the assistant says back.
    public let text: String
}

extension AgentReply.PartiallyGenerated: Codable {}

extension AgentTurnID {
    /// The agent's turn `turn`, as Turgai keeps it.
    public init(_ turn: Hail.TurnID) {
        self.init(rawValue: turn.rawValue)
    }
}

/// What a bot's agent answers with: its text, whole, and as far as it's written.
public protocol BotAnswer: Codable & Sendable & Generable where PartiallyGenerated: Codable & Sendable {
    var text: String { get }
    /// The text of one as far as it's written, `soFar`: none when none of it is yet.
    static func text(of soFar: PartiallyGenerated) -> String?
}

extension AgentReply: BotAnswer {
    public static func text(of soFar: PartiallyGenerated) -> String? { soFar.text }
}

/// Said aloud: its text, written as any is.
extension Spoken: BotAnswer {
    public static func text(of soFar: String) -> String? { soFar }
}

/// What an agent does in a turn, translated into values that can be consumed by the application
/// layer. Hail's own run events stay inside this target.
public enum HailModelEvent: Sendable {
    /// The agent opened its turn `agentTurn` for the call.
    case started(AgentTurnID)
    case status(String)
    /// The reply so far, whole: it replaces what was shown before.
    case reply(String)
    /// The reply so far is taken back, as its turn goes on without it: what was shown of it goes.
    case replyWithdrawn
    case reasoning(String)
    /// A tool the model called, with its arguments as the model wrote them.
    case toolCalled(name: String, arguments: String, at: Date)
    /// A tool call's result; `failure` says why it failed, when it did.
    case toolFinished(name: String, output: String, failure: String?, at: Date)
    /// A call refused exactly this, which the turn's scope didn't allow.
    case needed(ExactRequest)
    case completed
}

public enum HailRunMapper {
    static func text(_ content: GeneratedContent) -> String {
        if case .string(let value) = content.kind {
            return value
        }
        return content.jsonString
    }

    /// Why a tool call failed, in a word.
    public static func failure(_ kind: ToolFailureKind) -> String {
        switch kind {
        case .invalidArguments: "invalidArguments"
        case .rejected: "rejected"
        case .unavailable: "unavailable"
        case .failed: "failed"
        }
    }

    /// The exact request a call's refusal refused, which its scope didn't allow: refused when what
    /// it refused doesn't read as one.
    private static func needed(by result: ToolResult) throws -> [HailModelEvent] {
        // A refusal that says only why refused nothing written down.
        guard case .rejected(let refusal)? = result.failureKind, !refusal.refused.isEmpty else { return [] }
        return [.needed(try ExactRequest(refused: refusal.refused))]
    }

    /// What the agent did in a turn, as the turn's call brought it back: refused when a call's
    /// refusal carries a request that doesn't read.
    public static func map<Answer: BotAnswer>(_ update: AgentRunUpdate<Answer>) throws -> [HailModelEvent] {
        switch update.event {
        case .runStarted:
            [.started(AgentTurnID(update.turn))]
        case .runCompleted, .runFailed:
            [.completed]
        case .status(let message, _):
            [.status(text(message))]
        case .reasoning(let fragment, _):
            [.reasoning(text(fragment))]
        case .modelOutputPartialUpdated(let reply, _):
            Answer.text(of: reply).map { [.reply($0)] } ?? []
        case .toolRequested(let call, let at):
            [.toolCalled(name: call.name, arguments: call.arguments.jsonString, at: at)]
        case .toolCompleted(let result, let at):
            [
                .toolFinished(
                    name: result.name, output: result.output.textRepresentation,
                    failure: result.failureKind.map(failure), at: at)
            ] + (try needed(by: result))
        // A reply set aside, for more that was said or for work it left unfinished, is taken back:
        // the turn may work a while before it replies again, and what was shown of it mustn't stay.
        case .modelOutputDiscarded:
            [.replyWithdrawn]
        // What it was given, its reply and that it's idle again, its bot reads as they are.
        case .received, .modelOutputGenerated, .responseRecorded, .idle:
            []
        // Pieces a model adds to its reply, such as its audio, its bot reads as they are too.
        case .modelOutputAdded:
            []
        }
    }
}

public enum HailAdapterError: Error, Hashable, Sendable {
    case emptyResponse
}

extension ParticipantStatus.Doing {
    /// What a bot's agent is doing, as `activity` says it, in the words a conversation shows: none
    /// for what says nothing of it.
    public init?(_ activity: AgentActivity) {
        switch activity {
        case .turn(.started, _), .turn(.progress(.reasoning), _), .turn(.progress(.toolFinished), _):
            self = .thinking
        case .turn(.progress(.partial), _):
            self = .typing
        case .turn(.progress(.status(let what)), _):
            self = .working(HailRunMapper.text(what))
        case .turn(.progress(.toolCalled(let call)), _):
            self = .working("Using \(call.name)…")
        case .turn(.completed, _):
            self = .idle
        case .turn(.progress(.usage), _), .turn(.progress(.contextUsage), _), .turn(.progress(.compaction), _),
            .status:
            return nil
        }
    }
}
