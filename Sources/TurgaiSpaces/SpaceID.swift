public import DistributedCluster
public import TurgaiCalls
import AttributedCalls
public import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A space's own identity: minted when the space is made, and only ever given by whoever holds it,
/// never worked out from anything else.
public struct SpaceID: Hashable, Codable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

extension SpaceID {
    /// The space the actor `id` is, or is in, as its id says: the space whose own actor it is, or
    /// that owns it. Refused for an id that says neither.
    public init(of id: VirtualActorID) throws(SpaceIDError) {
        guard let address = SpaceAddress(id) ?? id.owner.flatMap(SpaceAddress.init) else { throw .inNoSpace(id) }
        try self.init(address)
    }

    /// Its own actor, as calls know it: what owns everything in it.
    public var address: SpaceAddress { SpaceAddress(rawValue.uuidString) }

    /// The space whose own actor `address` is: refused when it names none.
    public init(_ address: SpaceAddress) throws(SpaceIDError) {
        guard let id = UUID(uuidString: address.name) else { throw .unreadable(address) }
        self.init(rawValue: id)
    }
}

extension SpaceID {
    /// What reaches the space wherever and whenever it runs, kept as data: what its things are
    /// started with.
    public func reference(on system: ClusterSystem) async throws -> StoredReference {
        try StoredReference(try await Space.identified(by: self, on: system).id, on: system)
    }
}

/// Why an address gives no space's id.
public enum SpaceIDError: Error, Equatable, Sendable, CustomStringConvertible {
    /// Its name is no space's id.
    case unreadable(SpaceAddress)
    /// It's neither a space's own actor nor one a space owns.
    case inNoSpace(VirtualActorID)

    public var description: String {
        switch self {
        case .unreadable(let address): "`\(address)`'s name is no space's id"
        case .inNoSpace(let id): "`\(id)` is no space's own actor, and no space owns it"
        }
    }
}
