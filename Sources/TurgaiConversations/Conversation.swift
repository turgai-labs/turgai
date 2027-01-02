import Distributed
import DistributedCluster
import EventSourcing
import TurgaiCalls
import TurgaiEssentials
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What a conversation's people are told of it as it changes: one of them is in it now, or not;
/// it was deleted; something was said in it; it's called something else.
public enum ConversationChange: Hashable, Codable, Sendable {
    case joined
    case left
    case deleted
    case said
    case retitled

    /// What `events` change for whom, in a conversation whose people are `people` after them: one
    /// change of each kind, at most, for each person.
    static func of(_ events: [ConversationEvent], people: [Person]) -> [(ConversationChange, [Person])] {
        var changes: [(ConversationChange, [Person])] = []
        var said = false
        var retitled = false
        for event in events {
            switch event {
            case .joined(.person(let person)): changes.append((.joined, [person]))
            case .left(.person(let person)): changes.append((.left, [person]))
            case .deleted: changes.append((.deleted, people))
            case .titled: retitled = true
            case .said: said = true
            case .started, .joined(.bot), .left(.bot), .seen, .settled, .closed, .delivered, .reset, .followed,
                .unfollowed:
                break
            }
        }
        if said { changes.append((.said, people)) }
        if retitled { changes.append((.retitled, people)) }
        return changes
    }
}

