import DistributedCluster
import DurableWorkflows
import EventSourcing
import Foundation
import Hail
import RunningActors
import Testing
import TurgaiAgents
import TurgaiCalls
import TurgaiPeople
import TurgaiSpaces

@testable import TurgaiBots
@testable import TurgaiConversations

/// Real turns, answered by a real model: the one `TURGAI_LIVE_MODEL` names, such as
/// `ollama/deepseek-v4.1-flash:cloud`. Without it, they don't run.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["TURGAI_LIVE_MODEL"] != nil))
struct LiveBotTests {
    /// A person's message reaches the conversation's bot, which answers: its reply reaches the
    /// person's app, and is kept as delivered once it's taken.
    @Test(.timeLimit(.minutes(3)))
    func aBotAnswersInATurnOfItsOwn() async throws {
        let store = MemoryEventStore()
        try await withClusterSystem(
            "live", store: store, hostsVirtualActors: true, people: [], installing: try liveNode()
        ) { system in
            let id = try await madeSpace("Family", by: .ann, on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            let (ann, heard) = try await following(chat, in: id, as: .ann, on: system)
            try await ann.user.send(.message(Said(text: "Reply with exactly one word: pong")), to: ann.room)

            let reply = try #require(await heard.reply(within: .seconds(150)))
            #expect(reply.text.lowercased().contains("pong"), "the bot replied \(reply.text)")
            let messages = try await family.messages(of: chat, before: nil, limit: 50, for: .ann).messages
            #expect(messages.first?.by == .participant(.person(Person(UserID.ann))))
            #expect(messages.last.map { if case .participant(.bot) = $0.by { true } else { false } } == true)
            #expect(await delivered(reply.id, in: Conversation.persistenceID(for: chat, in: id.address), of: store))
            try await ann.user.disconnect(ann.connection)
        }
    }

    /// A turn that needs what its asker may not do asks its space, and waits: once an admin allows
    /// it, the bot goes on in a turn of its own and replies.
    @Test(.timeLimit(.minutes(4)))
    func aTurnGoesOnOnceWhatItNeededIsAllowed() async throws {
        try await withClusterSystem(
            "live-asks", store: MemoryEventStore(), hostsVirtualActors: true, people: [], installing: try liveNode()
        ) { system in
            // Bob, a member, may not run requests without asking; Ann, its admin, answers them.
            let id = try await madeSpace("Family", by: .ann, joinedBy: [.bob], on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .bob)
            let (bob, heard) = try await following(chat, in: id, as: .bob, on: system)
            try await bob.user.send(
                .message(Said(text: "Use the http tool to GET https://example.com, then tell me the page's title.")),
                to: bob.room)

            let asked = try #require(await heard.asked(within: .seconds(150)), "the turn asked for nothing")
            try await family.answer(asked.id, .once, by: .ann)
            let goneOn = try #require(
                await heard.reply(within: .seconds(150)), "the bot didn't go on once it was allowed")
            // Allowed, it ran: the page's title is in the reply.
            #expect(goneOn.text.contains("Example Domain"), "the bot replied \(goneOn.text)")
            try await bob.user.disconnect(bob.connection)
        }
    }

