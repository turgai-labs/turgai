public import TurgaiCalls

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

public struct ChannelID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: String) {
        self.init(rawValue: rawValue)
    }

    /// Identifies one configured integration of a provider. This keeps two
    /// Telegram bots serving the same external chat in separate conversations.
    public init(provider: String, instanceID: String) {
        self.rawValue = "\(provider)/\(instanceID)"
    }

    public var providerName: String {
        String(rawValue.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)[0])
    }

    public var instanceID: String {
        let parts = rawValue.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return "" }
        return String(parts[1])
    }
}

public struct ExternalConversationAddress: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: String) {
        self.init(rawValue: rawValue)
    }
}

public struct ConversationID: Hashable, Codable, Sendable {
    public let channel: ChannelID
    public let externalAddress: ExternalConversationAddress

    public init(
        channel: ChannelID,
        externalAddress: ExternalConversationAddress
    ) {
        self.channel = channel
        self.externalAddress = externalAddress
    }

    public init?(stableKey: String) {
        guard let separator = stableKey.firstIndex(of: ":") else {
            return nil
        }

        let channel = String(stableKey[..<separator])
        let addressStart = stableKey.index(after: separator)
        let externalAddress = String(stableKey[addressStart...])
        guard !channel.isEmpty, !externalAddress.isEmpty else {
            return nil
        }

        self.init(
            channel: ChannelID(channel),
            externalAddress: ExternalConversationAddress(externalAddress)
        )
    }

    public var stableKey: String {
        "\(channel.rawValue):\(externalAddress.rawValue)"
    }

}

/// A message's id in the channel it came through, as the channel names it: what the channel finds
/// it by again.
public struct ChannelMessageID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

/// A conversation is known to calls by its actor's address, the one mapping both ways.
extension ConversationID {
    /// Its address in `space`: its actor's, named by its key.
    public func address(in space: SpaceAddress) -> ConversationAddress {
        ConversationAddress(stableKey, in: space)
    }

    /// The conversation whose address `address` is.
    public init(_ address: ConversationAddress) throws(ConversationIDError) {
        guard let id = ConversationID(stableKey: address.name) else { throw .unreadable(address) }
        self = id
    }
}

/// Why an address gives no conversation's id.
public enum ConversationIDError: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    /// Its name is no conversation's key.
    case unreadable(ConversationAddress)

    public var description: String {
        switch self {
        case .unreadable(let address): "`\(address)`'s name is no conversation's key"
        }
    }
}
