import AnyLanguageModel
import DistributedCluster
import Hail
import TurgaiCalls
import TurgaiConversations
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What a conversation's agent replies with.
@Generable
public struct AgentReply: Codable, Sendable {
    /// What the assistant says back.
    public let text: String
}

extension AgentReply.PartiallyGenerated: Codable {}

public struct HailResponse: Hashable, Sendable {
    public let reply: ConversationReply
    /// The agent's turn that made it.
    public let agentTurn: AgentTurnID

    public var content: String {
        reply.text
    }

    /// The agent's reply, from its turn `agentTurn`, which says something: an empty one is an error.
    public init(_ reply: AgentReply, of agentTurn: AgentTurnID) throws(HailAdapterError) {
        guard let reply = ConversationReply(reply.text) else {
            throw .emptyResponse
        }
        self.reply = reply
        self.agentTurn = agentTurn
    }

    public init(reply: ConversationReply, agentTurn: AgentTurnID) {
        self.reply = reply
        self.agentTurn = agentTurn
    }
}

extension AgentTurnID {
    /// The agent's turn `turn`, as Turgai keeps it.
    public init(_ turn: Hail.TurnID) {
        self.init(rawValue: turn.rawValue)
    }
}

/// The only Hail input used by the conversation adapter, without Telegram (or any
/// other channel) types. What the agent reads is what was said, and its
/// attachments: where things are now is reached through its tools.
struct HailConversationInput: ConvertibleToGeneratedContent, Codable, Sendable {
    let content: String

    init(message: InboundMessage) {
        let attachmentLines = message.attachments.map { attachment in
            var details = "- kind: \(attachment.kind.rawValue)\n  attachment_id: \(attachment.id.rawValue)"
            if let filename = attachment.filename {
                details += "\n  filename: \(filename)"
            }
            if let mimeType = attachment.mimeType {
                details += "\n  mime_type: \(mimeType)"
            }
            return details
        }

        switch (attachmentLines.isEmpty, message.text.isEmpty) {
        case (true, _):
            self.content = message.text
        case (false, true):
            self.content = "Attachments:\n" + attachmentLines.joined(separator: "\n")
        case (false, false):
            self.content =
                message.text
                + "\n\nAttachments:\n"
                + attachmentLines.joined(separator: "\n")
        }
    }

    var generatedContent: GeneratedContent { GeneratedContent(content) }
}

/// What an agent does in a turn, translated into values that can be consumed by the application
/// layer. Hail's own run events stay inside this target.
public enum HailModelEvent: Sendable {
    /// The agent opened its turn `agentTurn` for the call.
    case started(AgentTurnID)
    case status(String)
    /// The reply so far, whole: it replaces what was shown before.
    case reply(String)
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
    private static func text(_ content: GeneratedContent) -> String {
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
    public static func map(_ update: AgentRunUpdate<AgentReply>) throws -> [HailModelEvent] {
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
            reply.text.map { [.reply($0)] } ?? []
        case .toolRequested(let call, let at):
            [.toolCalled(name: call.name, arguments: call.arguments.jsonString, at: at)]
        case .toolCompleted(let result, let at):
            [
                .toolFinished(
                    name: result.name, output: result.output.textRepresentation,
                    failure: result.failureKind.map(failure), at: at)
            ] + (try needed(by: result))
        case .received, .modelOutputGenerated, .responseRecorded:
            []
        }
    }
}

public enum HailAdapterError: Error, Hashable, Sendable {
    case emptyResponse
}

extension Agent {
    /// Its answer to `request`: what it does meanwhile reaches `events`, as it does it.
    public nonisolated func answer(
        _ request: ConversationTurnRequest, events: @escaping @Sendable (HailModelEvent) async -> Void
    ) async throws -> HailResponse {
        // Attachments stay ids, got when the model asks for one. What the agent does comes back
        // through the turn's own call, the reply so far among it.
        let stream = AgentStream<AgentReply>(actorSystem: actorSystem)
        let following = Task<(AgentReply, AgentTurnID)?, Never> {
            var reply: (AgentReply, AgentTurnID)?
            for await update in stream.updates {
                if case .responseRecorded(let content, _) = update.event {
                    reply = (content, AgentTurnID(update.turn))
                }
                do {
                    for event in try HailRunMapper.map(update) { await events(event) }
                } catch {
                    // The turn goes on; what it needed can't be asked for.
                    actorSystem.log.error("A turn's refused request couldn't be read", metadata: ["error": "\(error)"])
                }
            }
            return reply
        }
        do {
            try await stream.send(HailConversationInput(message: request.message), to: self)
        } catch {
            stream.finish()
            _ = await following.value
            throw error
        }
        stream.finish()
        guard let (reply, agentTurn) = await following.value else { throw HailAdapterError.emptyResponse }
        return try HailResponse(reply, of: agentTurn)
    }
}