/// A conversation: the room its people and bots are in, as swift-chat's room is. It keeps who's in
/// it, what's said in it, who read what, and who follows it, and tells those following it what
/// happens in it. Everyone in it is alike: each decides for themselves what to do with what's said.
@EventSourced
@VirtualActor
public distributed actor Conversation {
    public typealias Event = ConversationEvent
    public typealias ActorSystem = ClusterSystem
    public typealias State = ConversationState
    public typealias PersistenceID = ConversationPersistenceID


    public var state: ConversationState

    public let snapshotting: Snapshotting<ConversationEvent, ConversationState> = .every(
        numberOfEvents: 50,
        retention: .keepLast(2)
    )

    let conversationID: ConversationID
    /// The space that started it, which it reports to: read from what reaches it, never kept in its
    /// state.
    let home: SpaceAddress
    /// What reaches its space, wherever and whenever it runs.
    let spaceReference: StoredReference
    /// The last event going out to those following it, each next one told after it.
    private var tellingFollowers: Task<Void, Never>?
    /// The messages going out to its followers now: not sent again meanwhile.
    private var delivering: Set<MessageID> = []
    /// The messages its participants are making, until each is said, withdrawn, or all there. Not
    /// kept.
    private var making: [MessageID: Making] = [:]

    /// A message being made: who makes it, what it is, the parts of it that started and haven't
    /// ended, and its text as it last stood, which whoever starts following it is told.
    private struct Making {
        let by: Participant
        var about: About?
        var open: [Int: Header] = [:]
        var text: (part: Int, soFar: Data)?
    }

    /// The conversation `id` is: which one, and of which space, its id says. Its space it asks its
    /// node's `spaces` for.
    public init(actorSystem: ClusterSystem, id: VirtualActorID, spaces: Spaces) async throws {
        guard let address = ConversationAddress(id) else { throw ConversationActorError.notAConversation(id) }
        let conversationID = try ConversationID(address)
        self.actorSystem = actorSystem
        self.conversationID = conversationID
        self.home = address.space
        self.spaceReference = try await spaces.space(of: address, on: actorSystem)
        self.state = ConversationState(conversationID: conversationID)
        try await actorSystem.journal.register(
            actor: self,
            with: Self.persistenceID(for: conversationID, in: home)
        )
    }

    /// Its space, through what reaches it, wherever and whenever it runs.
    private func itsSpace() throws -> some SpaceReference {
        try $SpaceReference.resolve(id: try spaceReference.id(on: actorSystem), using: actorSystem)
    }

    /// Its id in the cluster: its space's, then its own there.
    static func actorID(for conversationID: ConversationID, in space: SpaceAddress) -> VirtualActorID {
        conversationID.address(in: space).id
    }

    static func persistenceID(for conversationID: ConversationID, in space: SpaceAddress) -> String {
        PersistenceID(space: space, conversationID: conversationID).rawValue
    }

    /// The conversation `conversationID` of `space`, wherever and whenever it runs, started or not:
    /// only its space, and what's in it, reach it.
    package static func identified(
        by conversationID: ConversationID, in space: SpaceAddress, on actorSystem: ClusterSystem
    ) async throws -> Conversation {
        try await actorSystem.virtualActors.getActor(identifiedBy: actorID(for: conversationID, in: space))
    }

    /// It sleeps while nothing goes out, and no one's writing in it.
    public func shouldDeactivate() async -> Bool {
        delivering.isEmpty && making.isEmpty
    }

    public distributed func currentRecord() -> ConversationState {
        state
    }

    /// A page of what's been said in it, as `participant`, in it, reads it back: the last `limit`
    /// messages before the message `before`, or the last said when it names none. Refused unless
    /// they're in it.
    public distributed func said(before: MessageID?, limit: Int, for participant: Participant) throws
        -> MessagePage
    {
        guard state.participants.contains(participant) else { throw ConversationRefusal.notInIt }
        return state.page(before: before, limit: limit)
    }

    /// A page of what's been said in it, as `person` reads it: the last `limit` messages before the
    /// message `before`, or the last said when it names none. Refused unless they're one of its
    /// people.
    public distributed func messages(before: MessageID?, limit: Int, for person: Person) throws -> MessagePage {
        _ = try state.reading(by: person)
        return state.page(before: before, limit: limit)
    }

    /// Who read each of its messages, as `person` sees it: refused unless they're one of its people.
    public distributed func seen(for person: Person) throws -> [MessageID: [Participant: Date]] {
        _ = try state.reading(by: person)
        return state.seen
    }

    /// It as `person` reads it: refused unless they're one of its people.
    public distributed func reading(by person: Person) throws -> ConversationOutline {
        try state.reading(by: person)
    }

    /// It started, with `bot` and `person` in it, as its space starts it: refused when it has
    /// started already.
    public distributed func start(with bot: BotID, by person: Person) async throws {
        try await changing { state in (try state.starting(with: bot, by: person), ()) }
    }

    /// `person` in it, as someone writing in its chat is, through one of its space's integrations:
    /// the first time, it starts, with `bot`, the space's main one, in it. Whether it started now.
    public distributed func follow(by person: Person, startingWith bot: BotID) async throws -> Bool {
        try await changing { state in
            guard state.isStarted else { return (try state.starting(with: bot, by: person), true) }
            return (state.admitting(person).map { [$0] } ?? [], false)
        }
    }

    /// `participant` in it, as `adder`, one of its people, adds them: someone its space let in.
    public distributed func add(_ participant: Participant, by adder: Person) async throws {
        let added = try await changing { state in
            let events = try state.adding(participant, by: adder)
            return (events, !events.isEmpty)
        }
        if added { tellFollowers(.joined(conversationID: conversationID, participant)) }
    }

    /// `bot` out of it, as its space no longer has it.
    public distributed func botLeft(_ bot: BotID) async throws {
        let left = try await changing { state in
            state.bots.contains(bot) ? ([.left(.bot(bot))], true) : ([], false)
        }
        guard left else { return }
        tellFollowers(.left(conversationID: conversationID, .bot(bot)))
    }

    /// `person` leaving it: it's off their list, and they no longer read it. Refused unless
    /// they're one of its people.
    public distributed func leave(_ person: Person) async throws {
        try await changing { state in (try state.leaving(person), ()) }
    }

    /// It deleted by `person`, one of its people: by the only one in it, or by someone who
    /// `mayDeleteAny`, as its space says. Everyone in it stops what they're doing, and no one reads
    /// it any more.
    public distributed func delete(by person: Person, mayDeleteAny: Bool) async throws {
        try await changing { state in (try state.deleting(by: person, mayDeleteAny: mayDeleteAny), ()) }
        making.removeAll()
        tellFollowers(.deleted(conversationID: conversationID))
    }

    /// It called `title`, as `person`, one of its people, titles it.
    public distributed func title(_ title: ConversationTitle, by person: Person) async throws {
        try await changing { state in (try state.titling(title, by: person), ()) }
    }

    /// Whether it has no title yet.
    public distributed func untitled() -> Bool {
        state.title == nil
    }

    /// One of its bots naming it `title`, unless it has a title by now.
    public distributed func name(_ title: ConversationTitle) async throws {
        try await changing { state in (state.naming(title), ()) }
    }

    /// `person` one of its people, as its platform says someone writing in its chat is.
    public distributed func admit(_ person: Person) async throws {
        try await changing { state in (state.admitting(person).map { [$0] } ?? [], ()) }
    }

    /// Emits what `decide` decides from its state, then tells its space what that changes for its
    /// people, as swift-chat's room tells those in it: its result.
    private func changing<Result>(
        _ decide: (ConversationState) throws -> (events: [ConversationEvent], result: Result)
    ) async throws -> Result {
        let (events, result) = try await emit { state in
            let decided = try decide(state)
            return (decided.events, (decided.events, decided.result))
        }
        let people = state.participants.compactMap { if case .person(let person) = $0 { person } else { nil } }
        for (change, told) in ConversationChange.of(events, people: people) where !told.isEmpty {
            do {
                try await itsSpace().changed(change, for: told, in: conversationID)
            } catch {
                actorSystem.log.error(
                    "Its people weren't told of a change",
                    metadata: [
                        "conversation": "\(conversationID.stableKey)", "change": "\(change)", "error": "\(error)",
                    ])
            }
        }
        return result
    }

    /// The answer to `answered`, which a message in it asked, as its space counted it: the message's
    /// buttons go, and those following it are told, so whoever asked goes on from it.
    public distributed func answered(_ answered: Request.Asked, _ answer: Request.Answer, by person: Person) async throws {
        let settled = try await changing { state in
            let events = state.settling(answered, answer, by: person)
            return (events, !events.isEmpty)
        }
        if settled { tellFollowers(.settled(conversationID: conversationID, answered, answer, by: person)) }
    }

    /// `request`, which a message in it asked, closed with no answer, as `closing` says: the
    /// message's buttons go, and those following it are told.
    public distributed func closed(_ request: Request.Asked, as closing: Request.Closing) async throws {
        let closed = try await changing { state in
            let events = state.closing(request.id, as: closing)
            return (events, !events.isEmpty)
        }
        if closed { tellFollowers(.closed(conversationID: conversationID, request, closing)) }
    }

    /// `following`, from `follower`, as swift-chat's room receives its participant's: it follows it
    /// from now on, told the messages no one has taken yet and those being written, then each event
    /// as it comes; or it no longer follows it. Whoever gave it this conversation decided it may.
    public distributed func receive<Follower: ConversationFollower>(
        _ following: Following, from follower: Follower
    ) async throws {
        // It follows only what's reached again wherever and whenever it runs.
        guard let identity = follower.id.virtualActorID else { throw ConversationActorError.notLasting }
        switch following {
        case .join:
            let reference = try StoredReference(follower.id, on: actorSystem)
            try await changing { state in
                (state.followers[identity] == nil ? [.followed(identity, reference)] : [], ())
            }
            deliverUndelivered()
            let address = conversationID.address(in: home)
            // What's being made, as far as its text stands: its start, then that.
            for (id, message) in making {
                guard let text = message.text, let header = message.open[text.part] else { continue }
                for frame in [Frame.start(Header(header.mediaType, about: message.about)), .chunk(text.soFar)] {
                    _ = try await follower.told(
                        .frame(conversationID: conversationID, frame, of: id, part: text.part, by: message.by),
                        in: address)
                }
            }
        case .disconnect:
            try await unfollowed(identity)
        }
    }

    /// `message`, from `participant`, as swift-chat's room receives its participant's: what a
    /// follower sends; something they say in it, to whom they name, or are writing, or stopped
    /// writing; or that they read one of its messages. Refused from someone who isn't in it.
    public distributed func receive<Participant: ConversationParticipant>(
        _ message: ConversationMessage, from participant: Participant
    ) async throws {
        switch message {
        case .join:
            try await receive(Following.join, from: participant)
        case .disconnect:
            try await receive(Following.disconnect, from: participant)
        case .message(let said):
            let speaker = try await participant.participant
            if case .person(let person) = speaker {
                _ = try state.reading(by: person)
                // Its space says whether they may, and brings in its main bot when what's said names
                // no one and it isn't in it. Bots it no longer has have left first.
                let gone = try await itsSpace().saying(
                    to: said.to, by: person, in: conversationID, among: state.bots)
                for bot in gone { try await botLeft(bot) }
            }
            try await say(
                TurgaiConversations.Message(
                    id: said.id, channelMessageID: said.channelMessageID, conversationID: conversationID,
                    by: .participant(speaker), author: said.author, text: said.text, attachments: said.attachments,
                    at: said.at, to: said.to, replyingTo: said.replyingTo, asking: said.asking,
                    actions: said.asking.map(Self.answers(to:)) ?? [], through: said.through, context: said.context,
                    kind: said.kind))
        case .frame(let frame, let id, let part):
            let writer = try await participant.participant
            guard state.participants.contains(writer) else { throw ConversationRefusal.notInIt }
            var message = making[id] ?? Making(by: writer)
            switch frame {
            case .start(let header):
                message.open[part] = header
                if let about = header.about { message.about = about }
            case .chunk(let data):
                // Its text as it last stood is what a new follower is told: its bytes aren't.
                if message.open[part]?.isText == true { message.text = (part, data) }
            case .end:
                message.open[part] = nil
            }
            // All there, it's no longer being made: what it comes to is said as any message is.
            making[id] = message.open.isEmpty ? nil : message
            tellFollowers(.frame(conversationID: conversationID, frame, of: id, part: part, by: writer))
        case .withdrawn(let id):
            guard let message = making.removeValue(forKey: id) else { return }
            tellFollowers(
                .withdrawn(
                    conversationID: conversationID, id, replyingTo: message.about?.replyingTo ?? [], by: message.by))
        case .seen(let read):
            let reader = try await participant.participant
            let seen = try await changing { state in
                let events = try state.seeing(read, by: reader, at: Date())
                return (events, !events.isEmpty)
            }
            if seen { tellFollowers(.seen(conversationID: conversationID, read, by: reader)) }
        }
    }

    /// `text`, which `person` gave it in bytes, such as their voice, and one of its bots made out,
    /// said as theirs under `id`, made as `kind` says.
    public func say(_ id: MessageID, _ text: String, at: Date, by person: Person, kind: MessageKind) async throws {
        _ = try state.reading(by: person)
        try await say(
            TurgaiConversations.Message(
                id: id, conversationID: conversationID, by: .participant(.person(person)), text: text, at: at,
                kind: kind))
    }

    /// The buttons that answer `request`.
    private static func answers(to request: Request.Asked) -> [MessageAction] {
        [
            MessageAction(label: "Allow once", command: "allow-once:\(request.id.rawValue.uuidString)"),
            MessageAction(label: "Always", command: "allow-always:\(request.id.rawValue.uuidString)"),
            MessageAction(label: "Deny", command: "deny:\(request.id.rawValue.uuidString)"),
            MessageAction(label: "Never", command: "never:\(request.id.rawValue.uuidString)"),
        ]
    }

    /// The actor `follower` no longer following it.
    private func unfollowed(_ follower: VirtualActorID) async throws {
        try await changing { state in (state.followers[follower] == nil ? [] : [.unfollowed(follower)], ()) }
    }

    /// Those following it told `event`, after what they were told before, and all at once, each
    /// reached by what it keeps of them; not the one it came `through`, which shows it already. One
    /// that no longer follows it, or can't be told, is no longer a follower. Whoever told it waits
    /// only for what it gives back: whether any of them took it.
    @discardableResult
    private func tellFollowers(_ event: OutboundEvent, skipping through: VirtualActorID? = nil) -> Task<Bool, Never> {
        var told = state.followers
        if let through { told[through] = nil }
        let (address, system) = (conversationID.address(in: home), actorSystem)
        let before = tellingFollowers
        let telling = Task { () -> Bool in
            await before?.value
            guard !told.isEmpty else { return false }
            let answers = await withTaskGroup(of: (VirtualActorID, Told?).self) { group in
                for (follower, reference) in told {
                    group.addTask {
                        do {
                            let reached = try $ConversationFollower.resolve(
                                id: try reference.id(on: system), using: system)
                            return (follower, try await reached.told(event, in: address))
                        } catch {
                            system.log.debug(
                                "A follower is gone",
                                metadata: ["follower": "\(follower.rawValue)", "error": "\(error)"])
                            return (follower, nil)
                        }
                    }
                }
                var answers: [(VirtualActorID, Told?)] = []
                for await answer in group { answers.append(answer) }
                return answers
            }
            for (follower, answer) in answers where answer == nil || answer == .unfollowed {
                do {
                    try await unfollowed(follower)
                } catch {
                    system.log.warning("A follower wasn't let go", metadata: ["error": "\(error)"])
                }
            }
            return answers.contains { $0.1 == .taken }
        }
        tellingFollowers = Task { _ = await telling.value }
        return telling
    }

    /// `message`, said in it: kept until one of those following it takes it, and told to everyone
    /// following it, each of whom decides what to do with it. Refused when its speaker isn't in it,
    /// or it names someone who isn't.
    private func say(_ message: TurgaiConversations.Message) async throws {
        guard message.conversationID == conversationID else { throw ConversationActorError.conversationMismatch }
        guard !message.text.trimmed().isEmpty || !message.attachments.isEmpty else {
            throw ConversationActorError.emptyMessage
        }
        let said = try await changing { state in
            let events = try state.saying(message)
            return (events, !events.isEmpty)
        }
        // Made, it's said: no longer being made.
        making[message.id] = nil
        if said { deliver(message) }
    }

    /// `text` said in it by its space, as something it runs on its people's behalf, such as a
    /// reminder, says.
    public distributed func notify(_ text: String) async throws {
        try await say(
            TurgaiConversations.Message(conversationID: conversationID, by: .space, text: text.trimmed(), at: Date()))
    }

    /// `request` asked in it by its space, for one of its own actors working by itself: shown with
    /// the buttons that answer it.
    public distributed func ask(_ request: Request.Asked) async throws {
        try await say(
            TurgaiConversations.Message(
                id: MessageID(rawValue: request.id.rawValue), conversationID: conversationID, by: .space,
                text: request.words, at: Date(), asking: request,
                actions: Self.answers(to: request)))
    }

    /// `text` posted in it by one of its space's objects, as its code says.
    public distributed func post(_ text: String, by poster: ObjectPoster) async throws {
        try await say(
            TurgaiConversations.Message(conversationID: conversationID, by: .object(poster), text: text.trimmed(), at: Date()))
    }

    /// Emptied by `person`: refused unless they're one of its people. Everyone in it empties theirs
    /// too.
    public distributed func reset(by person: Person) async throws {
        _ = try state.reading(by: person)
        try await changing { _ in ([.reset], ()) }
        making.removeAll()
        tellFollowers(.reset(conversationID: conversationID))
    }

    /// Everyone in it asked to stop what they're doing by `person`, everything said kept: refused
    /// unless they're one of its people.
    public distributed func stop(by person: Person) throws {
        _ = try state.reading(by: person)
        tellFollowers(.stopped(conversationID: conversationID, by: person))
    }

    /// Its messages no one has taken yet told to its followers again.
    private func deliverUndelivered() {
        guard !state.followers.isEmpty else { return }
        for id in state.undelivered {
            guard let message = state.messages.first(where: { $0.id == id }) else { continue }
            deliver(message)
        }
    }

    /// `message` told to those following it, but not back to where it came through, which shows it
    /// already: kept as delivered once one of them takes it, and not told again meanwhile.
    private func deliver(_ message: TurgaiConversations.Message) {
        guard !delivering.contains(message.id) else { return }
        delivering.insert(message.id)
        let telling = tellFollowers(.said(message), skipping: message.through)
        Task {
            let taken = await telling.value
            delivering.remove(message.id)
            guard taken || message.through != nil else { return }
            do {
                try await changing { state in
                    (state.undelivered.contains(message.id) ? [.delivered(message.id)] : [], ())
                }
            } catch {
                actorSystem.log.warning(
                    "A taken message wasn't kept as delivered",
                    metadata: ["message": "\(message.id.rawValue)", "error": "\(error)"])
            }
        }
    }

    /// Applies events during both live execution and journal recovery.
    public func handleEvent(_ event: ConversationEvent) {
        state.apply(event)
    }
}

public enum ConversationActorError: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    case conversationMismatch
    /// A message with no text and nothing attached.
    case emptyMessage
    /// What follows it is reached again wherever and whenever it runs: a virtual actor.
    case notLasting
    /// An actor asked for by this id is no conversation.
    case notAConversation(VirtualActorID)

    public var description: String {
        switch self {
        case .conversationMismatch: "the message is for another conversation"
        case .emptyMessage: "a message must have text, or something attached"
        case .notAConversation(let id): "`\(id)` is no conversation"
        case .notLasting: "only what's reached again after a restart follows a conversation"
        }
    }
}
