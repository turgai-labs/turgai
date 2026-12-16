import Distributed
import DistributedCluster
import DistributedActorSequence
import EventSourcing
import TurgaiCalls
import TurgaiConversations
import TurgaiMemory
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Durable state owned by one Turgai user.
///
/// This is intentionally made only from Turgai domain values. Telegram users,
/// Telegram profile fields, and other provider models stay in their channel
/// adapters and are never persisted here.
public struct UserRecord: Codable, Sendable, Equatable {
    public let userID: UserID
    public private(set) var memory: Memory
    /// The spaces they're in, the first joined first.
    public private(set) var spaces: [SpaceAddress] = []
    /// The conversations they're in, the one something was last said in first.
    public private(set) var conversations: [ConversationAddress] = []

    /// What a new person has: nothing remembered, and remembering on, unless they're a guest; in no
    /// space and no conversation.
    public init(userID: UserID) {
        self.userID = userID
        self.memory = Memory(remembering: userID.isGuest ? .off : .on)
    }

    public mutating func apply(_ event: UserEvent) {
        switch event {
        case .memory(let event):
            memory.apply(event)
        case .joined(let space):
            if !spaces.contains(space) { spaces.append(space) }
        case .left(let space):
            spaces.removeAll { $0 == space }
        case .inConversation(let conversation), .saidIn(let conversation):
            conversations.removeAll { $0 == conversation }
            conversations.insert(conversation, at: 0)
        case .outOfConversation(let conversation):
            conversations.removeAll { $0 == conversation }
        }
    }

    /// What they're told of a space they're `in` or not: nothing when that's so already.
    func being(_ in: Bool, in space: SpaceAddress) -> [UserEvent] {
        spaces.contains(space) == `in` ? [] : [`in` ? .joined(space) : .left(space)]
    }

    /// What they're told of a conversation they're `in` or not: nothing when that's so already.
    func being(_ in: Bool, in conversation: ConversationAddress) -> [UserEvent] {
        conversations.contains(conversation) == `in`
            ? [] : [`in` ? .inConversation(conversation) : .outOfConversation(conversation)]
    }

    /// Something said in `conversation`, one of theirs: it's first in their list. Nothing for one
    /// that's first already, or not theirs.
    func said(in conversation: ConversationAddress) -> [UserEvent] {
        conversations.first == conversation || !conversations.contains(conversation) ? [] : [.saidIn(conversation)]
    }
}

/// What one pass reads of one of their conversations, and its latest exchange when it was taken.
public struct MemoryExtractionSnapshot: Codable, Sendable {
    public let input: ExtractionInput
    /// Its latest exchange, when it was taken.
    public let latestObservationSourceID: MemorySourceID?
}

public enum ExtractionOutcome: Codable, Sendable, Equatable {
    /// The messages are read: what changed in their memory, and what didn't and why.
    case committed(changes: [MemoryFactEvent], rejected: [MemoryRejection])
    case stale
    case alreadyHandled
}

/// What a person does with what's remembered about them.
public enum MemoryCommand: Codable, Sendable, Equatable {
    /// One remembered fact forgotten.
    case forget(MemoryFactID)
    /// Everything remembered forgotten.
    case forgetEverything
    /// What they say kept for their memory from now on, or not.
    case remember(Remembering)
}

/// What a memory command changed.
public enum MemoryChange: Codable, Sendable, Equatable {
    /// So many remembered facts forgotten: none when there was nothing to forget.
    case forgot(facts: Int)
    /// Whether what they say is kept, now.
    case remembering(Remembering)
}

/// Events in one person's journal: what they remember, and the spaces and conversations they're in.
public enum UserEvent: Codable, Sendable, Equatable {
    case memory(MemoryEvent)
    /// They're in `space` now.
    case joined(SpaceAddress)
    /// They're no longer in `space`.
    case left(SpaceAddress)
    /// They're in `conversation` now.
    case inConversation(ConversationAddress)
    /// Something was said in `conversation`, one of theirs.
    case saidIn(ConversationAddress)
    /// They're no longer in `conversation`, or it was deleted.
    case outOfConversation(ConversationAddress)
}

