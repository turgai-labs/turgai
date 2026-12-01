import TurgaiEssentials
import TurgaiPeople

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Whether a space is in use. Archived, it's kept to be read, and nothing new happens in it.
public enum SpaceStatus: String, Hashable, Codable, Sendable {
    case active
    case archived
}

/// A set with one element at least.
public struct NonEmptySet<Element: Hashable & Sendable>: Hashable, Sendable {
    public private(set) var elements: Set<Element>

    /// `first`, and `rest` besides.
    public init(_ first: Element, _ rest: Set<Element> = []) {
        elements = rest.union([first])
    }

    /// `elements`, unless there are none.
    public init?(_ elements: Set<Element>) {
        guard !elements.isEmpty else { return nil }
        self.elements = elements
    }

    public func contains(_ element: Element) -> Bool { elements.contains(element) }
    public var count: Int { elements.count }

    /// With `element` too.
    public func inserting(_ element: Element) -> Self {
        var next = self
        next.elements.insert(element)
        return next
    }

    /// Without `element`: none when it was the only one.
    public func removing(_ element: Element) -> Self? {
        Self(elements.subtracting([element]))
    }
}

extension NonEmptySet: Codable where Element: Codable {
    public init(from decoder: any Decoder) throws {
        let elements = try decoder.singleValueContainer().decode(Set<Element>.self)
        guard let set = Self(elements) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "An empty set"))
        }
        self = set
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(elements)
    }
}

/// What a space is called, as the people who made it named it: some words, at most 80 letters.
public struct SpaceName: Hashable, Codable, Sendable, CustomStringConvertible {
    public static let maximumLength = 80

    public let rawValue: String

    /// The name `written`, without the space around it: none when there's nothing, or too much.
    public init?(_ written: String) {
        let name = written.trimmed()
        guard !name.isEmpty, name.count <= Self.maximumLength else { return nil }
        self.rawValue = name
    }

    public var description: String { rawValue }
}

public struct SpaceInviteID: Hashable, Codable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

/// An invite's token as a space keeps it: only its hash, so nothing kept lets anyone in.
public struct SpaceInviteHash: Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

/// How long an invite works, as whoever made it chose: until it's used, or until a time.
public enum SpaceInviteLifetime: Hashable, Codable, Sendable {
    case untilUsed
    case until(Date)
}

/// An open invite to a space: one person's way in, once.
public struct SpaceInvite: Hashable, Codable, Sendable {
    public let id: SpaceInviteID
    public let hash: SpaceInviteHash
    /// The admin who made it.
    public let by: UserID
    public let lifetime: SpaceInviteLifetime

    public init(id: SpaceInviteID = SpaceInviteID(), hash: SpaceInviteHash, by: UserID, lifetime: SpaceInviteLifetime) {
        self.id = id
        self.hash = hash
        self.by = by
        self.lifetime = lifetime
    }

    /// Whether it still works at `now`.
    public func works(at now: Date) -> Bool {
        switch lifetime {
        case .untilUsed: true
        case .until(let end): now < end
        }
    }
}
