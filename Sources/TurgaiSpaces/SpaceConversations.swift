import Distributed
import DistributedCluster
import Hail
import TurgaiAgents
import TurgaiBots
import TurgaiCalls
import TurgaiConversations
import TurgaiMemory
import TurgaiPeople

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A space owns its conversations: whoever reaches one reaches it through its space, which settles
/// who's in it, which bots answer and what each turn may do.
extension Space {
    // MARK: Its conversations

    /// Its conversation `id`, which only it reaches.
    func conversation(_ id: ConversationID) async throws -> Conversation {
        try await Conversation.identified(
            by: id, reachedBy: try await state.id.reference(on: actorSystem), on: actorSystem)
    }

    /// Its bot `bot`, in its conversation `id`: a participant there of its own.
    func bot(_ bot: TurgaiAgents.BotID, in id: ConversationID) async throws -> ConversationBot {
        try await ConversationBot.of(
            Role(bot.role), in: id, reachedBy: try await state.id.reference(on: actorSystem), on: actorSystem)
    }

    /// Its bot `bot` in its conversation `id` from now on: the bot follows it, as its room.
    func bring(_ bot: TurgaiAgents.BotID, into id: ConversationID) async throws {
        try await self.bot(bot, in: id).join(try await conversation(id), at: id.address(in: try made().id.address))
    }

    /// What `person` may do in it: refused when they're not in it.
    private func permissions(of person: TurgaiPeople.UserID) throws -> Permissions {
        guard let permissions = try made().permissions(of: person) else { throw SpaceRefusal.notInIt }
        return permissions
    }

    /// Refused once it's archived: it's read, and nothing new is said in it.
    private func inUse() throws {
        guard state.status == .active else { throw ConversationRefusal.spaceArchived }
    }

    /// The conversation `id` started, answered by `bot`, or its main bot when none is asked for,
    /// with `person`, who may use its bots, the first of its people.
    public distributed func start(_ id: ConversationID, with bot: TurgaiAgents.BotID?, by person: TurgaiPeople.UserID)
        async throws
    {
        try inUse()
        guard try permissions(of: person).bots != nil else { throw SpaceRefusal.notAllowed }
        let space = try made()
        let answering = bot ?? space.bots.main.id
        guard space.bots[answering] != nil else { throw SpaceRefusal.noSuchBot(answering) }
        try await conversation(id).start(with: TurgaiConversations.BotID(answering), by: Person(person))
        try await bring(answering, into: id)
    }

    /// `participant` in its conversation `id`, as `adder`, one of its people, adds them: one of its
    /// people, or one of its bots, which `adder` may use.
    public distributed func add(_ participant: Participant, to id: ConversationID, by adder: TurgaiPeople.UserID)
        async throws
    {
        try inUse()
        let adding = try permissions(of: adder)
        let space = try made()
        switch participant {
        case .person(let person):
            guard space.permissions(of: try TurgaiPeople.UserID(person)) != nil else { throw SpaceRefusal.notInIt }
        case .bot(let bot):
            guard adding.bots != nil else { throw SpaceRefusal.notAllowed }
            guard space.bots[inConversations: bot] != nil else {
                throw TurgaiAgents.BotID(role: bot.rawValue).map(SpaceRefusal.noSuchBot) ?? SpaceRefusal.notInIt
            }
        }
        try await conversation(id).add(participant, by: Person(adder))
        if case .bot(let added) = participant, let bot = space.bots[inConversations: added] {
            try await bring(bot.id, into: id)
        }
    }

    /// Its conversation `id`'s chat, as `person` writes in it through one of its integrations: they're
    /// one of its members, unless they're in it already, and one of the conversation's people, which
    /// starts the first time, answered by its main bot.
    public distributed func chat(_ id: ConversationID, writtenBy person: TurgaiPeople.UserID) async throws
        -> Conversation
    {
        try inUse()
        try await admit(person, into: NonEmptySet(.members))
        let conversation = try await conversation(id)
        let main = try made().bots.main.id
        if try await conversation.follow(by: Person(person), startingWith: TurgaiConversations.BotID(main)) {
            try await bring(main, into: id)
        }
        return conversation
    }

    /// Its conversation `id`'s chat, for the integration it's a chat of to follow: what happens in it
    /// shown there.
    public distributed func chat(_ id: ConversationID) async throws -> Conversation {
        try await conversation(id)
    }

