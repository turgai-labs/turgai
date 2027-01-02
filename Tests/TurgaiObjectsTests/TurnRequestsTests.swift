import AnyLanguageModel
import DistributedCluster
import DurableWorkflows
import EventSourcing
import Foundation
import Hail
import Testing
import TurgaiAgents
import TurgaiCalls
import TurgaiPeople
import TurgaiSpaces
import VirtualActors

@testable import TurgaiBots
@testable import TurgaiConversations

/// What a bot's turn asks for, which no rule decides: its tool is told at once that whoever decides
/// was asked, and nothing waits; its conversation shows the question; and once it's answered, its
/// space's requests tell the bot, which goes on in a round the answer opens.
struct TurnRequestsTests {
    @Test(.timeLimit(.minutes(1)))
    func aTurnSaysItWaitsAndGoesOnOnceItsAnswered() async throws {
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("turgai-turn-\(UUID())").path
        let agents = try HailRuntimeConfiguration().makeAgentRuntimePlugin(
            workspaceRoot: workspace,
            spawnConfigProvider: { AgentSpawnConfig(agentID: $0, interruptedTurns: .close) },
            modelEndpointProvider: { _, _ in ListsFiles() },
            modelSelectionProvider: { _, _ in
                NonEmpty<[Model]>(Model(id: try AgentModel("ollama/lists"), abilities: [.text]))
            },
            authority: { system in TurgaiAuthority(deciding: .bySpace(system)) },
            naming: AgentPlace.naming)
        try await withClusterSystem(
            "turn-requests", store: MemoryEventStore(), hostsVirtualActors: true, people: [],
            installing: {
                $0.plugins.install(plugin: agents)
                $0.plugins.install(plugin: DurableWorkflowsPlugin())
            }
        ) { system in
            let id = try await madeSpace("Family", by: .ann, on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            let (told, telling) = AsyncStream.makeStream(of: Message.self)
            let ann = try await User.identified(by: .ann, on: system)
            let connection = UserConnection(actorSystem: system) { change in
                if case .conversation(_, .said(let message)) = change { telling.yield(message) }
            }
            _ = try await ann.follow(.conversation(chat.address(in: id.address)), from: connection)
            let room = try await family.conversation(chat, for: .ann)
            try await ann.send(.join, to: room)
            /// The next thing said in the chat that `matches`.
            func next(_ matches: @Sendable (Message) -> Bool) async -> Message? {
                for await message in told where matches(message) { return message }
                return nil
            }

            try await ann.send(.message(Said(text: "List my files", kind: .written)), to: room)
            // The chat shows what's asked, and the bot says it waits: its turn is over.
            let question = try #require(await next { $0.asking != nil })
            let asked = try #require(question.asking)
            let waits = try #require(await next { if case .participant(.bot) = $0.by { true } else { false } })
            #expect(waits.text == "waiting")

            let main = try #require(try await family.bots(for: .ann).first)
            let waiting = try await family.waiting()
            #expect(waiting.map(\.id) == [asked.id])
            #expect(waiting.first?.by == .person(UserID.ann.actor))
            #expect(waiting.first?.through == .bot(main.id.role))
            #expect(waiting.first?.place == chat.address(in: id.address))
            #expect(waiting.first?.stopped.map { ConversationBot.role(ofBot: VirtualActorID($0)) } == Role(main.id.role))

            // Answered, the bot goes on in a round of its own, and what it asked for runs.
            try await family.answer(asked.id, .always, by: .ann)
            let done = try #require(await next { if case .participant(.bot) = $0.by { true } else { false } })
            #expect(done.text == "done")
            #expect(try await family.waiting().isEmpty)
            try await ann.disconnect(connection)
        }
    }
}

extension TurnRequestsTests {
    /// The same on two nodes that both run the space's actors: each conversation's, its bot and its
    /// agent go wherever their ids place them, so across several conversations some run away from
    /// the space and its requests. Each turn says it waits, and goes on once it's answered.
    @Test(.timeLimit(.minutes(3)))
    func aTurnGoesOnWhereverItsActorsRun() async throws {
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("turgai-turns-\(UUID())").path
        let (ranOn, ran) = AsyncStream.makeStream(of: String.self)
        /// A node's agents, whose model says which node it answered on.
        @Sendable func node(_ name: String) throws -> @Sendable (inout ClusterSystemSettings) -> Void {
            let agents = try HailRuntimeConfiguration().makeAgentRuntimePlugin(
                workspaceRoot: workspace,
                spawnConfigProvider: { AgentSpawnConfig(agentID: $0, interruptedTurns: .close) },
                modelEndpointProvider: { _, _ in
                    ran.yield(name)
                    return ListsFiles()
                },
                modelSelectionProvider: { _, _ in
                    NonEmpty<[Model]>(Model(id: try AgentModel("ollama/lists"), abilities: [.text]))
                },
                authority: { system in TurgaiAuthority(deciding: .bySpace(system)) },
                naming: AgentPlace.naming)
            return {
                $0.plugins.install(plugin: agents)
                $0.plugins.install(plugin: DurableWorkflowsPlugin())
            }
        }
        let store = MemoryEventStore()
        try await withClusterSystem(
            "first", store: store, hostsVirtualActors: true, people: [], installing: try node("first")
        ) { first in
            // The space and its requests run here, before there's anywhere else to run.
            let id = try await madeSpace("Family", by: .ann, on: first)
            let family = try await Space.identified(by: id, on: first)
            #expect(try await family.waiting().isEmpty)
            try await withClusterSystem(
                "second", store: store, joining: first, hostsVirtualActors: true, people: [],
                installing: try node("second")
            ) { _ in
                let ann = try await User.identified(by: .ann, on: first)
                for _ in 0..<4 {
                    let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
                    try await family.start(chat, with: nil, by: .ann)
                    let (told, telling) = AsyncStream.makeStream(of: Message.self)
                    let connection = UserConnection(actorSystem: first) { change in
                        if case .conversation(_, .said(let message)) = change { telling.yield(message) }
                    }
                    _ = try await ann.follow(.conversation(chat.address(in: id.address)), from: connection)
                    let room = try await family.conversation(chat, for: .ann)
                    try await ann.send(.join, to: room)
                    func next(_ matches: @Sendable (Message) -> Bool) async -> Message? {
                        for await message in told where matches(message) { return message }
                        return nil
                    }

                    try await ann.send(.message(Said(text: "List my files", kind: .written)), to: room)
                    let asked = try #require(await next { $0.asking != nil }?.asking)
                    let waits = try #require(await next { if case .participant(.bot) = $0.by { true } else { false } })
                    #expect(waits.text == "waiting")
                    // Each chat's turn is its own work, so its own question.
                    #expect(try await family.waiting().map(\.id) == [asked.id])
                    try await family.answer(asked.id, .once, by: .ann)
                    let done = try #require(await next { if case .participant(.bot) = $0.by { true } else { false } })
                    #expect(done.text == "done")
                    try await ann.disconnect(connection)
                }
            }
        }
        ran.finish()
        var nodes: Set<String> = []
        for await node in ranOn { nodes.insert(node) }
        #expect(nodes == ["first", "second"], "every turn's model ran on \(nodes): none away from the space")
    }
}

/// A model that lists the files where it works, and says how that went: that it waits, when whoever
/// decides was asked; that it's done, when it ran.
private struct ListsFiles: ModelEndpoint {
    let model = "test/lists"
    let effectiveContextWindow: Int? = 16_384

    func stream<Input: Sendable, Output: Codable & Sendable & Generable>(
        request: ModelRequest<Input>, tools: [AnyTool], authority: any Authority, generating: Output.Type,
        purpose: ModelRequestPurpose
    ) -> AsyncStream<ModelEvent<Output>> where Output.PartiallyGenerated: Sendable {
        AsyncStream { continuation in
            let work = Task {
                guard Output.self == AgentReply.self else {
                    continuation.yield(.failed(.answerOutOfShape(written: "")))
                    continuation.finish()
                    return
                }
                let (reply, answer) = ToolReply.awaiting()
                let call = ToolCall(
                    id: UUID().uuidString, name: "file",
                    arguments: GeneratedContent(properties: ["action": "list", "path": "."]))
                continuation.yield(.toolCall(ModelToolCall(call: call, reply: reply)))
                let result = await answer.first { _ in true }?.result
                let words: String
                switch result?.failureKind {
                case nil: words = "done"
                case .asked: words = "waiting"
                default: words = "failed: \(result?.output.textRepresentation ?? "")"
                }
                if let said = try? Output(AgentReply(text: words).generatedContent) {
                    continuation.yield(.generated(said))
                } else {
                    continuation.yield(.failed(.answerOutOfShape(written: words)))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }
}