/// A durable user aggregate. The actor is deliberately provider-neutral: a
/// Telegram adapter resolves a Telegram participant to `UserID` and links it
/// here, but the actor never imports Telegram types.
@EventSourced
@VirtualActor
@DistributedSequence
public distributed actor User {
    public typealias Event = UserEvent
    /// What they're doing, as their apps say: whoever shows them in a conversation reads it.
    public typealias Element = ParticipantStatus
    public typealias ActorSystem = ClusterSystem
    public typealias State = UserRecord
    public typealias Dependency = Config

    public struct Config: Codable, Sendable {
        public let userID: UserID

        public init(userID: UserID) {
            self.userID = userID
        }
    }

    public var state: UserRecord

    public let snapshotting: Snapshotting<UserEvent, UserRecord> = .every(
        numberOfEvents: 50,
        retention: .keepLast(2)
    )

    private let userID: UserID
    /// Their live connections, one each place they're connected, as swift-chat's participants
    /// are, each with what it follows: told each change of that.
    private var connections: [UserConnection: Set<UserTopic>] = [:]
    /// The last change going out to them, each next one told after it.
    private var telling: Task<Void, Never>?
    /// How they arrange what they see, kept by an actor of its own that only they reach.
    private let preferences: UserPreferences

    public init(actorSystem: ClusterSystem, dependency: Config) async throws {
        self.actorSystem = actorSystem
        self.userID = dependency.userID
        self.state = UserRecord(userID: dependency.userID)
        self.preferences = try await UserPreferences(actorSystem: actorSystem, of: dependency.userID)
        try await actorSystem.journal.register(
            actor: self,
            with: Self.persistenceID(for: dependency.userID)
        )
    }

    public static func actorID(for userID: UserID) -> VirtualActorID {
        userID.actor.id
    }

    public static func persistenceID(for userID: UserID) -> String {
        persistencePrefix + userID.key
    }

    private static let persistencePrefix = "turgai-user-"

    public static func identified(
        by userID: UserID,
        on actorSystem: ClusterSystem
    ) async throws -> User {
        try await actorSystem.virtualActors.getActor(
            identifiedBy: actorID(for: userID),
            dependency: Config(userID: userID)
        )
    }

    /// Records a completed exchange once, keyed by its source message.
    /// Replayed turns cannot duplicate the evidence used by extraction.
    public distributed func recordObservation(_ observation: MemoryObservation) async throws {
        guard state.memory.accepts(observation),
            !state.memory.containsObservation(for: observation.sourceID)
        else { return }
        try await emit(event: .memory(.observationRecorded(observation)))
    }

    /// Reads `proposal`, made from `input`, into their memory, and journals what it decided: stale
    /// when something new was said in the conversation since `input` was taken.
    public distributed func commitExtraction(
        _ input: ExtractionInput,
        proposal: MemoryProposal,
        expectedLatestSourceID: MemorySourceID
    ) async throws -> ExtractionOutcome {
        guard state.memory.latestObservation(in: input.conversation)?.sourceID == expectedLatestSourceID else {
            return .stale
        }
        switch state.memory.reading(proposal, of: input) {
        case .stale:
            return .stale
        case .alreadyRead:
            return .alreadyHandled
        case .read(let commit, let rejected):
            try await emit(event: .memory(.extractionCommitted(commit)))
            if !commit.changes.isEmpty { tell(.memory) }
            // `emit` persists and applies the event, but it suspends. A
            // reentrant `/forget` may therefore have established a newer
            // generation before this method resumes. Do not report a commit
            // that the current projection no longer contains.
            guard state.memory.generation == commit.generation,
                state.memory.readThrough[commit.conversation] == commit.readThrough
            else {
                return .stale
            }
            return .committed(changes: commit.changes, rejected: rejected)
        }
    }

    /// What a pass reads of `conversation`: its exchanges past its cursor, the last few before as
    /// context, and its latest exchange, to tell whether something new was said meanwhile.
    public distributed func extractionSnapshot(of conversation: MemoryConversation) -> MemoryExtractionSnapshot {
        MemoryExtractionSnapshot(
            input: ExtractionInput(
                conversation: conversation,
                earlier: state.memory.read(in: conversation, last: Self.contextExchanges),
                new: state.memory.unread(in: conversation),
                generation: state.memory.generation,
                existingFacts: state.memory.currentFacts()
            ),
            latestObservationSourceID: state.memory.latestObservation(in: conversation)?.sourceID
        )
    }

    /// How many of a conversation's exchanges read already a pass shows as context.
    private static let contextExchanges = 10

    /// Whether there's anything to recall: they remember, and something is remembered.
    public distributed func recallable() -> Bool {
        state.memory.remembering == .on && !state.memory.currentFacts().isEmpty
    }

    /// What's remembered about them, as they see it.
    public distributed func remembered() -> Remembered {
        state.memory.remembered
    }

    /// `command`, given by the person: what it changed.
    @discardableResult
    public distributed func handle(_ command: MemoryCommand) async throws -> MemoryChange {
        switch command {
        case .forget(let id):
            guard state.memory.currentFacts().contains(where: { $0.id == id }) else { return .forgot(facts: 0) }
            try await emit(event: .memory(.factForgotten(id)))
            tell(.memory)
            return .forgot(facts: 1)
        case .forgetEverything:
            // The journal remains intact: replay sees the clear boundary and starts a new generation.
            let count = state.memory.currentFacts().count
            try await emit(event: .memory(.cleared(at: Date())))
            tell(.memory)
            return .forgot(facts: count)
        case .remember(let remembering):
            if state.memory.remembering != remembering {
                try await emit(event: .memory(.rememberingChanged(remembering)))
                tell(.memory)
            }
            return .remembering(remembering)
        }
    }

    /// Whether what they say is kept for their memory.
    public distributed func currentRemembering() -> Remembering {
        state.memory.remembering
    }

    public distributed func memoryGeneration() -> MemoryGeneration {
        state.memory.generation
    }

    public distributed func currentRecord() -> UserRecord {
        state
    }

    /// How they arrange what they see.
    public distributed func currentPreferences() async throws -> Preferences {
        try await preferences.current()
    }

    /// `change`, set by them over their preferences: their connections that follow them are told.
    public distributed func setPreferences(_ change: Preferences) async throws {
        guard try await preferences.change(change) else { return }
        tell(.preferences)
    }

    public func handleEvent(_ event: UserEvent) {
        state.apply(event)
    }
}

