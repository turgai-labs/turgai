import Crypto
import DistributedCluster
import DistributedActorSequence
import DurableWorkflows
import EventSourcing
import HTTPTypes
import Hail
import Hummingbird
import HummingbirdWebSocket
import Logging
import Mosaic
import NIOCore
import TurgaiAccounts
import TurgaiAgents
import TurgaiBots
import TurgaiCalls
import TurgaiConversations
import TurgaiEssentials
import TurgaiMemory
import TurgaiModels
import TurgaiObjects
import TurgaiPeople
import TurgaiSpaces
import TurgaiTelegram
import TurgaiTimers

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A person's live connection, on the server: what it follows, each topic followed once however
/// often it's joined and left once every join of it is, and the conversations it follows, each
/// through the person, whose connection it is; what it's told is shown to its socket as it comes.
actor LiveConnection {
    private struct Joined {
        var joins: Int
        let followed: Followed
    }

    private let person: TurgaiPeople.UserID
    private let user: User
    private let system: ClusterSystem
    private let writer: PublicChatSocketWriter
    /// The person's connection for this socket, once it's made.
    private var connection: UserConnection?
    private var joined: [TurgaiModels.LiveTopic: Joined] = [:]
    /// The conversations it follows through the person, and how what happens in each is shown.
    private var shown: [ConversationAddress: @Sendable (OutboundEvent) async throws -> Void] = [:]
    /// Those conversations, each by its id as the app has it.
    private var conversations: [TurgaiModels.ConversationID: APIConversation] = [:]

    /// The conversation with this id, when it's one it follows.
    func conversation(_ id: TurgaiModels.ConversationID) -> APIConversation? {
        conversations[id]
    }

    /// Whether the conversation with this id, as its space has it, is one it follows.
    func follows(_ id: TurgaiConversations.ConversationID) -> Bool {
        conversations.values.contains { $0.domainID == id }
    }
    /// The conversations the person follows through this socket, as their space gave them.
    private var rooms: [ConversationAddress: TurgaiConversations.Conversation] = [:]
    /// Who of each conversation it shows it reads what they're doing of, while they say: one reading
    /// each, so none is read twice, and each stopped as the conversation is.
    private var reading: [ConversationAddress: [Participant: Task<Void, Never>]] = [:]
    /// Who's in each conversation it shows: as each was when it was opened, then as they joined
    /// and left.
    private var inIt: [ConversationAddress: Set<Participant>] = [:]

    init(for person: TurgaiPeople.UserID, on system: ClusterSystem, writer: PublicChatSocketWriter) async throws {
        self.person = person
        self.user = try await User.identified(by: person, on: system)
        self.system = system
        self.writer = writer
    }

    private var log: Logger { system.log }

    /// Whoever keeps who follows `topic` besides the person: the space, for one of a space's, which
    /// tells those of its people who follow it.
    private func space(of topic: UserTopic) async throws -> (Space, SpaceTopic)? {
        guard case .space(let address, let what) = topic else { return nil }
        return (try await Space.identified(by: try TurgaiSpaces.SpaceID(address), on: system), what)
    }

    /// The person following `topic` through this socket's connection, and, for one of a space's,
    /// the space knowing they follow it: what it is now, for one of their own.
    private func following(_ topic: UserTopic, from connection: UserConnection) async throws -> UserChange? {
        let followed = try await user.follow(topic, from: connection)
        // The space keeps its followers by person, and is told each time: told again, nothing
        // changes, and one that lost who follows it has them back. Refused there, the person
        // doesn't follow it here either.
        if let (space, what) = try await space(of: topic) {
            do {
                try await space.join(what, by: person)
            } catch {
                try await user.unfollow(topic, from: connection)
                throw error
            }
        }
        return followed.now
    }

    /// `connection` the one the person follows topics through for this socket.
    func connect(_ connection: UserConnection) {
        self.connection = connection
    }

    /// `topic` joined: followed by `follow` the first time; joined again, followed as it was. Either
    /// way, what it is now, which the join's answer tells, as the chat's open tells its history.
    func join(_ topic: TurgaiModels.LiveTopic, by follow: () async throws -> Followed) async throws
        -> LiveEvent.Payload?
    {
        guard let connection else { return nil }
        if var already = joined[topic] {
            let now = try await following(already.followed.topic, from: connection)
            already.joins += 1
            joined[topic] = already
            return await already.followed.now(now)
        }
        let followed = try await follow()
        // Followed first, so no change between this and what's read now is missed. One that can't
        // be followed isn't joined.
        let now: UserChange?
        do {
            now = try await following(followed.topic, from: connection)
        } catch {
            await followed.leave()
            throw error
        }
        joined[topic] = Joined(joins: 1, followed: followed)
        return await followed.now(now)
    }

    /// One join of `topic` left: no longer followed once none is left.
    func leave(_ topic: TurgaiModels.LiveTopic) async {
        guard var already = joined[topic], let connection else { return }
        already.joins -= 1
        guard already.joins == 0 else {
            joined[topic] = already
            return
        }
        joined[topic] = nil
        // What it followed through the person, once nothing else joined follows it.
        if !joined.values.contains(where: { $0.followed.topic == already.followed.topic }) {
            do {
                if try await user.unfollow(already.followed.topic, from: connection) == .stopped,
                    let (space, what) = try await space(of: already.followed.topic)
                {
                    try await space.leave(what, by: person)
                }
            } catch {
                log.warning("A topic wasn't left", metadata: ["topic": "\(topic)", "error": "\(error)"])
            }
        }
        await already.followed.leave()
    }

    /// `conversation` followed through the person from now on, beside whatever else is: each event in
    /// it shown by `telling`, from what it's doing now on. What it is now, as the person sees it:
    /// who's in it and what's been said, read once it's followed, so no change between is missed.
    func show(
        _ conversation: APIConversation, telling: @escaping @Sendable (OutboundEvent) async throws -> Void
    ) async throws -> ConversationShown? {
        guard let connection else { return nil }
        let address = conversation.domainID.address(in: conversation.space.address)
        // The conversation, as its space gives it to one of its people; they join it themselves.
        let space = try await Space.identified(by: conversation.space, on: system)
        let room = try await space.conversation(conversation.domainID, for: person)
        rooms[address] = room
        shown[address] = telling
        conversations[conversation.publicID] = conversation
        // The conversation keeps its followers by person: joined only as the person starts following it.
        if try await user.follow(.conversation(address), from: connection).following == .started {
            try await user.send(.join, to: room)
        }
        let outline = try await space.reading(conversation.domainID, by: person)
        inIt[address] = outline.participants
        // What the other people in it are doing, from now on, as they're awake while they're around;
        // its bots as something wakes them.
        read(outline.participants.filter { if case .person = $0 { $0 != me } else { false } }, in: address)
        return ConversationShown(
            conversationID: conversation.publicID, participants: try await conversation.participants(in: outline),
            messages: try await publicAPIMessages(
                of: conversation.domainID, in: space, for: person, names: conversation.names))
    }

    /// The person, as a participant.
    private var me: Participant { .person(Person(person)) }

    /// The person doing what `status` says in `conversation`, one it follows: nothing when it doesn't.
    func doing(_ status: TurgaiModels.ParticipantStatus, in conversation: APIConversation) async throws {
        let address = conversation.domainID.address(in: conversation.space.address)
        guard shown[address] != nil else { return }
        let doing: TurgaiCalls.ParticipantStatus.Doing =
            switch status {
            case .idle: .idle
            case .thinking: .thinking
            case .typing: .typing
            case .working(let what): .working(what)
            }
        try await user.doing(doing, in: address)
    }

    /// The person saying `message` in `conversation`, one it follows: nothing when it doesn't.
    func say(_ message: ConversationMessage, in conversation: APIConversation) async throws {
        let address = conversation.domainID.address(in: conversation.space.address)
        guard shown[address] != nil, let room = rooms[address] else { return }
        try await user.send(message, to: room)
    }

    /// `conversation` no longer followed: the person stops following it, when no other connection of
    /// theirs does.
    func stopShowing(_ id: TurgaiModels.ConversationID) async throws {
        guard let connection, let conversation = conversations.removeValue(forKey: id) else { return }
        try await stopShowing(conversation.domainID.address(in: conversation.space.address), from: connection)
    }

    private func stopShowing(_ conversation: ConversationAddress, from connection: UserConnection) async throws {
        shown[conversation] = nil
        stopReading(conversation)
        if try await user.unfollow(.conversation(conversation), from: connection) == .stopped {
            try await disconnect(conversation)
        }
    }

    /// The person no longer following `conversation`.
    private func disconnect(_ conversation: ConversationAddress) async throws {
        guard let room = rooms.removeValue(forKey: conversation) else { return }
        try await user.send(.disconnect, to: room)
    }

    /// The socket closed: the person's connection for it is gone, and everything joined left.
    func leaveAll() async {
        if let connection {
            // What only it followed: its spaces and conversations no longer tell the person of it.
            var followed: Set<UserTopic> = []
            do {
                followed = try await user.disconnect(connection)
            } catch {
                log.warning("A connection wasn't closed", metadata: ["error": "\(error)"])
            }
            // Each left on its own: one that refuses, as a conversation deleted meanwhile does,
            // doesn't keep the rest followed.
            for topic in followed {
                do {
                    if case .conversation(let conversation) = topic { try await disconnect(conversation) }
                    if let (space, what) = try await space(of: topic) { try await space.leave(what, by: person) }
                } catch {
                    log.warning("A topic wasn't left", metadata: ["topic": "\(topic)", "error": "\(error)"])
                }
            }
        }
        for already in joined.values { await already.followed.leave() }
        joined = [:]
        shown = [:]
        for conversation in Array(reading.keys) { stopReading(conversation) }
        conversations = [:]
    }

    /// `change`, which the person told this socket's connection, shown by each topic joined that
    /// follows it. One that can't be shown is skipped; one that can't be written is the socket's
    /// to end on: it goes on following until it closes.
    func tell(_ change: UserChange) async throws {
        // What happens in the conversation it shows, while it's that one.
        if case .conversation(let conversation, let event) = change {
            if let telling = shown[conversation] {
                try await telling(event)
                readStatuses(after: event, in: conversation)
            }
            return
        }
        for (topic, already) in joined where already.followed.topic == change.topic {
            let payload: LiveEvent.Payload?
            do {
                payload = try await already.followed.told(change)
            } catch {
                log.warning("A change wasn't shown", metadata: ["topic": "\(topic)", "error": "\(error)"])
                continue
            }
            if let payload { try await writer.write(.init(payload: payload)) }
        }
    }
}

