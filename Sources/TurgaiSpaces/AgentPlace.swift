import AttributedCalls
import Hail
public import TurgaiCalls
public import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Where one of a space's agents is: a bot answering in a conversation, a bot asked as an object,
/// or a user's tool's run. It's the one place an agent's two names meet: the id it's asked for by,
/// a path under its space, as everything in a space has; and what Hail calls it, its role and its
/// context. Each is worked out from the other, so whoever refers to an agent, by either, reaches
/// the one actor, and which agent an actor is, its id alone says.
public enum AgentPlace: Hashable, Sendable {
    /// The bot `role` answering in a conversation: `/space/S/conversation/C/agent/R`.
    case answering(Role, in: ConversationAddress)
    /// The bot `role` of a space, asked as an object there: `/space/S/bot/R`.
    case asked(Role, in: SpaceAddress)
    /// The run `run` of a user's tool `tool`, thinking as the bot `caller` that called it:
    /// `/space/S/run/R/caller/B/tool/T`.
    case toolRun(tool: String, caller: Role, run: String, in: SpaceAddress)

    /// The id it's asked for by.
    public var id: VirtualActorID {
        switch self {
        case .answering(let role, let conversation): VirtualActorID("agent", role.rawValue, in: conversation.id)
        case .asked(let role, let space): .owned(by: space, "bot", role.rawValue)
        case .toolRun(let tool, let caller, let run, let space):
            VirtualActorID(
                (space.id.steps ?? []) + [.init("run", run), .init("caller", caller.rawValue), .init("tool", tool)])
        }
    }

    /// What Hail calls it.
    public var agentID: AgentID {
        switch self {
        case .answering(let role, let conversation):
            AgentID(role: role, contextID: AgentContextID(conversation.description))
        case .asked(let role, let space):
            AgentID(role: role, contextID: AgentContextID("asked/\(space.name)/\(role.rawValue)"))
        case .toolRun(let tool, let caller, let run, let space):
            AgentID(role: .toolRun, contextID: AgentContextID("tool/\(space.name)/\(caller.rawValue)/\(run)/\(tool)"))
        }
    }

    /// The agent the actor asked for by `id` is: none for an id that's none of a space's agents.
    public init?(_ id: VirtualActorID) {
        guard let steps = id.steps, let space = SpaceAddress(VirtualActorID([steps[0]])) else { return nil }
        let rest = Array(steps.dropFirst())
        switch (rest.map(\.kind), rest.map(\.name)) {
        case (["bot"], let names):
            self = .asked(Role(names[0]), in: space)
        case (["conversation", "agent"], let names):
            self = .answering(Role(names[1]), in: ConversationAddress(names[0], in: space))
        case (["run", "caller", "tool"], let names):
            self = .toolRun(tool: names[2], caller: Role(names[1]), run: names[0], in: space)
        default:
            return nil
        }
    }

    /// The agent Hail calls `agentID`: none for one that's none of a space's.
    public init?(_ agentID: AgentID) {
        let parts = agentID.contextID.rawValue.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 3, parts[0] == "asked", parts[2] == agentID.role.rawValue {
            self = .asked(agentID.role, in: SpaceAddress(parts[1]))
        } else if parts.count == 5, parts[0] == "tool", agentID.role == .toolRun {
            self = .toolRun(tool: parts[4], caller: Role(parts[2]), run: parts[3], in: SpaceAddress(parts[1]))
        } else if parts.count >= 2, UUID(uuidString: parts[0]) != nil {
            // A conversation's name may hold a slash: all after the space is its name.
            self = .answering(
                agentID.role, in: ConversationAddress(parts.dropFirst().joined(separator: "/"), in: SpaceAddress(parts[0])))
        } else {
            return nil
        }
    }

    /// How Turgai names its agents among its actors: a space's by its place there; any other, as
    /// Hail's own are, by its agent id as written.
    public static let naming = AgentNaming(
        id: { AgentPlace($0)?.id ?? VirtualActorID(rawValue: $0.rawValue) },
        agentID: { AgentPlace($0)?.agentID ?? AgentID(rawValue: $0.rawValue) })
}