    /// `person` in its conversation `id`, as the platform of its chat says: one of its members too,
    /// unless they're in it already.
    public distributed func admitToChat(_ person: TurgaiPeople.UserID, in id: ConversationID) async throws {
        try inUse()
        try await admit(person, into: NonEmptySet(.members))
        try await conversation(id).admit(Person(person))
    }

    /// `person` leaving its conversation `id`.
    public distributed func leave(_ id: ConversationID, as person: TurgaiPeople.UserID) async throws {
        try await conversation(id).leave(Person(person))
    }

    /// Its conversation `id` deleted by `person`: by the only one in it, or by someone who may
    /// delete anyone's here.
    public distributed func delete(_ id: ConversationID, by person: TurgaiPeople.UserID) async throws {
        let mayDeleteAny = try permissions(of: person).deleteConversations
        try await conversation(id).delete(by: Person(person), mayDeleteAny: mayDeleteAny)
    }

    /// Its conversation `id` called `title`, as `person`, one of its people, titles it.
    public distributed func title(_ id: ConversationID, _ title: ConversationTitle, by person: TurgaiPeople.UserID)
        async throws
    {
        _ = try permissions(of: person)
        try await conversation(id).title(title, by: Person(person))
    }

    /// The turn its conversation `id` is running stopped by `person`, one of its people.
    public distributed func stop(_ id: ConversationID, by person: TurgaiPeople.UserID) async throws {
        _ = try permissions(of: person)
        try await conversation(id).stop(by: Person(person))
    }

    /// Its conversation `id` emptied by `person`, one of its people.
    public distributed func reset(_ id: ConversationID, by person: TurgaiPeople.UserID) async throws {
        _ = try permissions(of: person)
        try await conversation(id).reset(by: Person(person))
    }

    // MARK: Watching its conversations

    /// Its conversation `id`, for `person`, one of its people, to follow and say things in: refused
    /// unless they're in it. Whoever follows it sends it what they do there themselves.
    public distributed func conversation(_ id: ConversationID, for person: TurgaiPeople.UserID) async throws
        -> Conversation
    {
        _ = try permissions(of: person)
        let conversation = try await conversation(id)
        _ = try await conversation.reading(by: Person(person))
        return conversation
    }

    /// Whether its bot `bot` is still its own, as `person` says something in one of its
    /// conversations: refused when it isn't in use, or they're not in it.
    public distributed func saying(by person: Person, answeredBy bot: TurgaiConversations.BotID?) throws -> Bool {
        try inUse()
        _ = try permissions(of: try TurgaiPeople.UserID(person))
        guard let bot else { return true }
        return try made().bots[inConversations: bot] != nil
    }

    /// `text` told in its conversation `id`, as something it runs on its people's behalf, such as
    /// a reminder, says.
    public distributed func notify(_ id: ConversationID, _ text: String) async throws {
        try await conversation(id).notify(text)
    }

    /// `text` posted in its conversation `id` by `poster`, one of its objects, as its code says:
    /// kept there.
    public distributed func post(_ text: String, in id: ConversationID, by poster: ObjectPoster) async throws {
        try await conversation(id).post(text, by: poster)
    }

    /// `message` marked in its conversation as noted for its author's memory.
    public distributed func noted(_ message: NotedMessage, in id: ConversationID) async throws {
        try await conversation(id).noted(message)
    }

    // MARK: Reading its conversations

    /// Its conversation `id`, as `person` reads it.
    public distributed func reading(_ id: ConversationID, by person: TurgaiPeople.UserID) async throws
        -> ConversationOutline
    {
        _ = try permissions(of: person)
        return try await conversation(id).reading(by: Person(person))
    }

    /// What's been said in its conversation `id`, as `person` reads it.
    public distributed func history(of id: ConversationID, for person: TurgaiPeople.UserID) async throws
        -> [ConversationHistoryEntry]
    {
        _ = try permissions(of: person)
        return try await conversation(id).history(for: Person(person))
    }

    /// Whether its conversation `id`'s bot is answering, as `person` sees it.
    public distributed func status(of id: ConversationID, for person: TurgaiPeople.UserID) async throws
        -> ConversationStatus
    {
        _ = try permissions(of: person)
        return try await conversation(id).status(for: Person(person))
    }