extension LiveConnection {
    /// Who's in the conversation at `address` after `event`, and whose statuses to read: someone who
    /// joined, a person; once a person says something in it, its bots, which may answer; a bot that
    /// writes. Whoever's read already goes on being read; one whose reading ended, as they went to
    /// sleep, is read again at the next. Someone who left isn't read any more.
    fileprivate func readStatuses(after event: OutboundEvent, in address: ConversationAddress) {
        switch event {
        case .joined(_, let participant):
            inIt[address, default: []].insert(participant)
            if case .person = participant, participant != me { read([participant], in: address) }
        case .left(_, let participant):
            inIt[address]?.remove(participant)
            reading[address]?.removeValue(forKey: participant)?.cancel()
        case .said(let message) where message.by.person != nil:
            read((inIt[address] ?? []).filter { if case .bot = $0 { true } else { false } }, in: address)
        case .frame(_, _, _, _, .bot(let bot)):
            read([.bot(bot)], in: address)
        default:
            break
        }
    }

    /// What each of `participants` is doing in the conversation at `address`, shown as they say it,
    /// read on the person's behalf, as anything they follow is.
    fileprivate func read(_ participants: [Participant], in address: ConversationAddress) {
        guard let conversation = conversations.values.first(where: { $0.domainID.address(in: $0.space.address) == address })
        else { return }
        for participant in participants where reading[address]?[participant] == nil {
            reading[address, default: [:]][participant] = Task { [weak self, system, log, person] in
                do {
                    let space = try await Space.identified(by: conversation.space, on: system)
                    let chain = CallChain.start(try await space.scope(of: person), in: nil)
                    try await CallChain.$current.withValue(chain) {
                        // Each shown as it changes: not again while it's the same.
                        var shown: TurgaiCalls.ParticipantStatus.Doing?
                        func show(_ doing: TurgaiCalls.ParticipantStatus.Doing) async throws {
                            guard doing != shown else { return }
                            shown = doing
                            try await self?.show(doing, of: participant, in: conversation)
                        }
                        switch participant {
                        case .bot(let bot):
                            // What a bot does is what its agent in the conversation does.
                            let agent = try await ConversationBot.agent(
                                of: Role(bot.rawValue), in: conversation.domainID, of: conversation.space.address,
                                on: system)
                            for try await activity in agent {
                                if let doing = TurgaiCalls.ParticipantStatus.Doing(activity) { try await show(doing) }
                            }
                        case .person(let other):
                            let reached = try await User.identified(by: try TurgaiPeople.UserID(other), on: system)
                            for try await status in reached where status.place == address {
                                try await show(status.doing)
                            }
                        }
                    }
                } catch {
                    log.debug("A participant's statuses ended", metadata: ["error": "\(error)"])
                }
                await self?.stoppedReading(participant, in: address)
            }
        }
    }

