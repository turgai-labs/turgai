import Distributed
import DistributedCluster
import Hail
import TurgaiAgents
import TurgaiBots
import TurgaiCalls
import TurgaiConversations
import TurgaiPeople

/// One of a space's bots' agents, as it's doing now.
public struct BotAgentSnapshot: Codable, Hashable, Sendable {
    public let bot: TurgaiAgents.BotID
    /// What it works for, as Hail knows it: one conversation, or being asked as an object.
    public let context: String
    public let state: AgentRuntimeState
    public let contextUsedTokens: Int?
    public let contextLimitTokens: Int?
    public let historyTurnCount: Int
    public let totalTokens: Int?
}

extension Space {
    /// What each running agent of its bots is doing, as `person`, one of its people, sees it: in
    /// one of its conversations, or asked as an object here. Viewing does nothing: it spends
    /// nothing that's allowed once.
    public distributed func runningAgents(for person: TurgaiPeople.UserID) async throws -> [BotAgentSnapshot] {
        let scope = try scope(of: person)
        let space = try made().id
        let system = actorSystem
        let entries = try await system.agentRuntime.allAgents().filter {
            ConversationBot.place(ofAgent: $0.agentID)?.space == space.address
                || Agent.asked($0.agentID)?.space == space
        }
        return await CallChain.$current.withValue(.start(scope, in: nil)) {
            await withTaskGroup(of: BotAgentSnapshot?.self) { group in
                for entry in entries {
                    // A bot's agents only, each as its bot: not a user's tool thinking.
                    guard let bot = TurgaiAgents.BotID(role: entry.role.rawValue) else { continue }
                    group.addTask {
                        do {
                            let snapshot = try await Self.agent(entry.agentID, of: bot, on: system).contextSnapshot
                            return BotAgentSnapshot(
                                bot: bot, context: snapshot.agentID.contextID.rawValue, state: snapshot.state,
                                contextUsedTokens: snapshot.contextUsage?.usedTokens,
                                contextLimitTokens: snapshot.contextUsage?.limitTokens ?? nil,
                                historyTurnCount: snapshot.historyTurnCount,
                                totalTokens: snapshot.usageSummary.totalTokens)
                        } catch {
                            system.log.warning(
                                "Agent not read", metadata: ["agent": "\(entry.agentID)", "error": "\(error)"])
                            return nil
                        }
                    }
                }
                var snapshots: [BotAgentSnapshot] = []
                for await snapshot in group {
                    if let snapshot { snapshots.append(snapshot) }
                }
                return snapshots.sorted { ($0.bot.description, $0.context) < ($1.bot.description, $1.context) }
            }
        }
    }

    /// The agent `agentID` is, the bot `bot`'s: in one of its conversations, or asked as an object.
    private static func agent(_ agentID: AgentID, of bot: TurgaiAgents.BotID, on system: ClusterSystem) async throws
        -> Agent
    {
        if let place = ConversationBot.place(ofAgent: agentID) {
            return try await ConversationBot.agent(
                of: Role(bot.role), in: place.conversation, of: place.space, on: system)
        }
        guard let asked = Agent.asked(agentID) else { throw NotABotsAgent(agentID: agentID) }
        return try await Agent.asked(asked.role, in: asked.space, on: system)
    }
}

/// An agent that's neither a bot in a conversation nor one asked as an object.
struct NotABotsAgent: Error, CustomStringConvertible {
    let agentID: AgentID

    var description: String { "\(agentID) is no bot's agent here" }
}
