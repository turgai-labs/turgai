/// How the signed-in person arranges what they see, the same wherever they're signed in. Every part
/// is optional: what's sent to change them sets only what changes, and a part a client doesn't know
/// yet is left as it is.
public struct Preferences: Codable, Hashable, Sendable {
    /// Each space's pages in the order the person put them; pages not in it come after, as listed.
    public var pageOrder: [SpaceID: [MadeObjectID]]?

    public init(pageOrder: [SpaceID: [MadeObjectID]]? = nil) {
        self.pageOrder = pageOrder
    }
}

/// A space's id as a key, so what's kept per space is an object keyed by the space's id.
extension SpaceID: CodingKeyRepresentable {
    public var codingKey: any CodingKey { Key(stringValue: rawValue) }

    public init?<T: CodingKey>(codingKey: T) {
        self.init(rawValue: codingKey.stringValue)
    }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }

        init(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            nil
        }
    }
}
