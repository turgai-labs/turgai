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
            case .said, .replied, .posted: said = true
            case .started, .joined(.bot), .left(.bot), .answered, .unanswered, .replyDelivered, .reset, .noted, .unnoted,
                .followed, .unfollowed:
                break
            }
        }
        if said { changes.append((.said, people)) }
        if retitled { changes.append((.retitled, people)) }
        return changes
    }
}

/// A conversation: the room its people and bots are in, as swift-chat's room is. It keeps who's in
/// it, what's said in it and who follows it, and tells those following it what happens in it. Its
/// bots answer in turns of their own, each as a participant of its own.
@EventSourced
@VirtualActor
public distributed actor Conversation {
    public typealias Event = ConversationEvent
    public typealias ActorSystem = ClusterSystem
    public typealias State = ConversationState
    public typealias Dependency = Config
    public typealias PersistenceID = ConversationPersistenceID

    /// What it's started in, by the space it's a conversation of: what reaches that space, which
    /// it tells what happens in it, and its own id there.
    public struct Config: Codable, Sendable {
        public let spaceReference: StoredReference
        public let conversationID: ConversationID

        public init(spaceReference: StoredReference, conversationID: ConversationID) {
            self.spaceReference = spaceReference
            self.conversationID = conversationID
        }
    }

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
    /// The turns whose reply is going out to its followers now: not sent again meanwhile.
    private var delivering: Set<RoundID> = []
    /// The turn each of its bots is answering, and what it shows of it last, as each bot shows it.
    private var answering: [BotID: (turnID: RoundID, shown: ReplyEvent)] = [:]
    /// Takes the noted message's mark off once it has shown long enough.
    private var unnoting: Task<Void, Never>?
    /// How long a noted message shows its mark.
    private static let notedFor: Duration = .seconds(60)

    public init(actorSystem: ClusterSystem, dependency: Config) async throws {
        self.actorSystem = actorSystem
        self.conversationID = dependency.conversationID
        self.home = try dependency.spaceReference.space(on: actorSystem)
        self.spaceReference = dependency.spaceReference
        self.state = ConversationState(conversationID: dependency.conversationID)
        try await actorSystem.journal.register(
            actor: self,
            with: Self.persistenceID(for: dependency.conversationID, in: home)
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
        by conversationID: ConversationID, reachedBy spaceReference: StoredReference, on actorSystem: ClusterSystem
    ) async throws -> Conversation {
        try await actorSystem.virtualActors.getActor(
            identifiedBy: actorID(for: conversationID, in: try spaceReference.space(on: actorSystem)),
            dependency: Config(spaceReference: spaceReference, conversationID: conversationID)
        )
    }

    /// It sleeps while none of its bots is answering, nothing goes out, and no mark shows.
    public func shouldDeactivate() async -> Bool {
        answering.isEmpty && delivering.isEmpty && unnoting == nil
    }

    public distributed func currentRecord() -> ConversationState {
        state
    }

    /// What's been said in it, as `person` reads it: refused unless they're one of its people.
    public distributed func history(for person: Person) throws -> [ConversationHistoryEntry] {
        _ = try state.reading(by: person)
        return state.history
    }

    /// Whether its bots are answering, as `person` sees it: refused unless they're one of its people.
    public distributed func status(for person: Person) throws -> ConversationStatus {
        _ = try state.reading(by: person)
        if let turn = answering.values.first { return .running(turn.turnID) }
        return state.lastFailure.map(ConversationStatus.failed) ?? .idle
    }

    /// The bot that answers in it: none until it has started, or once it has left.
    public distributed func answeringBot() -> BotID? {
        state.bots.first
    }

    /// It as `person` reads it: refused unless they're one of its people.
    public distributed func reading(by person: Person) throws -> ConversationOutline {
        try state.reading(by: person)
    }

    /// It started, answered by `bot`, with `person` the first of its people, as its space starts
    /// it: refused when it has started already.
    public distributed func start(with bot: BotID, by person: Person) async throws {
        try await changing { state in (try state.starting(with: bot, by: person), ()) }
    }

    /// `person` in it, as someone writing in its chat is, through one of its space's connections:
    /// the first time, it starts, answered by `bot`, the space's main one. Whether it started now.
    public distributed func follow(by person: Person, startingWith bot: BotID) async throws -> Bool {
        try await changing { state in
            guard state.isStarted else { return (try state.starting(with: bot, by: person), true) }
            return (state.admitting(person).map { [$0] } ?? [], false)
        }
    }

    /// `participant` in it, as `adder`, one of its people, adds them: someone its space let in.
    public distributed func add(_ participant: Participant, by adder: Person) async throws {
        try await changing { state in (try state.adding(participant, by: adder), ()) }
    }

    /// `bot` out of it, as its space no longer has it: it's told, and what's said in it isn't
    /// answered until another is brought in.
    public distributed func botLeft(_ bot: BotID) async throws {
        let left = try await changing { state in
            state.bots.contains(bot) ? ([.left(.bot(bot))], true) : ([], false)
        }
        guard left else { return }
        answering[bot] = nil
        tellFollowers(.left(conversationID: conversationID, .bot(bot)))
    }

    /// `person` leaving it: it's off their list, and they no longer read it. Refused unless
    /// they're one of its people.
    public distributed func leave(_ person: Person) async throws {
        try await changing { state in (try state.leaving(person), ()) }
    }

    /// It deleted by `person`, one of its people: by the only one in it, or by someone who
    /// `mayDeleteAny`, as its space says. Its bots stop what they're doing, and no one reads it any
    /// more.
    public distributed func delete(by person: Person, mayDeleteAny: Bool) async throws {
        try await changing { state in (try state.deleting(by: person, mayDeleteAny: mayDeleteAny), ()) }
        answering.removeAll()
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

    /// Its space asks `request`: those following it are shown what's asked, and whoever decides
    /// answers through one of them.
    public distributed func asks(_ request: AccessRequest) {
        tellFollowers(.asked(conversationID: conversationID, request))
    }

    /// The answer to `answered`, one of its space's requests, as its space counted it: it opens a
    /// round for its bot, which goes on from it, kept until the bot answers; and those following it
    /// are told, so each stops asking.
    public distributed func answered(_ answered: AccessRequest, _ answer: AccessAnswer, by person: Person) async throws {
        let round = try await changing { state -> ([ConversationEvent], RoundID?) in
            let events = state.answering(answered, answer, by: person)
            if case .answered(_, _, _, let round)? = events.first { return (events, round) }
            return (events, nil)
        }
        tellFollowers(.answered(conversationID: conversationID, answered, answer, by: person, answeredIn: round))
    }

    /// `following`, from `follower`, as swift-chat's room receives its participant's: it follows it
    /// from now on, told what it's doing now, what its space still asks and replies not yet taken,
    /// then each event as it comes; or it no longer follows it. Whoever gave it this conversation
    /// decided it may.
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
            let address = conversationID.address(in: home)
            for event in try await now() { _ = try await follower.told(event, in: address) }
            deliverPendingReplies()
        case .disconnect:
            try await unfollowed(identity)
        }
    }

    /// `message`, from `participant`, as swift-chat's room receives its participant's: what a
    /// follower sends, or something they say in it. What's said is refused from someone who isn't one
    /// of its people.
    public distributed func receive<Participant: ConversationParticipant>(
        _ message: ConversationMessage, from participant: Participant
    ) async throws {
        switch message {
        case .join:
            try await receive(Following.join, from: participant)
            // One of its bots is told again what was said to it and has no answer yet, in the order
            // it was said: a bot keeps nothing, so one that started over learns it here.
            guard case .bot(let bot) = try await participant.participant, state.bots.contains(bot) else { return }
            let address = conversationID.address(in: home)
            for round in state.unanswered {
                let opened: OutboundEvent =
                    switch round.opening {
                    case .said(let message): .said(message, answeredIn: round.id)
                    case .answered(let request, let answer, let person):
                        .answered(conversationID: conversationID, request, answer, by: person, answeredIn: round.id)
                    }
                _ = try await participant.told(opened, in: address)
            }
        case .disconnect:
            try await receive(Following.disconnect, from: participant)
        case .message(let said):
            guard case .person(let person) = try await participant.participant else {
                throw ConversationActorError.saidByABot
            }
            _ = try state.reading(by: person)
            // Its space says whether they may, and whether its bot is still the space's: one it no
            // longer has has left first.
            let bot = state.bots.first
            let botStays = try await itsSpace().saying(by: person, answeredBy: bot)
            if let bot, !botStays { try await botLeft(bot) }
            try await say(
                InboundMessage(
                    id: said.id, channelMessageID: said.channelMessageID, conversationID: conversationID,
                    participantID: ParticipantID(channel: conversationID.channel, rawValue: person.id), person: person,
                    author: said.author, text: said.text, attachments: said.attachments, receivedAt: said.at,
                    to: said.to, through: said.through))
        }
    }

    /// `message`, from `bot`, one of its bots: its reply, kept until one of those following it takes
    /// it; that its turn ended with none; or what it's doing meanwhile, shown to them. Refused from
    /// anyone who isn't one of its bots.
    public distributed func receive<Bot: ConversationParticipant>(_ message: BotMessage, from bot: Bot) async throws {
        guard case .bot(let id) = try await bot.participant, state.bots.contains(id) else {
            throw ConversationRefusal.notInIt
        }
        switch message {
        case .reply(let reply):
            answering[id] = nil
            try await changing { state in (state.replying(reply), ()) }
            deliverPendingReplies()
        case .failure(let failed):
            answering[id] = nil
            let kept = try await changing { state in
                let events = state.failing(failed)
                return (events, !events.isEmpty)
            }
            if kept {
                tellFollowers(
                    .reply(
                        .failed(conversationID: conversationID, turnID: failed.turnID, message: failed.failure.message))
                )
            }
        case .show(let event):
            if case .reply(let reply) = event { shown(reply, by: id) }
            tellFollowers(event)
        }
    }

    /// What `bot` shows of the turn it's answering: what anyone following it from now on is shown
    /// of it, until it ends.
    private func shown(_ reply: ReplyEvent, by bot: BotID) {
        switch reply {
        case .started(_, let turnID), .phase(_, let turnID, _), .keepAlive(_, let turnID, _),
            .status(_, let turnID, _):
            answering[bot] = (turnID, reply)
        case .completed, .failed:
            answering[bot] = nil
        case .step, .partial, .finished:
            break
        }
    }

    /// The actor `follower` no longer following it.
    private func unfollowed(_ follower: VirtualActorID) async throws {
        try await changing { state in (state.followers[follower] == nil ? [] : [.unfollowed(follower)], ()) }
    }

    /// What it's doing now, as one who starts following it is told: the turns its bots are answering
    /// and how far each has got, and what its space still asks.
    private func now() async throws -> [OutboundEvent] {
        var now: [OutboundEvent] = []
        for turn in answering.values {
            now.append(.reply(.started(conversationID: conversationID, turnID: turn.turnID)))
            switch turn.shown {
            case .phase, .keepAlive, .status: now.append(.reply(turn.shown))
            default: break
            }
        }
        // What was asked in it and still waits.
        let address = conversationID.address(in: home)
        return now
            + (try await itsSpace().waiting()).filter { $0.place == address }.map {
                .asked(conversationID: conversationID, $0)
            }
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

    /// `message`, said in it: kept, and told to those following it, answered by its bots in a turn
    /// it names when it's said to them, or to no one in particular. Refused when it's said to
    /// someone not in it.
    private func say(_ message: InboundMessage) async throws {
        guard message.conversationID == conversationID else { throw ConversationActorError.conversationMismatch }
        guard !message.text.trimmed().isEmpty || !message.attachments.isEmpty else {
            throw ConversationActorError.emptyMessage
        }
        let turnID = try state.answers(message) ? RoundID() : nil
        if turnID != nil {
            // A mark a restart left is taken off with the next message to its bots.
            await unnote()
        }
        let said = try await changing { state in
            let events = state.saying(message, answeredIn: turnID)
            return (events, !events.isEmpty)
        }
        // Not back to where it came through, which shows it already.
        if said { tellFollowers(.said(message, answeredIn: turnID), skipping: message.through) }
    }

    /// Marks `message` as noted for its author's memory, for a moment: a mark already shown is
    /// taken off first. It's kept until it's taken off, so one a restart leaves goes with the next
    /// message.
    public distributed func noted(_ message: NotedMessage) async {
        await unnote()
        do {
            try await emit { _ in ([.noted(message)], ()) }
        } catch {
            actorSystem.log.warning(
                "Could not mark a noted message", metadata: ["error": .string(String(describing: error))])
            return
        }
        tellFollowers(.noted(conversationID: conversationID, message))
        unnoting = Task {
            do {
                try await Task.sleep(for: Self.notedFor)
            } catch {
                return
            }
            unnoting = nil
            await takeMarkOff()
        }
    }

    /// Takes the noted message's mark off now, if one is shown.
    private func unnote() async {
        unnoting?.cancel()
        unnoting = nil
        await takeMarkOff()
    }

    private func takeMarkOff() async {
        let taken: NotedMessage?
        do {
            taken = try await emit { state in state.noted.map { ([.unnoted], $0) } ?? ([], nil) }
        } catch {
            actorSystem.log.warning(
                "Could not take a noted mark off", metadata: ["error": .string(String(describing: error))])
            return
        }
        guard let taken else { return }
        tellFollowers(.unnoted(conversationID: conversationID, taken))
    }

    /// `text` told to those following it, as something its space runs on its people's behalf,
    /// such as a reminder, says: not kept, so until one of them takes it, whoever told it tries
    /// again.
    public distributed func notify(_ text: String) async throws {
        let text = text.trimmed()
        guard !text.isEmpty else { throw ConversationActorError.emptyNotification }
        let notice = OutboundEvent.notice(conversationID: conversationID, turnID: nil, text: text)
        guard await tellFollowers(notice).value else { throw ConversationActorError.noConnection }
    }

    /// `text` posted in it by one of its space's objects, as its code says: kept, and told to those
    /// following it.
    public distributed func post(_ text: String, by poster: ObjectPoster) async throws {
        let text = text.trimmed()
        guard !text.isEmpty else { throw ConversationActorError.emptyNotification }
        let post = ObjectPost(by: poster, text: text, at: Date())
        try await changing { _ in ([.posted(post)], ()) }
        tellFollowers(.posted(conversationID: conversationID, post))
    }

    /// Emptied by `person`: refused unless they're one of its people. Its bots empty theirs too.
    public distributed func reset(by person: Person) async throws {
        _ = try state.reading(by: person)
        try await changing { _ in ([.reset], ()) }
        answering.removeAll()
        tellFollowers(.reset(conversationID: conversationID))
    }

    /// What its bots are doing stopped by `person`, everything said kept: refused unless they're
    /// one of its people.
    public distributed func stop(by person: Person) throws {
        _ = try state.reading(by: person)
        tellFollowers(.stopped(conversationID: conversationID, by: person))
    }

    /// Its replies not yet taken told to its followers, each kept until one of them takes it: one
    /// going out already isn't told again meanwhile.
    private func deliverPendingReplies() {
        guard !state.followers.isEmpty else { return }
        for pending in state.pendingReplies where !delivering.contains(pending.turnID) {
            delivering.insert(pending.turnID)
            let telling = tellFollowers(
                .reply(
                    .finished(
                        conversationID: conversationID, turnID: pending.turnID, text: pending.text, at: pending.at)))
            Task {
                let taken = await telling.value
                delivering.remove(pending.turnID)
                guard taken else { return }
                do {
                    try await changing { state in
                        (
                            state.pendingReplies.contains { $0.turnID == pending.turnID }
                                ? [.replyDelivered(pending.turnID)] : [], ()
                        )
                    }
                } catch {
                    actorSystem.log.warning(
                        "A taken reply wasn't kept as delivered",
                        metadata: ["turn": "\(pending.turnID.rawValue)", "error": "\(error)"])
                }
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
    case emptyNotification
    /// A message with no text and nothing attached.
    case emptyMessage
    case noConnection
    /// Its bots answer in turns of their own: they say nothing in it otherwise, for now.
    case saidByABot
    /// What follows it is reached again wherever and whenever it runs: a virtual actor.
    case notLasting

    public var description: String {
        switch self {
        case .conversationMismatch: "the message is for another conversation"
        case .emptyNotification: "the notification has no text"
        case .emptyMessage: "a message must have text, or something attached"
        case .noConnection: "no one following the conversation took it"
        case .saidByABot: "its bots answer in turns of their own"
        case .notLasting: "only what's reached again after a restart follows a conversation"
        }
    }
}