// MARK: Their spaces and conversations, and who follows them

extension User {
    /// `connection`, one of theirs, following `topic` from now on, told each change: whether the
    /// person started following it, or another of their connections already did; and what it is now,
    /// for one of their own, where a space's or a conversation's says it itself. Followed again, it's
    /// what it is now again.
    public distributed func follow(_ topic: UserTopic, from connection: UserConnection) -> UserFollow {
        let following: PersonFollowing = follows(topic) ? .continues : .started
        connections[connection, default: []].insert(topic)
        let now: UserChange? =
            switch topic {
            case .spaces: .spaces(state.spaces)
            case .conversations: .conversations(state.conversations)
            case .memory: .memory
            case .preferences: .preferences
            case .space, .conversation: nil
            }
        return UserFollow(following: following, now: now)
    }

    /// `connection` no longer following `topic`: whether the person stopped following it, or
    /// another of their connections still does.
    @discardableResult
    public distributed func unfollow(_ topic: UserTopic, from connection: UserConnection) -> PersonFollowing {
        connections[connection]?.remove(topic)
        return follows(topic) ? .continues : .stopped
    }

    /// The spaces they're in, the first joined first.
    public distributed func spaces() -> [SpaceAddress] {
        state.spaces
    }

    /// The conversations they're in, the one something was last said in first.
    public distributed func conversations() -> [ConversationAddress] {
        state.conversations
    }

