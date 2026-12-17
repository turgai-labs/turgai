import DistributedCluster
import Hail
import TurgaiConversations

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A page of what's been said in a conversation, as one in it reads it back: each thing said with
/// who said it, by name, when they're named; and the first message of the page, when something
/// was said before it.
public struct SaidPage: Hashable, Codable, Sendable {
    public struct Said: Hashable, Codable, Sendable {
        public let from: String?
        public let text: String
        public let at: Date

        public init(from: String?, text: String, at: Date) {
            self.from = from
            self.text = text
            self.at = at
        }
    }

    public let said: [Said]
    public let earlier: MessageID?

    public init(said: [Said], earlier: MessageID?) {
        self.said = said
        self.earlier = earlier
    }
}

/// What's been said in a bot's conversation, as pages its agent opens: the last messages, from a
/// link it always has, and from each page a link to the one before it, while something was said
/// before. Read as the bot, which is in the conversation.
public struct ConversationHistory: ToolPages {
    let actorSystem: ClusterSystem
    let space: SpaceID
    let conversation: ConversationID
    let reader: Participant

    /// How many messages a page shows.
    static let pageSize = 20

    public init(of conversation: ConversationID, in space: SpaceID, for reader: Participant, on actorSystem: ClusterSystem) {
        self.actorSystem = actorSystem
        self.space = space
        self.conversation = conversation
        self.reader = reader
    }

    /// The link a turn has: going there shows the last of what was said.
    public static var link: ToolPageLink {
        ToolPageLink(
            name: "conversation_history",
            description: "If the context isn't clear, you can check the conversation's history.",
            address: address(before: nil))
    }

    /// Where the page of what was said before the message `before` is, or of the last said.
    static func address(before: MessageID?) -> ToolPageAddress {
        ToolPageAddress(rawValue: before.map { "\(root)/before/\($0.rawValue.uuidString)" } ?? root)
    }

    private static let root = "conversation/history"

    /// The message the page at `address` shows what was said before: none for the last said. Not
    /// one of its pages, when it's neither.
    private static func before(_ address: ToolPageAddress) -> MessageID?? {
        if address.rawValue == root { return .some(nil) }
        let prefix = root + "/before/"
        guard address.rawValue.hasPrefix(prefix), let id = UUID(uuidString: String(address.rawValue.dropFirst(prefix.count)))
        else { return nil }
        return .some(MessageID(rawValue: id))
    }

    public func open(_ address: ToolPageAddress) async throws(ToolPageUnavailable) -> ToolPage {
        guard let before = Self.before(address) else { throw .gone }
        let page: SaidPage
        do {
            page = try await Space.identified(by: space, on: actorSystem)
                .said(in: conversation, before: before, limit: Self.pageSize, for: reader)
        } catch {
            throw .unreachable("\(error)")
        }
        let lines = page.said.map { said in
            "[\(said.at.formatted(.iso8601))] \(said.from ?? "Someone"): \(said.text)"
        }
        let earlier = page.earlier.map { first in
            ToolPageLink(
                name: "earlier_messages", description: "What was said before these.",
                address: Self.address(before: first))
        }
        return .text(
            lines.isEmpty ? "Nothing was said before this." : lines.joined(separator: "\n"),
            links: earlier.map { [$0] } ?? [])
    }
}