    /// A bot whose node stops in the middle of a turn goes on with it on the next node, by itself:
    /// its reply is kept, and reaches whoever follows the conversation there.
    @Test(.timeLimit(.minutes(5)))
    func aBotGoesOnWithItsTurnAfterARestart() async throws {
        let store = MemoryEventStore()
        let (id, chat) = try await withClusterSystem(
            "live-before", store: store, hostsVirtualActors: true, people: [],
            installing: try liveNode(recovering: [ConversationBot.recovery])
        ) { system in
            let id = try await madeSpace("Family", by: .ann, on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            let (ann, heard) = try await following(chat, in: id, as: .ann, on: system)
            try await ann.user.send(
                .message(Said(text: "Write a story of about 400 words about a lighthouse keeper.")), to: ann.room)
            // Stopped once the turn is under way, before it's answered.
            #expect(await heard.started(within: .seconds(60)))
            return (id, chat)
        }
        let journal = Conversation.persistenceID(for: chat, in: id.address)
        let answeredBefore = await replied(in: journal, of: store)

        try await withClusterSystem(
            "live-after", store: store, hostsVirtualActors: true, people: [],
            installing: try liveNode(recovering: [ConversationBot.recovery])
        ) { system in
            // The node brings back what was kept running as it starts, as the server's does.
            await system.runningActors.recover()
            let (ann, heard) = try await following(chat, in: id, as: .ann, on: system)
            let reply = try #require(await heard.reply(within: .seconds(200)), "the turn didn't go on")
            #expect(!reply.text.isEmpty)
            #expect(!answeredBefore, "the turn was answered before its node stopped: nothing went on")
            try await ann.user.disconnect(ann.connection)
        }
    }
}

/// `person` following the conversation `chat` of the space `space` through a connection of theirs,
/// joined: their User, the conversation, the connection, and what it hears.
private func following(
    _ chat: ConversationID, in space: SpaceID, as person: TurgaiPeople.UserID, on system: ClusterSystem
) async throws -> ((user: User, room: Conversation, connection: UserConnection), Replies) {
    let heard = Replies()
    let user = try await User.identified(by: person, on: system)
    let connection = UserConnection(actorSystem: system) { await heard.add($0) }
    _ = try await user.follow(.conversation(chat.address(in: space.address)), from: connection)
    let room = try await Space.identified(by: space, on: system).conversation(chat, for: person)
    try await user.send(.join, to: room)
    return ((user, room, connection), heard)
}

/// What a node needs for a bot's turns on the live model: Hail's agents, given a turn's real tools
/// and the space deciding what each may do, as the server's are; the workflows what a bot heard is
/// read with; and `recovering`, what it brings back as it starts.
private func liveNode(recovering: [RunningActors.Recovery] = []) throws
    -> @Sendable (inout ClusterSystemSettings) -> Void
{
    let model = try AgentModel(try #require(ProcessInfo.processInfo.environment["TURGAI_LIVE_MODEL"]))
    let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("turgai-live-\(UUID())").path
    let endpoints = AgentModelEndpointFactory(
        credentials: AgentCredentialStore(storage: .test),
        transports: ModelTransports(limits: RequestLimitStore.defaultLimits))
    let runtime = HailRuntimeConfiguration()
    let configuration = AgentProviderConfiguration.server(
        ModelServer(software: .ollama, address: .localOllama, key: nil, context: .chosen(.standard)))
    let nodeTools = NodeTools(authority: { system in TurgaiAuthority(deciding: .bySpace(system)) })
    let agents = try runtime.makeAgentRuntimePlugin(
        workspaceRoot: workspace,
        // As the server spawns them: the bot owns going on with a turn, so Hail closes one it left.
        spawnConfigProvider: { AgentSpawnConfig(agentID: $0, interruptedTurns: .close) },
        modelEndpointProvider: { _, _ in
            try await endpoints.endpoint(
                model: model, configuration: configuration, temperature: runtime.temperature,
                ollamaKeepAlive: runtime.ollamaKeepAlive)
        },
        modelSelectionProvider: { _, _ in NonEmpty<[Model]>(Model(id: model, abilities: [.text])) },
        turnToolsProvider: { context, system in
            try await ConversationTools.make(
                context: context, nodeTools: nodeTools, workspaceRoot: workspace, actorSystem: system)
        },
        authority: { system in TurgaiAuthority(deciding: .bySpace(system)) },
        naming: AgentPlace.naming)
    return { settings in
        settings.plugins.install(plugin: agents)
        settings.plugins.install(plugin: DurableWorkflowsPlugin())
        settings.plugins.install(plugin: RunningActors(recovering: recovering))
    }
}

/// What a person's connection is told of a conversation, as it is.
private actor Replies {
    private var changes: [UserChange] = []

    func add(_ change: UserChange) { changes.append(change) }

    /// What its bots said that asks for nothing, in order.
    func replies() -> [(id: MessageID, text: String)] {
        changes.compactMap {
            guard case .conversation(_, .said(let message)) = $0, case .participant(.bot) = message.by,
                message.asking == nil
            else { return nil }
            return (message.id, message.text)
        }
    }

    /// The first thing one of its bots said that asks for nothing, once it's told it, or none after
    /// `limit`.
    func reply(within limit: Duration) async -> (id: MessageID, text: String)? {
        await waiting(limit) { $0.replies().first }
    }

    /// What one of its bots asked its space for, once it does, or none after `limit`.
    func asked(within limit: Duration) async -> AccessRequest? {
        await waiting(limit) { replies in
            replies.changes.lazy.compactMap {
                guard case .conversation(_, .said(let message)) = $0 else { return nil }
                return message.asking
            }.first
        }
    }

    /// Whether one of its bots started writing an answer, once one does, or after `limit`.
    func started(within limit: Duration) async -> Bool {
        await waiting(limit) { replies in
            replies.changes.contains {
                guard case .conversation(_, .frame(_, _, _, _, .bot)) = $0 else { return false }
                return true
            } ? true : nil
        } ?? false
    }

    /// What `found` finds in what it was told, once it does, or none after `limit`: what it's told
    /// comes a moment after it happens.
    private func waiting<Found>(_ limit: Duration, _ found: (isolated Replies) -> Found?) async -> Found? {
        let deadline = ContinuousClock.now + limit
        while ContinuousClock.now < deadline {
            if let found = found(self) { return found }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return nil }
        }
        return nil
    }
}

/// Whether the message `message` is kept as delivered in `journal`, once it is, or after two seconds.
private func delivered(_ message: MessageID, in journal: String, of store: MemoryEventStore) async
    -> Bool
{
    for _ in 0..<100 {
        do {
            let events: EventStream<ConversationEvent> = try await store.eventStream(id: journal, fromSequenceNumber: 0)
            for try await envelope in events where envelope.event == .delivered(message) { return true }
            try await Task.sleep(for: .milliseconds(20))
        } catch {
            Issue.record(error)
            return false
        }
    }
    return false
}

/// Whether a bot's reply is kept in `journal` now.
private func replied(in journal: String, of store: MemoryEventStore) async -> Bool {
    do {
        let events: EventStream<ConversationEvent> = try await store.eventStream(id: journal, fromSequenceNumber: 0)
        for try await envelope in events {
            if case .said(let message) = envelope.event, case .participant(.bot) = message.by { return true }
        }
    } catch {
        Issue.record(error)
    }
    return false
}
