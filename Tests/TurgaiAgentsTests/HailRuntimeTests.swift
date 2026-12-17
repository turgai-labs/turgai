import Hail
import Testing
import TurgaiAgents

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

struct HailRuntimeTests {
    @Test
    func runtimeInstallsContextCompactor() async throws {
        let configuration = HailRuntimeConfiguration()
        let plugin = try configuration.makeAgentRuntimePlugin(
            workspaceRoot: "/tmp/turgai-test-workspace",
            spawnConfigProvider: { AgentSpawnConfig(agentID: $0) },
            modelSelectionProvider: { _, _ in
                NonEmpty<[Model]>(Model(id: try AgentModel("ollama/test"), abilities: [.text]))
            },
            authority: { _ in FullAuthority() },
            naming: .byItsAgentID
        )

        guard let compactor = await plugin.contextCompactor as? SlidingWindowCompactor else {
            Issue.record("Expected the runtime to install a sliding-window context compactor")
            return
        }

        _ = compactor
    }
}
