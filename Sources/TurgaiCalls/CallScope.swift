import TurgaiEssentials

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A group of a space's people, by the name the space gave it: unique in its space, and never
/// changed, so whatever's shared with it stays shared with it.
public struct GroupID: Hashable, Codable, Sendable, CustomStringConvertible {
    public static let maximumLength = 80

    public let rawValue: String

    /// The group `written` names, without the space around it: none when there's nothing, or too much.
    public init?(_ written: String) {
        let name = written.trimmed()
        guard !name.isEmpty, name.count <= Self.maximumLength else { return nil }
        self.rawValue = name
    }

    private init(known name: String) {
        self.rawValue = name
    }

    /// The group every space is made with, which whoever joins it is in.
    public static let members = GroupID(known: "members")
    /// The group every space is made with, which a guest coming into it is in: allowed nothing,
    /// unless its admins allow the group something.
    public static let guests = GroupID(known: "guests")

    public var description: String { rawValue }
}

/// What may be done in a space: in each of its parts, how far, or nothing at all.
public struct Permissions: Hashable, Codable, Sendable {
    /// Its people: seeing who's in it, or also managing them: inviting, removing, placing in groups.
    public enum People: Int, Hashable, Codable, Sendable, Comparable {
        case see, manage
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Its bots: using them, or also configuring them.
    public enum Bots: Int, Hashable, Codable, Sendable, Comparable {
        case use, configure
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// What's asked of it: answering, or also running any exact request without asking.
    public enum Requests: Int, Hashable, Codable, Sendable, Comparable {
        case answer, runAny
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// The tasks kept in it: seeing everyone's, or also changing them.
    public enum Tasks: Int, Hashable, Codable, Sendable, Comparable {
        case see, manage
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var people: People?
    public var bots: Bots?
    public var requests: Requests?
    public var tasks: Tasks?
    /// Configuring its integrations.
    public var integrations: Bool
    /// Deleting anyone's conversation in it.
    public var deleteConversations: Bool
    /// Naming and archiving it, and making its groups, what they may do, and its admins.
    public var configureSpace: Bool

    public init(
        people: People? = nil, bots: Bots? = nil, requests: Requests? = nil, tasks: Tasks? = nil,
        integrations: Bool = false, deleteConversations: Bool = false, configureSpace: Bool = false
    ) {
        self.people = people
        self.bots = bots
        self.requests = requests
        self.tasks = tasks
        self.integrations = integrations
        self.deleteConversations = deleteConversations
        self.configureSpace = configureSpace
    }

    /// Nothing at all: taking part only in one's own conversations.
    public static let none = Permissions()

    /// Everything: what a space's admins may.
    public static let all = Permissions(
        people: .manage, bots: .configure, requests: .runAny, tasks: .manage, integrations: true,
        deleteConversations: true, configureSpace: true)

    /// What whoever's in the members group may, as a space is made: see its people and use its bots.
    public static let members = Permissions(people: .see, bots: .use)

    /// Everything either may: in each part, the further of the two. How several groups add up.
    public func union(_ other: Permissions) -> Permissions {
        func further<Level: Comparable>(_ one: Level?, _ another: Level?) -> Level? {
            switch (one, another) {
            case (let one?, let another?): Swift.max(one, another)
            case (let one?, nil): one
            case (nil, let another): another
            }
        }
        return Permissions(
            people: further(people, other.people), bots: further(bots, other.bots),
            requests: further(requests, other.requests), tasks: further(tasks, other.tasks),
            integrations: integrations || other.integrations,
            deleteConversations: deleteConversations || other.deleteConversations,
            configureSpace: configureSpace || other.configureSpace)
    }
}

/// Who a piece of work is for, and what they may do: whoever asked, one of a space's people or one
/// of its own actors, in that space, with what they may do there, the groups they're in, and the
/// exact requests it shares with them, as the space says when the work starts. Everything the work
/// calls has them, and nothing keeps them after it.
public struct CallScope: Hashable, Codable, Sendable {
    public let asker: Party
    public let space: SpaceAddress
    public let permissions: Permissions
    /// The groups they're in, whom what's shared with a group reaches: an admin is in every one.
    public let groups: Set<GroupID>
    /// What's shared with them besides what they may do: each grant, whatever request it covers.
    public let granted: Set<Grant>
    /// The exact requests allowed them once, for this scope.
    public let allowedOnce: Set<ExactRequest>

    /// The person who asked, when a person did.
    public var person: UserAddress? { asker.person }

    public init(
        _ person: UserAddress, in space: SpaceAddress, may permissions: Permissions, groups: Set<GroupID>,
        granted: Set<Grant>, allowedOnce: Set<ExactRequest>
    ) {
        self.init(
            .person(person), in: space, may: permissions, groups: groups, granted: granted, allowedOnce: allowedOnce)
    }

    public init(
        _ asker: Party, in space: SpaceAddress, may permissions: Permissions, groups: Set<GroupID>,
        granted: Set<Grant>, allowedOnce: Set<ExactRequest>
    ) {
        self.asker = asker
        self.space = space
        self.permissions = permissions
        self.groups = groups
        self.granted = granted
        self.allowedOnce = allowedOnce
    }

    /// Whether exactly `request` runs in this scope: anyone's who may run any, anyone's a grant
    /// shared with them covers, and anyone's allowed it once.
    /// The same, with `requests` allowed once besides: what a call that waited for them has when
    /// they're allowed once.
    public func allowingOnce(_ requests: Set<ExactRequest>) -> CallScope {
        CallScope(
            asker, in: space, may: permissions, groups: groups, granted: granted,
            allowedOnce: allowedOnce.union(requests))
    }

    public func allows(_ request: ExactRequest) -> Bool {
        permissions.requests == .runAny || granted.contains(Grant(covering: request))
            || allowedOnce.contains(request)
    }
}
