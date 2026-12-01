import Hail
import Testing
import TurgaiAgents

@testable import TurgaiConversations
@testable import TurgaiPeople
@testable import TurgaiSpaces

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// An agent's id crosses the cluster as Hail writes it, `<role>-<context>`, and is read back up to
/// its first hyphen: a bot's agent, and a user's tool thinking, are still what they were.
struct AgentRoleTests {
    private func acrossTheWire(_ agent: AgentID) throws -> AgentID {
        try JSONDecoder().decode(AgentID.self, from: JSONEncoder().encode(agent))
    }

    @Test func aBotsAgentIsStillItsBotsAfterCrossing() throws {
        let bot = BotID()
        let agent = AgentID(
            role: Role(bot.role), contextID: AgentContextID("\(UUID().uuidString)/turgai:\(UUID().uuidString)"))
        let crossed = try acrossTheWire(agent)
        #expect(crossed == agent)
        #expect(BotID(role: crossed.role.rawValue) == bot)
        // A bot's id as written isn't its agents' role.
        #expect(BotID(role: bot.description) == nil)
        #expect(BotID(bot.description) == bot)
    }

    @Test func aToolRunIsStillOneAfterCrossing() throws {
        let space = SpaceID()
        let caller = Role(BotID().role)
        let agent = AgentID(
            role: .toolRun,
            contextID: AgentContextID(
                "tool/\(space.rawValue.uuidString)/\(caller.rawValue)/\(UUID().uuidString)/summarize"))
        let crossed = try acrossTheWire(agent)
        #expect(crossed.role == .toolRun)
        #expect(ToolRun.read(crossed)?.space == space)
        #expect(ToolRun.read(crossed)?.caller == caller)
    }
}
