import AttributedCalls
import Distributed
import DistributedCluster
import EventSourcing
import RunningActors
import TurgaiAgents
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

    /// Exactly `request`, made through `chain`, decided now, as whoever decides for the space has
    /// it: granted by what its person may do, or by what's shared with them; else its requests
    /// decide: agreed to, allowed once and spent, or refused, with the request that waits for
    /// whoever decides, asked now or before.
    public distributed func decide(_ request: ExactRequest, for chain: CallChain) async throws -> RequestDecision {
        // What was allowed once for the work the call is in, as it waited on it, the call has.
        if chain.scope.allowedOnce.contains(request) { return .granted }
        if try made().allows(request, for: chain.scope.asker) { return .granted }
        let decided = try await requests().decide(request, by: chain.scope.asker, in: chain.place)
        guard let asked = decided.asked else { return decided.decision }
        // Its admins are asked, wherever they are, when it's asked now.
        try await changed(.requests)
        // What one of its own actors asks, working by itself, no turn shows: the chat it works in
        // does too, where whoever decides in it answers it.
        if chain.scope.person == nil, let place = chain.place {
            do {
                try await conversation(try ConversationID(place)).ask(asked)
            } catch {
                actorSystem.log.warning(
                    "Request not shown in its chat", metadata: ["chat": "\(place)", "error": "\(error)"])
            }
        }
        return decided.decision
    }

    /// What's asked of it: its requests, an actor of its own.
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
        guard let space = try? made(), let scope = try? space.scope(of: chain.scope.asker) else { return false }
        return access.allows(scope, calledBy: caller, level)
    }

    /// Whoever this call is on behalf of needing exactly `request`, which their scope didn't allow:
    /// it waits for whoever decides for it. The request that waits, asked now or before; none when
    /// it's allowed after all.
    public distributed func needed(_ request: ExactRequest) async throws -> AccessRequest? {
        guard let chain = CallChain.current else { throw CallOnBehalfOfNoOne(actor: .actor(id)) }
        let decided = try await requests().decide(request, by: chain.scope.asker, in: chain.place)
        if decided.asked != nil { try await changed(.requests) }
        guard case .refused(let open) = decided.decision else { return nil }
        return open
    }

    /// `person`'s answer to the request `id`: only an answer by whoever may decide for what it asks
    /// counts. Those following what it asks are told; the conversation it was asked in shows it,
    /// and the turn that waited for it continues; an object that asked is told.
    public distributed func answer(_ id: AccessRequestID, _ answer: AccessAnswer, by person: UserID) async throws {
        // An answer by someone who isn't in it, or who may not decide for what it asks, doesn't count.
        let space = try made()
        let requests = try await requests()
        guard let open = try await requests.open(id), open.standing == .waiting, space.mayAnswer(open.request, person),
            try await requests.answer(id, answer, sharing: space.sharing(for: open, answer))
        else { return }
        try await changed(.requests)
        if let place = open.place {
            try await conversation(try ConversationID(place)).answered(open, answer, by: Person(person))
        }
    }

    /// What it shares because a request was answered, as its requests say.
    public distributed func share(_ sharing: Sharing) async throws {
        try await run(.share(sharing))
    }

    /// What it agrees to without asking whoever decides, as `person`, one of its people, may read it.
    public distributed func requestPolicy(for person: UserID) async throws -> RequestPolicy {
        guard try made().permissions(of: person) != nil else { throw SpaceRefusal.notInIt }
        return try await requests().policy()
    }

    /// What it agrees to without asking whoever decides, as `person`, who may configure it, says:
    /// what waits for an answer it now agrees to goes on.
    public distributed func setRequestPolicy(_ policy: RequestPolicy, by person: UserID) async throws {
        guard let permissions = try made().permissions(of: person) else { throw SpaceRefusal.notInIt }
        guard permissions.configureSpace else { throw SpaceRefusal.notAllowed }
        guard try await requests().setPolicy(policy) else { return }
        try await changed(.requests)
    }

    /// The scope of work that starts here for `asker`, one of its people or one of its own actors,
    /// as it starts: what's allowed them once is in it, and spent.
    public distributed func opening(scopeOf asker: Party) async throws -> CallScope {
        let scope = try made().scope(of: asker)
        let once = try await requests().spendOnce(for: asker)
        return once.isEmpty ? scope : scope.allowingOnce(once)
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
    public distributed func waiting() async throws -> [AccessRequest] {
        try await requests().waiting()
    }

    /// What waits for an answer `person` may give, oldest first: what its admins are asked.
    public distributed func waiting(answerableBy person: UserID) async throws -> [AccessRequest] {
        let space = try made()
        return try await requests().waiting().filter { space.mayAnswer($0.request, person) }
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
                .botRemoved, .mainChosen, .shared, .invited, .inviteUsed, .inviteTakenBack, .objectJoined, .objectLeft:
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

/// How the space decided exactly a request.
public enum RequestDecision: Codable, Hashable, Sendable {
    case granted
    /// Refused, with the request that waits for whoever decides: asked now, or before and not
    /// answered yet. None when none waits.
    case refused(AccessRequest?)
}
