/// How the signed-in person arranges what they see, the same wherever they're signed in. Every part
/// is optional: what's sent to change them sets only what changes, and a part a client doesn't know
/// yet is left as it is.
public struct Preferences: Codable, Hashable, Sendable {
    /// Each space's pages in the order the person put them; pages not in it come after, as listed.
    public var pageOrder: [SpaceID: [MadeObjectID]]?
    /// What speaking over a bot does while they talk with it: none until they choose, which is as
    /// ``SpeakingOver/interrupts``.
    public var speakingOver: SpeakingOver?

    public init(pageOrder: [SpaceID: [MadeObjectID]]? = nil, speakingOver: SpeakingOver? = nil) {
        self.pageOrder = pageOrder
        self.speakingOver = speakingOver
    }
}

/// What becomes of a bot's answer when the person speaks while it's being given, as they talk with
/// it.
public enum SpeakingOver: String, Codable, CaseIterable, Hashable, Sendable {
    /// The bot stops speaking, and what they say goes to it at once: they cut in, as on a phone call.
    case interrupts
    /// The bot goes on speaking, and what they say goes to it at once, into the answer it's giving:
    /// both talk, as people do.
    case joins
    /// The bot finishes what it's saying, and what they said goes to it after: they wait their turn.
    case waits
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