    /// `connection` closed: it follows nothing of theirs any more. What it followed that no other
    /// of their connections does.
    @discardableResult
    public distributed func disconnect(_ connection: UserConnection) -> Set<UserTopic> {
        let followed = connections.removeValue(forKey: connection) ?? []
        return followed.filter { !follows($0) }
    }

    /// Whether any of their connections follows `topic`.
    private func follows(_ topic: UserTopic) -> Bool {
        connections.values.contains { $0.contains(topic) }
    }

    /// It stays while anyone follows it.
    public func shouldDeactivate() async -> Bool { connections.isEmpty }

    /// They're doing what `doing` says in the conversation `place`, as one of their apps says: told to
    /// whoever reads them, and kept nowhere.
    public distributed func doing(_ doing: ParticipantStatus.Doing, in place: ConversationAddress) throws {
        try continuation.yield(ParticipantStatus(doing, in: place))
    }

    /// They're in `space` now, or not, as the space says: those following their spaces are told.
    public distributed func inSpace(_ space: SpaceAddress, _ in: Bool) async throws {
        try await emit { state in (state.being(`in`, in: space), ()) }
        tell(`in` ? .joined(space) : .left(space))
    }

    /// `space`, one of theirs, is listed differently, as it says: those following their spaces are
    /// told, and read it again.
    public distributed func relisted(_ space: SpaceAddress) async {
        tell(.relisted(space))
    }

    /// They're in `conversation` now, or not, as it says: those following their conversations are
    /// told.
    public distributed func inConversation(_ conversation: ConversationAddress, _ in: Bool) async throws {
        try await emit { state in (state.being(`in`, in: conversation), ()) }
        tell(`in` ? .joinedConversation(conversation) : .leftConversation(conversation))
    }

    /// Something was said in `conversation`, one of theirs: it's first in their list.
    public distributed func said(in conversation: ConversationAddress) async throws {
        try await emit { state in (state.said(in: conversation), ()) }
        tell(.said(conversation))
    }

    /// `conversation`, one of theirs, was deleted: it's no longer theirs.
    public distributed func deleted(_ conversation: ConversationAddress) async throws {
        try await emit { state in (state.being(false, in: conversation), ()) }
        tell(.deletedConversation(conversation))
    }

    /// `conversation`, one of theirs, is called something else: those following them read it again.
    public distributed func retitled(_ conversation: ConversationAddress) async {
        tell(.retitled(conversation))
    }

    /// `topic` of `space`, one of theirs, changed, as the space says: their connections that follow
    /// it are told. Whether any does: when none does, the space no longer tells them.
    public distributed func changed(_ topic: SpaceTopic, in space: SpaceAddress) -> Bool {
        guard follows(.space(space, topic)) else { return false }
        tell(.space(space, topic))
        return true
    }

    /// Their connections following what `change` is about told it, after what they were told
    /// before, and all at once: one that can't be told any more is gone. Whoever told it doesn't
    /// wait.
    func tell(_ change: UserChange) {
        let told = connections.filter { $0.value.contains(change.topic) }.map(\.key)
        guard !told.isEmpty else { return }
        let before = telling
        telling = Task {
            await before?.value
            let gone = await withTaskGroup(of: UserConnection?.self) { group in
                for connection in told {
                    group.addTask {
                        do {
                            try await connection.receive(change)
                            return nil
                        } catch {
                            return connection
                        }
                    }
                }
                var gone: [UserConnection] = []
                for await connection in group { if let connection { gone.append(connection) } }
                return gone
            }
            for connection in gone {
                connections[connection] = nil
                actorSystem.log.debug("A connection is gone", metadata: ["person": "\(userID)"])
            }
        }
    }
}

