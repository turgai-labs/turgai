import DistributedCluster
import DurableWorkflows
import Hail
import Synchronization
import TurgaiConversations
import TurgaiPeople

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// The narrowed slice of the node's actor system that tools and effects may
/// use.
///
/// Only the workflow and virtual-actor verbs Turgai actually needs are
/// reachable, and tests can substitute fakes without a node.
///
/// The access discipline follows swift-dependencies:
///
/// - The production facade is registered exactly once at the application
///   boundary with ``prepare(_:)``.
/// - Production code reads ``current`` ambiently and never wraps calls.
/// - ``withActorSystemDependency(_:operation:)`` exists only to override
///   behavior — in tests or deliberately scoped experiments.
///
/// The ambient read is what lets inert effect values (which cannot carry a
/// live client and whose `run` takes no parameters) reach the system. It is
/// process-wide and node-local: durable work firing later, possibly after a
/// restart, runs in a fresh process and must keep using its own
/// `context.system`, never this facade.
///
/// The narrowed slice of the node's actor system exposed to effect-backed
/// tools. Application actors must use their explicit `actorSystem` property.
/// This facade is intentionally not a general actor-system dependency; it
/// exists only at the tool/effect boundary.
///
/// `Effect` is a ceremonial ownership label. It does not alter the stored
/// capabilities or runtime behavior; it makes a tool call visibly name the
/// effect whose execution needs those capabilities. Keep this dependency in
/// tools and effects, not in application actors.
public struct ActorSystemDependency<Effect: ScopedEffect>: Sendable {
    public var virtualActors: VirtualActorActions

    public init(virtualActors: VirtualActorActions) {
        self.virtualActors = virtualActors
    }

    /// The facade over a live node.
    public static func live(on actorSystem: ClusterSystem) -> ActorSystemDependency<Effect> {
        ActorSystemDependency<Effect>(
            virtualActors: VirtualActorActions(
                resolveUser: { userID in
                    try await User.identified(by: userID, on: actorSystem)
                },
                notify: { space, conversationID, text in
                    try await Space.identified(by: space, on: actorSystem).notify(conversationID, text)
                },
                post: { space, conversationID, text, poster in
                    try await Space.identified(by: space, on: actorSystem).post(text, in: conversationID, by: poster)
                },
                ask: { space, _, question in
                    // The agent that answers the chat, reached by its id and asked as any agent is: it
                    // answers as it does anywhere, with what it can do.
                    let bot = try await Space.identified(by: space, on: actorSystem).mainBot()
                    let agent = try await Agent.asked(Role(bot.id.role), in: space, on: actorSystem)
                    let answer = try await agent.invoke(
                        "respond", arguments: .object(["request": .string(question)]), through: nil)
                    guard case .string(let text) = answer else { throw ChatAskEffect.Error.unanswered }
                    return text
                }
            )
        )
    }
}

/// Typed virtual-actor resolution. Deliberately not a generic `resolve`:
/// only the actors Turgai's tools actually address are exposed.
public struct VirtualActorActions: Sendable {
    public var resolveUser: @Sendable (TurgaiPeople.UserID) async throws -> User
    /// Says text in a conversation of a space, as its integrations deliver what it says.
    public var notify: @Sendable (SpaceID, ConversationID, String) async throws -> Void
    /// Posts text in a conversation of a space, as one of its objects: kept there.
    public var post: @Sendable (SpaceID, ConversationID, String, ObjectPoster) async throws -> Void
    /// Asks the agent that answers a conversation of a space one question: what it answers.
    public var ask: @Sendable (SpaceID, ConversationID, String) async throws -> String

    public init(
        resolveUser: @escaping @Sendable (TurgaiPeople.UserID) async throws -> User,
        notify: @escaping @Sendable (SpaceID, ConversationID, String) async throws -> Void,
        post: @escaping @Sendable (SpaceID, ConversationID, String, ObjectPoster) async throws -> Void,
        ask: @escaping @Sendable (SpaceID, ConversationID, String) async throws -> String
    ) {
        self.resolveUser = resolveUser
        self.notify = notify
        self.post = post
        self.ask = ask
    }
}

private enum ActorSystemDependencyStorage {
    struct Values: Sendable {
        let virtualActors: VirtualActorActions
    }

    /// Task-local override, set only by ``withActorSystemDependency(_:operation:)``.
    @TaskLocal
    static var override: Values?

    /// The production facade, registered once via ``ActorSystemDependency/prepare(_:)``.
    static let prepared = Mutex<Values?>(nil)
}

extension ActorSystemDependency {
    /// Registers the production facade. Called exactly once at the
    /// application boundary, before any tool or effect runs.
    public static func prepare(_ dependency: ActorSystemDependency<Effect>) {
        ActorSystemDependencyStorage.prepared.withLock { prepared in
            precondition(
                prepared == nil,
                "ActorSystemDependency.prepare must run exactly once, at the application boundary."
            )
            prepared = ActorSystemDependencyStorage.Values(virtualActors: dependency.virtualActors)
        }
    }

    /// The facade for the current context: the task-local override when one
    /// is installed, otherwise the registered production facade.
    public static var current: ActorSystemDependency<Effect> {
        if let override = ActorSystemDependencyStorage.override {
            return ActorSystemDependency(virtualActors: override.virtualActors)
        }
        guard let prepared = ActorSystemDependencyStorage.prepared.withLock({ $0 }) else {
            preconditionFailure(
                "ActorSystemDependency was read before prepare(_:) ran at the application boundary."
            )
        }
        return ActorSystemDependency(virtualActors: prepared.virtualActors)
    }
}

/// Overrides the actor-system facade for one operation. This exists to
/// change behavior — tests and deliberately scoped experiments. Production
/// code registers once with ``ActorSystemDependency/prepare(_:)`` and reads
/// ``ActorSystemDependency/current`` ambiently.
public func withActorSystemDependency<Effect: ScopedEffect, Result>(
    _ dependency: ActorSystemDependency<Effect>,
    operation: () async throws -> Result
) async rethrows -> Result {
    let values = ActorSystemDependencyStorage.Values(virtualActors: dependency.virtualActors)
    return try await ActorSystemDependencyStorage.$override.withValue(values) {
        try await operation()
    }
}
