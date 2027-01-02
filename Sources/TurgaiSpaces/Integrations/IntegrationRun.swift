import AttributedCalls
import Distributed
import DistributedCluster
import Hail
import RunningActors
import TurgaiCalls
import TurgaiConversations
import VirtualActors

/// A space's integration running: one of the space's own, which the space tells how its integration
/// should run each time that changes, and to stop. While it runs, it's kept running: after a
/// restart the node brings it back, and it asks its space how to run then, which wakes the space.
/// A run that stops by itself starts again a while later.
@VirtualActor
public distributed actor IntegrationRun {
    public typealias ActorSystem = ClusterSystem

    /// Which integration, of which space.
    public struct Config: Codable, Hashable, Sendable {
        public let space: SpaceID
        public let integration: IntegrationID
    }

    /// How long a run that stopped by itself waits before it starts again.
    static let retry: Duration = .seconds(30)

    private let config: Config
    /// The integration as it runs now, and its run: none while it isn't running.
    private var running: (integration: Integration, task: Task<Void, Never>)?
    /// Why it last stopped by itself, until it runs again as set up anew.
    private var stopped: IntegrationStopped?
    /// How its platform is reached, while it serves it.
    private var serving: Serving?

    /// How a file of one of an integration's chats is got from its platform.
    public typealias Fetch = @Sendable (AttachmentID) async throws -> ToolData

    /// How an integration's platform is reached while it serves it: a file of one of its chats got,
    /// and what happens in a chat's conversation shown in the chat.
    public struct Serving: Sendable {
        public let fetch: Fetch
        public let show: @Sendable (OutboundEvent, ConversationID) async -> Told
    }

    /// The run of the integration its id names, of the space that owns it:
    /// `/space/S/integration/I`.
    public init(actorSystem: ClusterSystem, id: VirtualActorID) async throws {
        guard let owned = id.owned, owned.kind == "integration", let integration = IntegrationID(owned.name) else {
            throw NotAnIntegrationsRun(id: id)
        }
        self.actorSystem = actorSystem
        self.config = Config(space: try SpaceID(owned.space), integration: integration)
    }

    /// `integration` of `space`'s run, wherever and whenever it runs.
    public static func of(_ integration: IntegrationID, in space: SpaceID, on system: ClusterSystem) async throws
        -> IntegrationRun
    {
        try await system.virtualActors.getActor(identifiedBy: actorID(of: integration, in: space))
    }

    /// How a run kept running is brought back as a node starts: it asks its space how to run now.
    public static let recovery = RunningActors.Recovery.of(
        IntegrationRun.self, keptFor: VirtualActorID.self
    ) { run, id in
        // Its own doing, as a space's own actor: no one asked.
        try await CallChain.asWork(of: id) { try await run.recovered() }
    }

    /// Brought back after a restart: it runs as its space says now, or stops, as when the
    /// integration is off or removed, or the space is archived.
    public distributed func recovered() async throws {
        await set(try await Space.identified(by: config.space, on: actorSystem).toRun(config.integration))
    }

    /// Its id: its space's, then its integration's there.
    static func actorID(of integration: IntegrationID, in space: SpaceID) -> VirtualActorID {
        .owned(by: space.address, "integration", integration.description)
    }

    /// It stays while it runs.
    public func shouldDeactivate() async -> Bool { running == nil }

    /// Its run ends with it: as its node shuts down, nothing goes on running an integration no one
    /// holds.
    deinit {
        running?.task.cancel()
    }

    /// How its integration should run from now on, as its space says: run as `integration` is set
    /// up, or stopped when there's none, which its space says when it's off, removed, or the space
    /// isn't active. The same as it runs already changes nothing.
    public distributed func set(_ integration: Integration?) async {
        guard integration != running?.integration else { return }
        running?.task.cancel()
        running = nil
        stopped = nil
        if let integration { running = (integration, run(integration)) }
        await statusChanged()
    }

    /// It stopped by itself, for `why`: it's run again a while after.
    private func stopped(_ why: IntegrationStopped) async {
        stopped = why
        await statusChanged()
    }

    /// Those following its space's integrations told it runs differently now.
    private func statusChanged() async {
        do {
            try await Space.identified(by: config.space, on: actorSystem).changed(.integrations)
        } catch {
            actorSystem.log.warning(
                "Those following a space's integrations weren't told", metadata: ["error": "\(error)"])
        }
    }

    /// Whether its chats' attachments can be got now: while its platform serves it.
    public distributed var servesAttachments: Bool { serving != nil }

    /// The file `attachment` is, of a message in one of its chats, got from its platform.
    public distributed func attachment(_ attachment: AttachmentID) async throws -> ToolData {
        guard let serving else { throw IntegrationNotServing() }
        return try await serving.fetch(attachment)
    }

    /// Whether it's running, and why it last stopped by itself.
    public distributed var status: IntegrationStatus {
        IntegrationStatus(running: running != nil, stopped: stopped)
    }

    /// `integration` run on its platform, and run again a while after it stops by itself, until
    /// it's cancelled: kept running, so a restart brings it back.
    private func run(_ integration: Integration) -> Task<Void, Never> {
        let config = config
        let system = actorSystem
        let id = Self.actorID(of: config.integration, in: config.space)
        // How its platform tells it how it's reached, while it serves it.
        let serving: @Sendable (Serving?) async -> Void = { [weak self] serving in
            await self?.whenLocal { $0.serving = serving }
        }
        return system.runningActors.keep(IntegrationRun.self, id: id, for: id) {
            [weak self] in
            while !Task.isCancelled {
                let why: IntegrationStopped
                do {
                    // Itself, wherever and whenever it runs, as its chats' conversations reach it.
                    let itself: IntegrationRun = try await system.virtualActors.getActor(identifiedBy: id)
                    why =
                        switch integration.platform {
                        case .telegram(let access):
                            await TelegramIntegrations.run(
                                integration, access: access, of: config.space, on: system, following: itself,
                                serving: serving)
                        }
                } catch {
                    why = IntegrationStopped("It isn't reached as itself: \(error)")
                }
                await serving(nil)
                guard !Task.isCancelled else { return }
                await self?.whenLocal { await $0.stopped(why) }
                system.log.warning(
                    "A space's integration stopped", metadata: ["integration": "\(integration.id)", "why": "\(why)"])
                try? await Task.sleep(for: Self.retry)
            }
        }
    }
}

/// An integration's platform isn't serving it now, so its chats' files can't be got.
public struct IntegrationNotServing: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    public init() {}

    public var description: String { "this chat's bot isn't running" }
}

/// Whether an integration runs, and why it last stopped by itself.
public struct IntegrationStatus: Codable, Hashable, Sendable {
    public let running: Bool
    public let stopped: IntegrationStopped?

    public init(running: Bool, stopped: IntegrationStopped?) {
        self.running = running
        self.stopped = stopped
    }
}

extension IntegrationRun: ConversationFollower {
    /// `event`, in `conversation`, one of its chats': shown in the chat while its platform serves
    /// it, taken once it's sent there. A conversation that isn't one of its space's isn't one of
    /// its chats.
    public distributed func told(_ event: OutboundEvent, in conversation: ConversationAddress) async throws -> Told {
        guard conversation.space == config.space.address else { return .unfollowed }
        guard let serving else { return .missed }
        return await serving.show(event, try ConversationID(conversation))
    }
}

/// An actor asked for by this id is no integration's run.
public struct NotAnIntegrationsRun: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    public let id: VirtualActorID

    public var description: String { "`\(id.rawValue)` is no integration's run" }
}
