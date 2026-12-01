import DistributedCluster
import Hail
import TurgaiCalls
import TurgaiPeople
import TurgaiSpaces

extension TurgaiRouteDependencies {
    /// What each running agent of `space`'s bots is doing, asked on behalf of `viewer`, as the space
    /// says: none when they're not in it.
    func runtimeSnapshots(of space: TurgaiSpaces.SpaceID, for viewer: TurgaiPeople.UserID) async
        -> [TurgaiAgentRuntimeSnapshot]
    {
        do {
            return try await Space.identified(by: space, on: system).runningAgents(for: viewer).map { agent in
                TurgaiAgentRuntimeSnapshot(
                    profileID: agent.bot.description,
                    contextID: agent.context,
                    phase: agent.state,
                    currentTool: nil,
                    contextUsedTokens: agent.contextUsedTokens,
                    contextLimitTokens: agent.contextLimitTokens,
                    historyTurnCount: agent.historyTurnCount,
                    totalTokens: agent.totalTokens)
            }
        } catch {
            system.log.warning("Agents not listed", metadata: ["space": "\(space)", "error": "\(error)"])
            return []
        }
    }
}
