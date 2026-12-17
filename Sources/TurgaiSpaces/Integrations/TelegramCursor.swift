import Distributed
import DistributedCluster
import EventSourcing
import TurgaiCalls
import TurgaiConversations
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// How far a Telegram integration has read its bot's updates: Telegram's offset after the last one
/// it took.
public enum TelegramOffset: Codable, Sendable, Equatable, Hashable {
    case beginning
    case after(Int64)

    /// The offset to read from next: none from the beginning.
    public var next: Int64? {
        guard case .after(let offset) = self else { return nil }
        return offset
    }
}

/// What a Telegram integration keeps: how far it has read, and the chats it has talked in, so what
/// they do by themselves reaches them after a restart.
public struct TelegramCursorState: Codable, Sendable, Equatable {
    public fileprivate(set) var offset: TelegramOffset = .beginning
    /// Its chats talked in, the first first.
    public fileprivate(set) var chats: [ConversationID] = []
}

/// What a Telegram integration keeps happening: it read its bot's updates up to an offset, or one of
/// its chats was talked in for the first time.
public enum TelegramCursorEvent: Codable, Sendable, Equatable {
    case advanced(Int64)
    case talkedIn(ConversationID)
}

/// Where a space's Telegram integration keeps how far it has read, so a restart reads on from there:
/// its integration's, scoped by its space.
@EventSourced
@VirtualActor
public distributed actor TelegramCursor {
    public typealias ActorSystem = ClusterSystem
    public typealias Event = TelegramCursorEvent
    public typealias State = TelegramCursorState

    public var state = TelegramCursorState()

    public let snapshotting: Snapshotting<TelegramCursorEvent, TelegramCursorState> = .every(
        numberOfEvents: 100, retention: .keepLast(1))

    /// It sleeps whenever no one uses it: how far its integration has read is in its journal.
    public func shouldDeactivate() async -> Bool { true }

    /// The cursor of the integration its id names, of the space that owns it:
    /// `/space/S/integration/I/cursor/telegram`.
    public init(actorSystem: ClusterSystem, id: VirtualActorID) async throws {
        guard let steps = id.steps, steps.count == 3, steps[1].kind == "integration", steps[2].kind == "cursor",
            let integration = IntegrationID(steps[1].name)
        else { throw NotAnIntegrationsRun(id: id) }
        let space = try SpaceID(of: id)
        self.actorSystem = actorSystem
        try await actorSystem.journal.register(
            actor: self,
            with: "turgai-telegram-cursor-\(space.rawValue.uuidString)/\(integration)")
    }

    /// The cursor of `integration`, one of `space`'s.
    public static func identified(by integration: IntegrationID, of space: SpaceID, on actorSystem: ClusterSystem)
        async throws -> TelegramCursor
    {
        try await actorSystem.virtualActors.getActor(
            identifiedBy: VirtualActorID(
                "cursor", "telegram", in: .owned(by: space.address, "integration", integration.description)))
    }

    /// How far it has read.
    public distributed func offset() -> TelegramOffset {
        state.offset
    }

    /// Its chats talked in, the first first.
    public distributed func chats() -> [ConversationID] {
        state.chats
    }

    /// Read up to `offset`: nothing changes when it's read that far already.
    public distributed func advance(to offset: Int64) async throws {
        try await emit { state in
            if case .after(let current) = state.offset, current >= offset { return ([], ()) }
            return ([.advanced(offset)], ())
        }
    }

    /// `chat` talked in: one of its chats from now on.
    public distributed func talked(in chat: ConversationID) async throws {
        try await emit { state in (state.chats.contains(chat) ? [] : [.talkedIn(chat)], ()) }
    }

    public func handleEvent(_ event: TelegramCursorEvent) {
        switch event {
        case .advanced(let offset): state.offset = .after(offset)
        case .talkedIn(let chat): state.chats.append(chat)
        }
    }
}