    /// `doing`, what `participant` is doing in `conversation`, shown on its socket.
    private func show(
        _ doing: TurgaiCalls.ParticipantStatus.Doing, of participant: Participant, in conversation: APIConversation
    ) async throws {
        let status: TurgaiModels.ParticipantStatus =
            switch doing {
            case .idle: .idle
            case .thinking: .thinking
            case .typing: .typing
            case .working(let what): .working(what)
            }
        try await writer.write(
            .init(payload: .status(conversationID: conversation.publicID, by: ParticipantRef(participant), status: status)))
    }

    private func stoppedReading(_ participant: Participant, in address: ConversationAddress) {
        reading[address]?[participant] = nil
    }

    fileprivate func stopReading(_ address: ConversationAddress) {
        inIt[address] = nil
        for task in reading.removeValue(forKey: address)?.values ?? [:].values { task.cancel() }
    }
}

/// The conversation an app calls `id`, as Turgai's apps' conversations are kept.
func domainID(of id: TurgaiModels.ConversationID) -> TurgaiConversations.ConversationID {
    TurgaiConversations.ConversationID(channel: turgaiChannel, externalAddress: .init(id.rawValue))
}

/// `request`, said by `person` in `conversation` through `session`: what's wrong with it, or that
/// it was refused, written back.
func say(
    _ request: TurgaiModels.SendMessageRequest, in conversation: APIConversation, as person: TurgaiPeople.UserID,
    through topics: LiveConnection, on system: ClusterSystem, writer: PublicChatSocketWriter
) async throws {
    let text = request.text.trimmed()
    guard !text.isEmpty else {
        try await writer.write(
            publicAPIErrorEvent(
                conversationID: conversation.publicID, code: "empty_message", message: "A message must contain text."))
        return
    }
    let to = request.to.compactMap(Participant.init)
    guard to.count == request.to.count else {
        try await writer.write(
            publicAPIErrorEvent(
                conversationID: conversation.publicID, code: "invalid_participant",
                message: "No person or bot has that id."))
        return
    }
    do {
        // Whoever it's said to is in it from then on, person or bot: anyone in it may add someone
        // from its space, and one of its bots who may use them.
        let space = try await conversation.reached(on: system)
        for mentioned in to {
            try await space.add(mentioned, to: conversation.domainID, by: person)
        }
        try await topics.say(
            .message(
                Said(
                    id: .init(rawValue: request.id.rawValue),
                    author: MessageAuthor(displayName: try await conversation.names.name(of: .person(Person(person)))),
                    text: text, to: Set(to),
                    context: request.context.facts.map(MessageFact.init),
                    kind: request.kind == .spoken ? .spoken : .written)),
            in: conversation)
    } catch {
        system.log.warning(
            "A message didn't reach its conversation",
            metadata: ["conversation": "\(conversation.publicID.rawValue)", "error": "\(error)"])
        try await writer.write(
            publicAPIErrorEvent(
                conversationID: conversation.publicID, code: "message_rejected",
                message: "The message could not be accepted."))
    }
}