/// Whether the person follows a topic, as one of their connections starts or stops following it:
/// they started, the first of theirs to; they still do, through another; or they stopped, the last
/// of theirs did. Whoever keeps a topic's followers by person is told only as they start or stop.
public enum PersonFollowing: Hashable, Codable, Sendable {
    case started
    case continues
    case stopped
}

/// A topic followed by one of a person's connections: whether the person started following it, and
/// what it is now, for one of their own.
public struct UserFollow: Hashable, Codable, Sendable {
    public let following: PersonFollowing
    public let now: UserChange?

    public init(following: PersonFollowing, now: UserChange?) {
        self.following = following
        self.now = now
    }
}

/// What one of a person's connections follows: their spaces, their conversations, what's
/// remembered, their preferences, or something of one of their spaces.
public enum UserTopic: Hashable, Codable, Sendable {
    case spaces
    case conversations
    case memory
    case preferences
    /// What it follows of one of their spaces.
    case space(SpaceAddress, SpaceTopic)
    /// One of their conversations: what happens in it as it happens.
    case conversation(ConversationAddress)
}

/// What a follower of a person is told: what it follows is now, and then each change.
public enum UserChange: Hashable, Codable, Sendable {
    /// Their spaces now, the first joined first.
    case spaces([SpaceAddress])
    case joined(SpaceAddress)
    case left(SpaceAddress)
    /// One of theirs is listed differently: its name, whether it's archived, what they may do in it.
    case relisted(SpaceAddress)
    /// Their conversations now, the one something was last said in first.
    case conversations([ConversationAddress])
    case joinedConversation(ConversationAddress)
    case leftConversation(ConversationAddress)
    case deletedConversation(ConversationAddress)
    case said(ConversationAddress)
    case retitled(ConversationAddress)
    /// What's remembered about them: now, or changed.
    case memory
    /// How they arrange what they see: now, or changed.
    case preferences
    /// What they follow of one of their spaces changed: they read it again.
    case space(SpaceAddress, SpaceTopic)
    /// Something happened in one of their conversations they follow.
    case conversation(ConversationAddress, OutboundEvent)

    /// What it's about.
    public var topic: UserTopic {
        switch self {
        case .spaces, .joined, .left, .relisted: .spaces
        case .conversations, .joinedConversation, .leftConversation, .deletedConversation, .said, .retitled:
            .conversations
        case .memory: .memory
        case .preferences: .preferences
        case .space(let space, let topic): .space(space, topic)
        case .conversation(let conversation, _): .conversation(conversation)
        }
    }
}

/// One of a person's live connections, as swift-chat's participant is: made as it opens, it follows
/// what it shows through the person, and what it's told it hands to `reply`, which writes to where
/// it's open. Only the person holds it.
public distributed actor UserConnection {
    public typealias ActorSystem = ClusterSystem
    public typealias Reply = @Sendable (UserChange) async throws -> Void

    private let reply: Reply

    public init(actorSystem: ClusterSystem, reply: @escaping Reply) {
        self.actorSystem = actorSystem
        self.reply = reply
    }

    /// `change`, from the person it follows.
    distributed func receive(_ change: UserChange) async throws {
        try await reply(change)
    }
}

/// They follow their conversations as a room's participant does: told what happens in one while one
/// of their connections follows it.
extension User: ConversationParticipant {
    /// Who they are, as their conversations know them.
    public distributed var participant: Participant { .person(Person(userID)) }

    /// `message` sent to `conversation`, as swift-chat's participant sends its room: from them, as
    /// whoever reaches them, wherever and whenever they run, so it reaches them again.
    public distributed func send(_ message: ConversationMessage, to conversation: Conversation) async throws {
        try await conversation.receive(message, from: try await User.identified(by: userID, on: actorSystem))
    }

    /// `event`, in `conversation`: their connections that follow it are told, and it's taken. When
    /// none of theirs follows it, they no longer do.
    public distributed func told(_ event: OutboundEvent, in conversation: ConversationAddress) -> Told {
        guard follows(.conversation(conversation)) else { return .unfollowed }
        tell(.conversation(conversation, event))
        return .taken
    }
}
