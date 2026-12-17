public import DistributedCluster
public import VirtualActors

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// A person, as calls know them: by their own actor, `/user/<name>`, which everything they ask
/// comes from. Who the person is, the people say.
public struct UserAddress: Hashable, Codable, Sendable, CustomStringConvertible {
    /// Its name under `user`.
    public let name: String

    public init(_ name: String) {
        self.name = name
    }

    /// The id it has in the cluster.
    public var id: VirtualActorID { VirtualActorID("user", name) }

    /// The person's own actor `id` is: none for another actor's.
    public init?(_ id: VirtualActorID) {
        guard let steps = id.steps, steps.count == 1, steps[0].kind == "user" else { return nil }
        self.init(steps[0].name)
    }

    public var description: String { name }
}

/// A space, as calls know it: by its own actor, `/space/<name>`, which owns everything in it and
/// decides what's asked of it. What the space is, the spaces say.
public struct SpaceAddress: Hashable, Codable, Sendable, CustomStringConvertible {
    /// Its name under `space`.
    public let name: String

    public init(_ name: String) {
        self.name = name
    }

    /// The id it has in the cluster.
    public var id: VirtualActorID { VirtualActorID("space", name) }

    /// The space's own actor `id` is: none for another actor's.
    public init?(_ id: VirtualActorID) {
        guard let steps = id.steps, steps.count == 1, steps[0].kind == "space" else { return nil }
        self.init(steps[0].name)
    }

    public var description: String { name }
}

/// A conversation, as calls know it: by its own actor, `/space/<space>/conversation/<name>`, in
/// the space that owns it. What the conversation is, the conversations say.
public struct ConversationAddress: Hashable, Codable, Sendable, CustomStringConvertible {
    /// The space it's in.
    public let space: SpaceAddress
    /// Its name under `conversation` in its space.
    public let name: String

    public init(_ name: String, in space: SpaceAddress) {
        self.space = space
        self.name = name
    }

    /// The id it has in the cluster.
    public var id: VirtualActorID { .owned(by: space, "conversation", name) }

    /// The conversation's own actor `id` is: none for another actor's.
    public init?(_ id: VirtualActorID) {
        guard let owned = id.owned, owned.kind == "conversation" else { return nil }
        self.init(owned.name, in: owned.space)
    }

    public var description: String { "\(space.name)/\(name)" }
}

/// What one of a space's people may follow of it: its objects, or its tasks. What the space tells
/// them is that one of these changed; what it is then, each reads as they may see it.
public enum SpaceTopic: Hashable, Codable, Sendable {
    case objects
    case tasks
    /// What waits for its admins' answer.
    case requests
    /// Its people, and their groups.
    case people
    /// Its bots, and which is its main.
    case bots
    /// Its integrations, and how each runs.
    case integrations
}

/// An actor's reference, kept as plain data: what reaches it again on any node, after any restart,
/// as a reference to a virtual actor carries how it's started. Read back through the cluster that
/// wrote it.
public struct StoredReference: Codable, Sendable, Hashable {
    /// Which serializer wrote it, and what type it says it holds: its manifest's parts.
    let serializer: UInt32
    let hint: String?
    let bytes: Data

    /// `id`, as `system` writes it.
    public init(_ id: ClusterSystem.ActorID, on system: ClusterSystem) throws {
        let serialized = try system.serialization.serialize(id)
        serializer = serialized.manifest.serializerID.value
        hint = serialized.manifest.hint
        bytes = serialized.buffer.readData()
    }

    /// The id it keeps, as `system` reads it.
    public func id(on system: ClusterSystem) throws -> ClusterSystem.ActorID {
        let manifest = Serialization.Manifest(
            serializerID: Serialization.SerializerID(integerLiteral: serializer), hint: hint)
        return try system.serialization.deserialize(
            as: ClusterSystem.ActorID.self, from: .data(bytes), using: manifest)
    }
}

/// A node's spaces, as what a space owns reaches its own: a conversation, a bot in one, an object.
/// Each knows which space is its own from its id, and can't name what a space is: the node gives
/// it this as it's made, and it asks.
public struct Spaces: Sendable {
    private let reach: @Sendable (SpaceAddress, ClusterSystem) async throws -> StoredReference

    /// Spaces reached as `reach` reaches the one at an address.
    public init(reach: @escaping @Sendable (SpaceAddress, ClusterSystem) async throws -> StoredReference) {
        self.reach = reach
    }

    /// What reaches the space at `address`, wherever and whenever it runs.
    public func space(at address: SpaceAddress, on system: ClusterSystem) async throws -> StoredReference {
        try await reach(address, system)
    }

    /// What reaches the space the conversation at `conversation` is in.
    public func space(of conversation: ConversationAddress, on system: ClusterSystem) async throws -> StoredReference {
        try await reach(conversation.space, system)
    }
}

extension StoredReference {
    /// The space this is a reference to, as `system` reads it: refused for any other actor's.
    public func space(on system: ClusterSystem) throws -> SpaceAddress {
        guard let virtual = try id(on: system).virtualActorID, let space = SpaceAddress(virtual) else {
            throw NotASpaceReference()
        }
        return space
    }
}

/// A stored reference that isn't to a space.
public struct NotASpaceReference: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    public init() {}

    public var description: String { "this reference isn't to a space" }
}

/// What a participant is doing now, in a conversation, as it says while it does it: told to whoever
/// reads it, never kept, and never said in the conversation.
public struct ParticipantStatus: Hashable, Codable, Sendable {
    public enum Doing: Hashable, Codable, Sendable {
        /// Nothing, now.
        case idle
        case thinking
        case typing
        /// Something it says, such as the tool it's using.
        case working(String)
    }

    /// The conversation it's doing it in.
    public let place: ConversationAddress
    public let doing: Doing

    public init(_ doing: Doing, in place: ConversationAddress) {
        self.doing = doing
        self.place = place
    }
}