    /// What the bot of its conversation `id` did in each of its turns, step by step, as `person`,
    /// one of its people, reads them: the earliest first. Its agent there says its own.
    public distributed func turns(in id: ConversationID, for person: TurgaiPeople.UserID) async throws
        -> [ConversationRound]
    {
        _ = try permissions(of: person)
        let conversation = try await conversation(id)
        _ = try await conversation.reading(by: Person(person))
        guard let answering = try await conversation.answeringBot(),
            let bot = try made().bots[inConversations: answering]
        else { return [] }
        let agent = try await ConversationBot.agent(
            of: Role(bot.id.role), in: id, of: try made().id.address, on: actorSystem)
        return RoundRecords.records(from: try await agent.history()).map(ConversationRound.init)
            .sorted { $0.startedAt < $1.startedAt }
    }

    /// The bot that answers in its conversation `id`, as it has it now: none until it has started,
    /// or once the bot has left.
    public distributed func answeringBot(of id: ConversationID) async throws -> Bot? {
        guard let bot = try await conversation(id).answeringBot() else { return nil }
        return try made().bots[inConversations: bot]
    }

    // MARK: Commands given in its conversations

    /// What the bot of its conversation `id` holds in its context, shown to `person`, one of its
    /// people.
    public distributed func showContext(in id: ConversationID, for person: TurgaiPeople.UserID) async throws {
        try inUse()
        try await answering(in: id, for: person).showContext(for: .person(person.actor))
    }

    /// The bot of its conversation `id` trying each of its tools, as `person`, one of its people,
    /// asks.
    public distributed func showDiagnostics(in id: ConversationID, for person: TurgaiPeople.UserID) async throws {
        try inUse()
        try await answering(in: id, for: person).diagnose(for: .person(person.actor))
    }

    /// The bot answering in its conversation `id`, for `person`, one of its people there: refused
    /// unless they are, or when no bot of its answers there.
    private func answering(in id: ConversationID, for person: TurgaiPeople.UserID) async throws -> ConversationBot {
        _ = try permissions(of: person)
        let conversation = try await conversation(id)
        _ = try await conversation.reading(by: Person(person))
        guard let answering = try await conversation.answeringBot(),
            let bot = try made().bots[inConversations: answering]
        else { throw ConversationRefusal.notStarted }
        return try await self.bot(bot.id, in: id)
    }
}

extension Space {
    /// `change`, of its conversation `conversation`, for `people`, its people it changes for: each
    /// of them is told, as their list of conversations has it.
    public distributed func changed(
        _ change: ConversationChange, for people: [Person], in conversation: ConversationID
    ) async throws {
        let address = conversation.address(in: try made().id.address)
        for person in people {
            let user = try await User.identified(by: try TurgaiPeople.UserID(person), on: actorSystem)
            switch change {
            case .joined: try await user.inConversation(address, true)
            case .left: try await user.inConversation(address, false)
            case .deleted: try await user.deleted(address)
            case .said: try await user.said(in: address)
            case .retitled: try await user.retitled(address)
            }
        }
    }
}

/// A conversation a person is in, as their list shows it: what it's called, where it is, and the
/// agent that answers it.
public struct ConversationListing: Hashable, Codable, Sendable {
    public let id: ConversationID
    public let space: SpaceID
    /// The bot that answers in it, when it has one.
    public let bot: TurgaiAgents.BotID?
    /// Its title, or else the first line of the first thing said in it: none until either.
    public let title: String?
    /// How many people are in it.
    public let people: Int

    public init(id: ConversationID, space: SpaceID, bot: TurgaiAgents.BotID?, title: String?, people: Int) {
        self.id = id
        self.space = space
        self.bot = bot
        self.title = title
        self.people = people
    }
}

extension Space {
    /// Its conversation `id`, as `person`'s list shows it: refused unless they're in it.
    public distributed func listing(of id: ConversationID, for person: TurgaiPeople.UserID) async throws
        -> ConversationListing
    {
        let outline = try await reading(id, by: person)
        return ConversationListing(
            id: id, space: try made().id, bot: outline.bot.flatMap { TurgaiAgents.BotID(role: $0.rawValue) },
            title: outline.title, people: outline.people)
    }
}

/// What its conversations ask it and tell it, through the reference each is started with.
extension Space: TurgaiConversations.SpaceReference {}
