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
    /// A person's message reaches the conversation's bot, which answers in a turn of its own: its
    /// reply reaches the person's app, and is kept as delivered once it's taken.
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
            let history = try await family.history(of: chat, for: .ann)
            #expect(history.first?.author == .person(Person(UserID.ann)))
            #expect(history.last.flatMap(\.author).map { if case .bot = $0 { true } else { false } } == true)
            #expect(await delivered(reply.turnID, in: Conversation.persistenceID(for: chat, in: id.address), of: store))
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
            // The turn the conversation named for Bob's message: the one that goes on is another.
            let first = try #require(await heard.answering(within: .seconds(10)))
            try await family.answer(asked.id, .once, by: .ann)
            let goneOn = try #require(
                await heard.reply(within: .seconds(150), besides: first), "the bot didn't go on once it was allowed")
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
    let runtime = HailRuntimeConfiguration(contextWindow: 16_384)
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
        modelSelectionProvider: { _, _ in ModelConfiguration(model: model) },
        turnToolsProvider: { context, system in
            try await ConversationTools.make(
                context: context, nodeTools: nodeTools, workspaceRoot: workspace, actorSystem: system)
        },
        authority: { system in TurgaiAuthority(deciding: .bySpace(system)) })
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

    /// The finished replies it was told, in order.
    func replies() -> [(turnID: TurgaiConversations.TurnID, text: String)] {
        changes.compactMap {
            guard case .conversation(_, .reply(.finished(_, let turnID, let text, _))) = $0 else { return nil }
            return (turnID, text)
        }
    }

    /// The first finished reply it was told in a turn other than `besides`, once it is, or none
    /// after `limit`.
    func reply(
        within limit: Duration, besides: TurgaiConversations.TurnID? = nil
    ) async -> (turnID: TurgaiConversations.TurnID, text: String)? {
        await waiting(limit) { $0.replies().first { $0.turnID != besides } }
    }

    /// The turn the conversation named for the first message its bots answer, once it's told it,
    /// or none after `limit`.
    func answering(within limit: Duration) async -> TurgaiConversations.TurnID? {
        await waiting(limit) { replies in
            replies.changes.lazy.compactMap {
                guard case .conversation(_, .said(_, let turnID?)) = $0 else { return nil }
                return turnID
            }.first
        }
    }

    /// What the conversation's turn asked its space for, once it does, or none after `limit`.
    func asked(within limit: Duration) async -> AccessRequest? {
        await waiting(limit) { replies in
            replies.changes.lazy.compactMap {
                guard case .conversation(_, .asked(_, let request)) = $0 else { return nil }
                return request
            }.first
        }
    }

    /// Whether a turn started, once one does, or after `limit`.
    func started(within limit: Duration) async -> Bool {
        await waiting(limit) { replies in
            replies.changes.contains {
                guard case .conversation(_, .reply(.started)) = $0 else { return false }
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

/// Whether `turnID`'s reply is kept as delivered in `journal`, once it is, or after two seconds.
private func delivered(_ turnID: TurgaiConversations.TurnID, in journal: String, of store: MemoryEventStore) async
    -> Bool
{
    for _ in 0..<100 {
        do {
            let events: EventStream<ConversationEvent> = try await store.eventStream(id: journal, fromSequenceNumber: 0)
            for try await envelope in events where envelope.event == .replyDelivered(turnID) { return true }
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
            if case .replied = envelope.event { return true }
        }
    } catch {
        Issue.record(error)
    }
    return false
}
