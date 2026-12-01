import AttributedCalls
import Distributed
import DistributedCluster
import Hail
import RunningActors
import TurgaiCalls
import TurgaiConversations
import VirtualActors

/// A space's connection running: one of the space's own, which the space tells how its connection
/// should run each time that changes, and to stop. While it runs, it's kept running: after a
/// restart the node brings it back, and it asks its space how to run then, which wakes the space.
/// A run that stops by itself starts again a while later.
@VirtualActor
public distributed actor ConnectionRun {
    public typealias ActorSystem = ClusterSystem
    public typealias Dependency = Config

    /// Which connection, of which space.
    public struct Config: Codable, Hashable, Sendable {
        public let space: SpaceID
        public let connection: ConnectionID
    }

    /// How long a run that stopped by itself waits before it starts again.
    static let retry: Duration = .seconds(30)

    private let config: Config
    /// The connection as it runs now, and its run: none while it isn't running.
    private var running: (connection: Connection, task: Task<Void, Never>)?
    /// Why it last stopped by itself, until it runs again as set up anew.
    private var stopped: ConnectionStopped?
    /// How its platform is reached, while it serves it.
    private var serving: Serving?

    /// How a file of one of a connection's chats is got from its platform.
    public typealias Fetch = @Sendable (AttachmentID) async throws -> ToolData

    /// How a connection's platform is reached while it serves it: a file of one of its chats got,
    /// and what happens in a chat's conversation shown in the chat.
    public struct Serving: Sendable {
        public let fetch: Fetch
        public let show: @Sendable (OutboundEvent, ConversationID) async -> Told
    }

    public init(actorSystem: ClusterSystem, dependency: Config) async throws {
        self.actorSystem = actorSystem
        self.config = dependency
    }

    /// `connection` of `space`'s run, wherever and whenever it runs.
    public static func of(_ connection: ConnectionID, in space: SpaceID, on system: ClusterSystem) async throws
        -> ConnectionRun
    {
        try await system.virtualActors.getActor(
            identifiedBy: actorID(of: connection, in: space),
            dependency: Config(space: space, connection: connection))
    }

    /// How a run kept running is brought back as a node starts: it asks its space how to run now.
    public static let recovery = RunningActors.Recovery.of(
        ConnectionRun.self, dependency: Config.self, keptFor: Config.self
    ) { run, config, _ in
        // Its own doing, as a space's own actor: no one asked.
        try await Call.asWork(of: actorID(of: config.connection, in: config.space)) { try await run.recovered() }
    }

    /// Brought back after a restart: it runs as its space says now, or stops, as when the
    /// connection is off or removed, or the space is archived.
    public distributed func recovered() async throws {
        set(try await Space.identified(by: config.space, on: actorSystem).toRun(config.connection))
    }

    /// Its id: its space's, then its connection's there.
    static func actorID(of connection: ConnectionID, in space: SpaceID) -> VirtualActorID {
        .owned(by: space.address, "connection", connection.description)
    }

    /// It stays while it runs.
    public func shouldDeactivate() async -> Bool { running == nil }

    /// Its run ends with it: as its node shuts down, nothing goes on running a connection no one
    /// holds.
    deinit {
        running?.task.cancel()
    }

    /// How its connection should run from now on, as its space says: run as `connection` is set
    /// up, or stopped when there's none, which its space says when it's off, removed, or the space
    /// isn't active. The same as it runs already changes nothing.
    public distributed func set(_ connection: Connection?) {
        guard connection != running?.connection else { return }
        running?.task.cancel()
        running = nil
        stopped = nil
        if let connection { running = (connection, run(connection)) }
    }

    /// Whether its chats' attachments can be got now: while its platform serves it.
    public distributed var servesAttachments: Bool { serving != nil }

    /// The file `attachment` is, of a message in one of its chats, got from its platform.
    public distributed func attachment(_ attachment: AttachmentID) async throws -> ToolData {
        guard let serving else { throw ConnectionNotServing() }
        return try await serving.fetch(attachment)
    }

    /// Whether it's running, and why it last stopped by itself.
    public distributed var status: ConnectionStatus {
        ConnectionStatus(running: running != nil, stopped: stopped)
    }

    /// `connection` run on its platform, and run again a while after it stops by itself, until
    /// it's cancelled: kept running, so a restart brings it back.
    private func run(_ connection: Connection) -> Task<Void, Never> {
        let config = config
        let system = actorSystem
        let id = Self.actorID(of: config.connection, in: config.space)
        // How its platform tells it how it's reached, while it serves it.
        let serving: @Sendable (Serving?) async -> Void = { [weak self] serving in
            await self?.whenLocal { $0.serving = serving }
        }
        return system.runningActors.keep(ConnectionRun.self, id: id, dependency: config, for: config) {
            [weak self] in
            while !Task.isCancelled {
                let why: ConnectionStopped
                do {
                    // Itself, wherever and whenever it runs, as its chats' conversations reach it.
                    let itself: ConnectionRun = try await system.virtualActors.getActor(
                        identifiedBy: id, dependency: config)
                    why =
                        switch connection.platform {
                        case .telegram(let access):
                            await TelegramConnections.run(
                                connection, access: access, of: config.space, on: system, following: itself,
                                serving: serving)
                        }
                } catch {
                    why = ConnectionStopped("It isn't reached as itself: \(error)")
                }
                await serving(nil)
                guard !Task.isCancelled else { return }
                await self?.whenLocal { $0.stopped = why }
                system.log.warning(
                    "A space's connection stopped", metadata: ["connection": "\(connection.id)", "why": "\(why)"])
                try? await Task.sleep(for: Self.retry)
            }
        }
    }
}

/// A connection's platform isn't serving it now, so its chats' files can't be got.
public struct ConnectionNotServing: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    public init() {}

    public var description: String { "this chat's bot isn't running" }
}

/// Whether a connection runs, and why it last stopped by itself.
public struct ConnectionStatus: Codable, Hashable, Sendable {
    public let running: Bool
    public let stopped: ConnectionStopped?

    public init(running: Bool, stopped: ConnectionStopped?) {
        self.running = running
        self.stopped = stopped
    }
}

extension ConnectionRun: ConversationFollower {
    /// `event`, in `conversation`, one of its chats': shown in the chat while its platform serves
    /// it, taken once it's sent there. A conversation that isn't one of its space's isn't one of
    /// its chats.
    public distributed func told(_ event: OutboundEvent, in conversation: ConversationAddress) async throws -> Told {
        guard conversation.space == config.space.address else { return .unfollowed }
        guard let serving else { return .missed }
        return await serving.show(event, try ConversationID(conversation))
    }
}
