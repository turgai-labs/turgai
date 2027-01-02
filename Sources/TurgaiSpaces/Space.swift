import AttributedCalls
import Distributed
import DistributedCluster
import EventSourcing
import RunningActors
import TurgaiAgents
import TurgaiBots
import TurgaiCalls
import TurgaiConversations
import TurgaiObjects
import TurgaiPeople
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A space, in a journal of its own: its state is what its events fold to from empty, and each
/// command is decided from it. It settles each chain's scope as the chain starts.
@EventSourced
@VirtualActor
public distributed actor Space {
    public typealias Event = SpaceEvent
    public typealias ActorSystem = ClusterSystem
    public typealias State = SpaceState
    public var state: SpaceState
    /// Who of its people follow what of it now, as swift-chat's room keeps who's online: kept
    /// nowhere else.
    var online: [SpaceTopic: Set<UserID>] = [:]
    /// The last change going out to those following it, each next one told after it.
    var telling: Task<Void, Never>?
    /// The cluster's membership, followed while it runs: a node gone takes its objects there with it.
    private var watchingNodes: Task<Void, Never>?

    public let snapshotting: Snapshotting<SpaceEvent, SpaceState> = .every(
        numberOfEvents: 50,
        retention: .keepLast(2)
    )

    /// It sleeps while none of its people follow anything of it: who's online is kept only here.
    public func shouldDeactivate() async -> Bool {
        online.isEmpty
    }

    /// The space the actor `actor` is: which space it is, its id says.
    public init(actorSystem: ClusterSystem, id actor: VirtualActorID) async throws {
        let id = try SpaceID(of: actor)
        self.actorSystem = actorSystem
        self.state = SpaceDecider.initial(id)
        try await actorSystem.journal.register(actor: self, with: Self.persistenceID(for: id))
        // Which nodes are up, as the cluster says, from what it is now on: its objects on a node
        // that's gone are unavailable until they start again.
        let events = actorSystem.cluster.events
        // The node it runs on is alive, whether or not the cluster has it as a member yet.
        let own = actorSystem.cluster.node
        watchingNodes = Task { [weak self] in
            for await event in events {
                let news: NodesNews
                switch event {
                case .snapshot(let membership):
                    news = .alive(Set(membership.members(atMost: .leaving).map(\.node)).union([own]))
                case .membershipChange(let change) where change.status.isAtLeast(.down): news = .gone(change.node)
                default: continue
                }
                await self?.whenLocal { await $0.nodesChanged(news) }
            }
        }
    }

    deinit {
        watchingNodes?.cancel()
    }

    public static func actorID(for id: SpaceID) -> VirtualActorID {
        id.address.id
    }

    public static func persistenceID(for id: SpaceID) -> String {
        "turgai-space-\(id.rawValue.uuidString)"
    }

    /// The space `id`, wherever and whenever it runs.
    public static func identified(by id: SpaceID, on actorSystem: ClusterSystem) async throws -> Space {
        try await actorSystem.virtualActors.getActor(identifiedBy: actorID(for: id))
    }

    /// The space whose own actor `address` is, as what it owns reaches it: refused for an address
    /// that names no space.
    public static func identified(by address: SpaceAddress, on actorSystem: ClusterSystem) async throws -> Space {
        try await identified(by: try SpaceID(address), on: actorSystem)
    }

    // MARK: Commands

    /// It made by its platform, called `name`, with `admins` deciding for it, `groups` besides its
    /// members group, and `bot` its first bot.
    public distributed func make(
        named name: SpaceName, admins: NonEmptySet<UserID>, groups: [GroupID: Permissions] = [:], bot: Bot
    ) async throws {
        try await run(.makeForPlatform(named: name, admins: admins, groups: groups, bot: bot))
    }

    /// It made, called `name`, with `person` its first admin and `bot` its first bot.
    public distributed func make(named name: SpaceName, by person: UserID, bot: Bot) async throws {
        try await run(.make(named: name, by: person, bot: bot))
    }

    /// `bot` one of its bots, as `person`, who may configure them, adds it.
    public distributed func addBot(_ bot: Bot, by person: UserID) async throws {
        try await run(.addBot(bot, by: person))
    }

    /// Its bot as `bot` says from now on, as `person`, who may configure them, changes it.
    public distributed func changeBot(_ bot: Bot, by person: UserID) async throws {
        try await run(.changeBot(bot, by: person))
    }

    /// The bot `id` removed, as `person`, who may configure them, asks: it's in none of its
    /// conversations any more.
    public distributed func removeBot(_ id: TurgaiAgents.BotID, by person: UserID) async throws {
        try await run(.removeBot(id, by: person))
    }

    /// The bot `id` its main from now on, as `person`, who may configure them, chooses it.
    public distributed func chooseMain(_ id: TurgaiAgents.BotID, by person: UserID) async throws {
        try await run(.chooseMain(id, by: person))
    }

    /// Its admins exactly `admins` from now on, as its platform says.
    public distributed func setAdmins(_ admins: NonEmptySet<UserID>) async throws {
        try await run(.setAdmins(admins))
    }

    /// `person` taking part, as someone writing in it does, in `groups`, as the way they came in
    /// says: unless they're in it already.
    public distributed func admit(_ person: UserID, into groups: NonEmptySet<GroupID>) async throws {
        try await run(.admit(person, into: groups))
    }

    /// It called `name` from now on, as `person`, who may configure it, asks.
    public distributed func rename(to name: SpaceName, by person: UserID) async throws {
        try await run(.rename(to: name, by: person))
    }

    /// A group called `group`, which may what `permissions` says, as `person` makes it.
    public distributed func makeGroup(_ group: GroupID, may permissions: Permissions, by person: UserID) async throws {
        try await run(.makeGroup(group, permissions, by: person))
    }

    /// `group` may what `permissions` says from now on, as `person` sets it.
    public distributed func setPermissions(of group: GroupID, to permissions: Permissions, by person: UserID)
        async throws
    {
        try await run(.setPermissions(group, permissions, by: person))
    }

    /// `group` removed, as `person` asks: no one is in it any more.
    public distributed func removeGroup(_ group: GroupID, by person: UserID) async throws {
        try await run(.removeGroup(group, by: person))
    }

    /// `person`, one of its members, in exactly `groups` from now on, as `placer`, who manages its
    /// people, places them.
    public distributed func place(_ person: UserID, in groups: NonEmptySet<GroupID>, by placer: UserID) async throws {
        try await run(.place(person, inGroups: groups, by: placer))
    }

    /// `person` one of its admins, as `maker` makes them.
    public distributed func makeAdmin(_ person: UserID, by maker: UserID) async throws {
        try await run(.makeAdmin(person, by: maker))
    }

    /// `person` no longer one of its admins, as `remover` asks.
    public distributed func removeAdmin(_ person: UserID, by remover: UserID) async throws {
        try await run(.removeAdmin(person, by: remover))
    }

    /// `invite` open, as whoever made it, who manages its people, asks.
    public distributed func invite(_ invite: SpaceInvite) async throws {
        try await run(.invite(invite))
    }

    /// The invite `id` taken back, as `person`, who manages its people, asks.
    public distributed func takeBack(_ id: SpaceInviteID, by person: UserID) async throws {
        try await run(.takeBack(id, by: person))
    }

    /// `person` joining with the invite whose token hashes to `hash`.
    public distributed func join(with hash: SpaceInviteHash, as person: UserID) async throws {
        try await run(.join(with: hash, as: person, at: Date()))
    }

    /// `person` leaving it.
    public distributed func leave(_ person: UserID) async throws {
        try await run(.leave(person))
    }

    /// It archived, as `person`, who may configure it, asks.
    public distributed func archive(by person: UserID) async throws {
        try await run(.archive(by: person))
        try await tellRuns()
    }

    /// It in use again, as `person`, who may configure it, asks.
    public distributed func unarchive(by person: UserID) async throws {
        try await run(.unarchive(by: person))
        try await tellRuns()
    }

    /// The actions one piece of work through `chain` needs together, decided now, at once: they
    /// may be done, as the space's rules say, a one-time rule used up by it; they may not, as a
    /// rule says of one of them; or whoever decides is asked, now or before, for those no rule
    /// decides, as one request, and it says the request that waits for them. No call waits for
    /// their answer.
    ///
    /// Whom it's for, and what the work went through to do it, the actor system says: the object
    /// whose code does it, or the bot whose turn does. A rule allows it through that one and no
    /// other, so what someone may do themselves says nothing of what a page or a bot may do for
    /// them.
    public distributed func decide(_ actions: [Action], for chain: CallChain) async throws -> ActionDecision {
        // The call reached it last: what came before is what the work went through.
        let own = Self.actorID(for: state.id)
        let path = Call.path.last == own ? Array(Call.path.dropLast()) : Call.path
        let asker = try asking(chain)
        return try await decide(
            actions, for: asker, through: Self.through(path, in: state.id.address),
            stopped: Self.stopped(path, for: asker), in: chain.place)
    }

    /// Whether `using`, one of its objects working by itself through `chain`, may use `used`,
    /// another of them, which it may not read: decided as any action is, for its own work.
    public distributed func decide(using used: SpaceActor, for chain: CallChain) async throws -> ActionDecision {
        let asker = try asking(chain)
        guard case .actor(let using) = asker else { return .refused(.use(used)) }
        let decided = try await decide(
            [.use(used)], for: asker, through: .object(using), stopped: using, in: chain.place)
        // Shared with it while it asked, what it asked is allowed another way: whoever told the space
        // so found nothing waiting yet, so it's looked at once more now that something does.
        guard case .asked(let asked) = decided, try await isShared(used, with: asker) else {
            return decided
        }
        try await close([asked], as: .satisfied)
        return .allowed
    }

    /// Whether the space's object `used` is shared with `asker` to read, as its listing has it now.
    private func isShared(_ used: SpaceActor, with asker: Party) async throws -> Bool {
        guard let identity = DynamicObject.identity(of: VirtualActorID(used)) else { return false }
        let objects = try await DynamicObjects.of(
            reachedBy: try await state.id.reference(on: actorSystem), on: actorSystem)
        guard let access = try await objects.access(of: identity) else { return false }
        return access.allows(try made().scope(of: asker), .read)
    }

    private func decide(
        _ actions: [Action], for asker: Party, through: Through?, stopped: SpaceActor?,
        in place: ConversationAddress?
    ) async throws -> ActionDecision {
        let space = try made()
        // What no rule decides is asked for, together.
        var undecided: [Action] = []
        var used: [Rule] = []
        for action in actions where !undecided.contains(action) {
            switch try space.decision(on: action, for: asker, through: through) {
            case true?: if let once = try space.ruleUsed(by: action, for: asker, through: through) { used.append(once) }
            case false?: return .refused(action)
            case nil: undecided.append(action)
            }
        }
        guard !undecided.isEmpty else {
            // Done now, it uses up what allowed it one time. Used up meanwhile by something else
            // that was done, it's decided again, as things are now.
            for rule in used where try await run(.useUp(rule)).isEmpty {
                return try await decide(actions, for: asker, through: through, stopped: stopped, in: place)
            }
            return .allowed
        }
        let asked = Request.Asked(
            id: Request.ID(UUID()), actions: undecided, by: asker, through: through, named: try name(of: through),
            stopped: stopped, place: place)
        let asking = try await requests().ask(asked)
        if asking.new { await show(asking.waits) }
        return .asked(asking.waits)
    }

    /// What `through` is called, as people know it: a bot's name, or an object's.
    private func name(of through: Through?) throws -> String? {
        switch through {
        case .bot(let role): try made().bots.all.first { $0.id.role == role }?.name.rawValue
        case .object(let object): object.name
        case nil: nil
        }
    }

    /// `requests`, each waiting, close with no answer, as `closing` says: whoever's work stopped
    /// for each is told, those following what's asked of the space are told, and each conversation
    /// one was asked in shows it closed.
    func close(_ requests: [Request.Asked], as closing: Request.Closing) async throws {
        let closed = try await self.requests().close(Set(requests.map(\.id)), as: closing)
        guard !closed.isEmpty else { return }
        try await changed(.requests)
        for asked in closed {
            guard let place = asked.place else { continue }
            try await conversation(try ConversationID(place)).closed(asked, as: closing)
        }
    }

    /// `open`, asked just now, shown to whoever decides, wherever they are: those following what's
    /// asked of it are told, and the conversation it was asked in shows it, with what answers it.
    private func show(_ open: Request.Asked) async {
        do {
            try await changed(.requests)
            if let place = open.place { try await conversation(try ConversationID(place)).ask(open) }
        } catch {
            actorSystem.log.warning(
                "A request wasn't shown to whoever decides", metadata: ["request": "\(open.id)", "error": "\(error)"])
        }
    }

    /// Whom the work through `chain` is for, as the actor system says: refused when it says no
    /// one, and when the chain says someone else.
    private func asking(_ chain: CallChain) throws -> Party {
        let own = CallActor.virtual(Self.actorID(for: state.id))
        let asker = try Party.asking(at: own)
        guard asker == chain.scope.asker else { throw CallForSomeoneElse(actor: own, asker: asker) }
        return asker
    }

    /// What work that went through `path` goes through to ask for something: the last of this
    /// space's objects or bots it reached, whose code or whose turn makes the request. None for
    /// work that went through neither.
    static func through(_ path: [VirtualActorID], in space: SpaceAddress) -> Through? {
        for id in path.reversed() {
            guard let actor = id.spaceActor, actor.space == space else { continue }
            if DynamicObject.identity(of: id) != nil { return .object(actor) }
            // A built-in object, as search is: what's done through it is done through it.
            if actor.first.kind == "builtin" { return .object(actor) }
            if let role = ConversationBot.role(ofBot: id) { return .bot(role.rawValue) }
            switch AgentPlace(id) {
            case .answering(let role, _)?, .asked(let role, _)?: return .bot(role.rawValue)
            case .toolRun(_, let caller, _, _)?: return .bot(caller.rawValue)
            case nil: continue
            }
        }
        return nil
    }

    /// Whose work stops for what work for `asker`, having gone through `path`, asks: the bot whose
    /// answering it is part of; or, for one of the space's objects working by itself, that object.
    /// No one's, for what a person does with no bot answering them.
    static func stopped(_ path: [VirtualActorID], for asker: Party) -> SpaceActor? {
        if let bot = path.first(where: { ConversationBot.role(ofBot: $0) != nil }) { return bot.spaceActor }
        guard case .actor(let actor) = asker, DynamicObject.identity(of: VirtualActorID(actor)) != nil else {
            return nil
        }
        return actor
    }

    /// Its requests: an actor of their own.
    func requests() async throws -> SpaceRequests {
        try await SpaceRequests.of(state.id, on: actorSystem)
    }

    /// Whether work with `chain`, calling through `caller`, may go as far as `level` with something
    /// `access` says who may use, as the space has whoever asked now: the groups they're in and
    /// what they may do. Not if they're not in it. It changes nothing, so it's read as the space
    /// is, without waiting on a change being made.
    public distributed func decide(
        _ access: Access, _ level: AccessLevel, for chain: CallChain, calledBy caller: CallActor?
    ) -> Bool {
        guard let space = try? made(), let asker = try? asking(chain), let scope = try? space.scope(of: asker) else {
            return false
        }
        return access.allows(scope, calledBy: caller, level)
    }

    /// `person`'s answer to the request `id`: only an answer by someone who decides for the space
    /// counts. It makes the space's rules: from now on, or for one time, for whoever asked, through
    /// what they asked through. Whoever's work stopped for the request is told, and so is whoever's
    /// stopped for another the rules decide now; those following what's asked of it are told; and
    /// the conversation it was asked in shows the answer.
    public distributed func answer(_ id: Request.ID, _ answer: Request.Answer, by person: UserID) async throws {
        let space = try made()
        let requests = try await requests()
        guard let asked = try await requests.waiting(id), space.mayAnswer(person) else { return }
        // Ruled first: whoever's told asks again, and finds it so.
        let rules = space.rules(answering: asked, answer)
        for rule in rules { try await run(.rule(rule)) }
        guard try await requests.answer(id, answer) else { return }
        var settled = [asked]
        if rules.contains(where: { !$0.once }) {
            // What else waits that the space's rules decide from now on is decided: it closes, and
            // whoever's work stopped for it asks again.
            let ruled = try made()
            let decided = try await requests.waiting().filter { other in
                other.actions.allSatisfy { action in
                    (try? ruled.decision(on: action, for: other.by, through: other.through, lasting: true)) ?? nil != nil
                }
            }
            settled += try await requests.close(Set(decided.map(\.id)), as: .satisfied)
        }
        try await changed(.requests)
        for request in settled {
            guard let place = request.place else { continue }
            try await conversation(try ConversationID(place)).answered(request, answer, by: Person(person))
        }
    }

    /// The scope of work that starts here for `asker`, one of its people or one of its own actors,
    /// as it starts.
    public distributed func opening(scopeOf asker: Party) async throws -> CallScope {
        try made().scope(of: asker)
    }

    /// The scope of work that starts here for `person`, one of its conversations' people: theirs,
    /// as above.
    public distributed func opening(scopeFor person: Person) async throws -> CallScope {
        try await opening(scopeOf: .person(try UserID(person).actor))
    }

    // MARK: Queries

    /// Whom a call `person` makes here is on behalf of, and what's shared with them: refused when
    /// they're not in it.
    public distributed func scope(of person: UserID) throws -> CallScope {
        try made().scope(of: person)
    }

    /// Whether it's in use: none before it's made.
    public distributed func status() -> SpaceStatus? {
        state.status
    }

    /// It as `person`'s list shows it: none before it's made, or when they're not in it.
    public distributed func listing(for person: UserID) -> SpaceListing? {
        state.listing(for: person)
    }

    /// Who's in it, as `person`, who may see its people, sees them: guests aren't among them.
    public distributed func people(for person: UserID) throws -> [UserID: Set<GroupID>] {
        try made().people(for: person)
    }

    /// Its bots, the main first, as `person`, who may use them, sees them.
    public distributed func bots(for person: UserID) throws -> [Bot] {
        let space = try made()
        guard let permissions = space.permissions(of: person) else { throw SpaceRefusal.notInIt }
        guard permissions.bots != nil else { throw SpaceRefusal.notAllowed }
        return space.bots.all
    }

    /// Its bot `id`, as it is now: none once it's removed, or when it never was one of its bots.
    public distributed func bot(_ id: TurgaiAgents.BotID) -> Bot? {
        state.space?.bots[id]
    }

    /// Its main bot: who answers when no other is asked for.
    public distributed func mainBot() throws -> Bot {
        try made().bots.main
    }

    /// Its groups, each with what it may, as `person`, one of its people, sees them.
    public distributed func groups(for person: UserID) throws -> [GroupID: Permissions] {
        let space = try made()
        guard space.permissions(of: person) != nil else { throw SpaceRefusal.notInIt }
        return space.groups
    }

    /// The invites that still work, as `person`, who manages its people, sees them.
    public distributed func openInvites(for person: UserID) throws -> [SpaceInvite] {
        let space = try made()
        guard let permissions = space.permissions(of: person) else { throw SpaceRefusal.notInIt }
        guard permissions.people == .manage else { throw SpaceRefusal.notAllowed }
        return space.openInvites(at: Date())
    }

    /// What waits for an answer.
    public distributed func waiting() async throws -> [Request.Asked] {
        try await requests().waiting()
    }

    /// What waits for an answer `person` may give, oldest first: what its admins are asked.
    public distributed func waiting(answerableBy person: UserID) async throws -> [Request.Asked] {
        let space = try made()
        return space.mayAnswer(person) ? try await requests().waiting() : []
    }

    // MARK: Running

    /// What `command` makes happen, decided from its state once every earlier decision is applied,
    /// and emitted.
    @discardableResult
    func run(_ command: SpaceCommand) async throws -> [SpaceEvent] {
        let events = try await emit { state in
            let events = try SpaceDecider.decide(command, state)
            return (events, events)
        }
        await tellPeople(about: events)
        for topic in SpaceTopic.changed(by: events) {
            do {
                try await changed(topic)
            } catch {
                actorSystem.log.warning(
                    "Those following a space weren't told", metadata: ["topic": "\(topic)", "error": "\(error)"])
            }
        }
        return events
    }

    /// Its people told what `events` change of the spaces they're in: one joined or left it, or
    /// it's listed differently to all of them.
    private func tellPeople(about events: [SpaceEvent]) async {
        let address = state.id.address
        for event in events {
            let told: [(TurgaiPeople.UserID, isIn: Bool?)]
            switch event {
            case .made(_, let admins, _, _):
                told = admins.elements.map { ($0, true) }
            case .joined(let person, _):
                told = [(person, true)]
            case .left(let person):
                told = [(person, false)]
            case .named, .archived, .unarchived, .placed, .adminMade, .adminSteppedDown, .permissionsSet, .groupRemoved:
                let people = state.space.map { Set($0.admins.elements).union($0.members.keys) } ?? []
                told = people.map { ($0, nil) }
            case .integrationAdded, .integrationChanged, .integrationRemoved, .groupMade, .botAdded, .botChanged,
                .botRemoved, .mainChosen, .shared, .ruled, .ruleUsed, .rulesDropped, .invited, .inviteUsed, .inviteTakenBack, .objectJoined, .objectLeft:
                told = []
            }
            for (person, isIn) in told {
                do {
                    let user = try await User.identified(by: person, on: actorSystem)
                    if let isIn { try await user.inSpace(address, isIn) } else { try await user.relisted(address) }
                } catch {
                    actorSystem.log.error(
                        "A person wasn't told of their space",
                        metadata: ["space": "\(address)", "person": "\(person)", "error": "\(error)"])
                }
            }
        }
    }

    /// It, once it's made: refused before.
    func made() throws(SpaceRefusal) -> SpaceState.Space {
        try state.made()
    }

    public func handleEvent(_ event: SpaceEvent) {
        state = SpaceDecider.evolve(state, event)
    }
}

/// How the space decided what some work needs, at once.
public enum ActionDecision: Codable, Hashable, Sendable {
    /// It may be done.
    case allowed
    /// It may not: a rule of the space says this, of what was asked for, never may.
    case refused(Action)
    /// Whoever decides was asked, now or before, and hasn't answered: the request that waits for
    /// them. It doesn't run, and nothing was refused.
    case asked(Request.Asked)
}
