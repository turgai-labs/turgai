import AnyLanguageModel
import DistributedCluster
import Hail
import HailCore
import TurgaiCalls
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Shared host-side implementation for user-tool `think` stages. The script
/// workflow never receives the actor or its capability; it only receives the
/// resulting text value.
enum UserAgentRunner {
    static func run(
        instruction: String,
        toolName: String,
        actorSystem: ClusterSystem,
        sourceAgentID: AgentID
    ) async throws -> String {
        let agent = try await ToolRun(toolName, calledBy: sourceAgentID.role).agent(on: actorSystem)
        return try await agent.respond(to: instruction)
    }
}

extension Role {
    /// What Hail calls the agent a user's tool thinks with, for one run: with no hyphen, since Hail
    /// reads an agent's role up to its id's first hyphen.
    public static let toolRun = Role("toolrun")
}

/// One run of a user's tool, called by a bot in the space the call's work is in: an agent of its
/// own thinks for it, with a history of its own for the run.
public struct ToolRun {
    let tool: String
    let caller: Role
    let run = UUID()

    init(_ tool: String, calledBy caller: Role) {
        self.tool = tool
        self.caller = caller
    }

    /// The space and the calling bot of the tool's run `agentID` is: none for another agent.
    public static func read(_ agentID: AgentID) -> (space: SpaceID, caller: Role)? {
        let parts = agentID.contextID.rawValue.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 5, parts[0] == "tool", let space = UUID(uuidString: String(parts[1])), !parts[2].isEmpty
        else { return nil }
        return (SpaceID(rawValue: space), Role(String(parts[2])))
    }

    /// The run's agent: one of its space's own, `/space/S/run/R/agent/toolrun`. Hail knows it by
    /// its context, `tool/S/caller/R/tool`, which is how the node reads which bot it thinks as.
    func agent(on actorSystem: ClusterSystem) async throws -> Agent {
        guard let space = CallChain.current?.scope.space else { throw ToolRunInNoSpace(tool: tool) }
        let agentID = AgentID(
            role: .toolRun,
            contextID: AgentContextID(
                "tool/\(space.name)/\(caller.rawValue)/\(run.uuidString)/\(tool)"))
        return try await actorSystem.virtualActors.getActor(
            identifiedBy: VirtualActorID("agent", Role.toolRun.rawValue, in: .owned(by: space, "run", run.uuidString)),
            dependency: agentID)
    }
}

/// A user's tool was run by work in no space.
struct ToolRunInNoSpace: Error, CustomStringConvertible {
    let tool: String

    var description: String { "The tool \(tool) ran on behalf of no one in a space." }
}
