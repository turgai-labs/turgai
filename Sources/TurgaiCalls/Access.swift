/// How far someone may go with a thing, an object or an exact request: writing includes reading.
public enum AccessLevel: Int, Codable, Sendable, Comparable {
    /// Using it: calling an object's actions, or running an exact request.
    case read
    /// Changing it, and who may do what with it: deciding for it.
    case write

    public static func < (lhs: AccessLevel, rhs: AccessLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Whom a line of a thing's access is for.
public enum Audience: Hashable, Codable, Sendable {
    /// Anyone at all.
    case everyone
    /// Whoever a call says is in a group of the space.
    case group(SpaceAddress, GroupID)
    /// Whoever a call says may answer what's asked of the space: who decides for it.
    case deciders(of: SpaceAddress)
    /// One person, in whichever space they come in through.
    case person(UserAddress)
    /// An actor: when it's the one calling directly, or the one that asked.
    case actor(CallActor)

    /// The one `asker` is: a person, or an actor.
    public init(_ asker: Party) {
        switch asker {
        case .person(let person): self = .person(person)
        case .actor: self = .actor(.virtual(asker.actorID))
        }
    }

    /// Whether a call on behalf of `scope` is for this audience.
    func includes(_ scope: CallScope) -> Bool {
        switch self {
        case .everyone: true
        case .group(let space, let group): space == scope.space && scope.groups.contains(group)
        case .deciders(let space): space == scope.space && scope.permissions.requests != nil
        case .person(let person): person == scope.person
        case .actor(let actor): scope.person == nil && actor == .virtual(scope.asker.actorID)
        }
    }
}

/// Who may read a thing, an object or an exact request, and who may write it: one level for each
/// audience it's shared with.
public struct Access: Hashable, Codable, Sendable {
    public private(set) var levels: [Audience: AccessLevel]

    /// What a space decides for: whoever may answer what's asked of it, which no one else uses
    /// until they share it.
    public init(decidedBy space: SpaceAddress) {
        levels = [.deciders(of: space): .write]
    }

    /// A new object's access: its maker's alone, a person or an actor.
    public init(madeBy maker: Party) {
        levels = [Audience(maker): .write]
    }

    /// Something another actor's code made: only that actor, which holds it, may use or change it.
    /// People reach it through its holder.
    public init(heldBy holder: CallActor) {
        levels = [.actor(holder): .write]
    }

    /// Read by everyone and written by no one: what a built-in object and an agent allow, until
    /// whoever runs the node, and whoever made the agent, are known.
    public static let readByEveryone = Access(levels: [.everyone: .read])

    private init(levels: [Audience: AccessLevel]) {
        self.levels = levels
    }

    /// How far a call on behalf of `scope` may go, if at all.
    public func level(for scope: CallScope) -> AccessLevel? {
        levels.filter { (line: (key: Audience, value: AccessLevel)) -> Bool in line.key.includes(scope) }.values.max()
    }

    /// How far the actor `caller` may go when it calls directly, if at all.
    public func level(for caller: CallActor) -> AccessLevel? {
        [levels[.actor(caller)], levels[.everyone]].compactMap { $0 }.max()
    }

    /// Whether work for `scope`, calling through the actor `caller`, may go as far as `level`:
    /// whoever asked may, or the actor calling directly may.
    public func allows(_ scope: CallScope, calledBy caller: CallActor?, _ level: AccessLevel) -> Bool {
        if allows(scope, level) { return true }
        guard let caller, let callerLevel = self.level(for: caller) else { return false }
        return callerLevel >= level
    }

    /// Whether a call on behalf of `scope` may go as far as `level`.
    public func allows(_ scope: CallScope, _ level: AccessLevel) -> Bool {
        self.level(for: scope).map { $0 >= level } ?? false
    }

    /// The access after `audience` is given `level`, or nothing at all.
    public func sharing(with audience: Audience, _ level: AccessLevel?) -> Access {
        var next = self
        next.levels[audience] = level
        return next
    }
}

/// A call that may not go as far as it asked with a thing: reading it, or writing it. While whoever
/// decides is asked, with the request that waits for them.
public struct NotAllowed: Error, Codable, Equatable, Sendable, CustomStringConvertible {
    public let level: AccessLevel
    public let pending: PendingRequest?

    public init(_ level: AccessLevel, pending: PendingRequest? = nil) {
        self.level = level
        self.pending = pending
    }

    public var description: String {
        switch level {
        case .read: "Not allowed to read this object."
        case .write: "Not allowed to write this object."
        }
    }
}
