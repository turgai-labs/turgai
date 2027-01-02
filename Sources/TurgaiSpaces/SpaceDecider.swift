import AttributedCalls
import DistributedCluster
import Hail
import TurgaiAgents
import TurgaiCalls
import TurgaiObjects
import TurgaiPeople
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What happened in a space: to its people and groups, and to what's asked of it.
public enum SpaceEvent: Hashable, Codable, Sendable {
    /// It was made, called `name`, with `admins` deciding for it, `groups`, each with what it may,
    /// its members group among them, and its first bot, its main.
    case made(SpaceName, admins: NonEmptySet<TurgaiPeople.UserID>, groups: [GroupID: Permissions], main: Bot)
    /// It's called `name`, as an admin since named it.
    case named(SpaceName)
    /// Someone is in it, in `inGroups`.
    case joined(TurgaiPeople.UserID, inGroups: NonEmptySet<GroupID>)
    /// Someone is in exactly `inGroups` from now on.
    case placed(TurgaiPeople.UserID, inGroups: NonEmptySet<GroupID>)
    /// Someone left it.
    case left(TurgaiPeople.UserID)
    /// Someone is one of its admins, who may do everything in it: in it from now on, if they
    /// weren't.
    case adminMade(TurgaiPeople.UserID)
    /// Someone is no longer one of its admins: they're in `inGroups`, and may what those may.
    case adminSteppedDown(TurgaiPeople.UserID, inGroups: NonEmptySet<GroupID>)
    /// A group was made, which may what `permissions` says.
    case groupMade(GroupID, Permissions)
    /// A group may what `permissions` says from now on.
    case permissionsSet(GroupID, Permissions)
    /// A group is gone: whoever was in it is in their other groups.
    case groupRemoved(GroupID)
    /// A bot was added.
    case botAdded(Bot)
    /// A bot is as `bot` says from now on: what it's called, how it behaves, or what thinks for it.
    case botChanged(Bot)
    /// A bot is gone: it's in none of its conversations any more.
    case botRemoved(BotID)
    /// The bot is the main one from now on: the one that answers when no other is asked for, or
    /// the one asked for is gone.
    case mainChosen(BotID)
    /// An integration is a way into it from a platform: it runs while it's enabled.
    case integrationAdded(Integration)
    /// An integration is as it says from now on.
    case integrationChanged(Integration)
    /// An integration is no way into it any more.
    case integrationRemoved(IntegrationID)
    /// It shared what an answer to one of its requests shared: how what it allows was kept before
    /// its rules were.
    case shared(Sharing)
    /// A rule of its own from now on, in place of one that said otherwise of the same.
    case ruled(Rule)
    /// A rule for one time was used up by what it allowed.
    case ruleUsed(Rule)
    /// Its rules for what goes through `through` are gone, as what they went through is.
    case rulesDropped(through: Through)
    /// Someone who manages its people made an invite.
    case invited(SpaceInvite)
    /// Someone joined with the invite, which is spent.
    case inviteUsed(SpaceInviteID, by: TurgaiPeople.UserID)
    /// The invite was taken back.
    case inviteTakenBack(SpaceInviteID)
    /// It was archived: it's kept to be read, and nothing new happens in it.
    case archived(by: TurgaiPeople.UserID)
    /// It's in use again.
    case unarchived(by: TurgaiPeople.UserID)
    /// One of its objects started on `node`, where it's reached while that node is up.
    case objectJoined(ObjectIdentity, on: Cluster.Node)
    /// The node one of its objects last started on is gone: it's unavailable until it starts again.
    case objectLeft(ObjectIdentity)
}

/// Where one of a space's objects is, as it last joined: on a node, or gone with the node it was on.
public enum ObjectPresence: Hashable, Codable, Sendable {
    case on(Cluster.Node)
    case gone
}

/// What a space is asked to do, and by whom.
public enum SpaceCommand: Hashable, Sendable {
    /// Make it, called `name`, with `person` its first admin and `bot` its first bot.
    case make(named: SpaceName, by: TurgaiPeople.UserID, bot: Bot)
    /// Make it as its platform says: called `name`, with `admins` deciding for it, `groups` besides
    /// its members group, and `bot` its first bot.
    case makeForPlatform(
        named: SpaceName, admins: NonEmptySet<TurgaiPeople.UserID>, groups: [GroupID: Permissions], bot: Bot)
    /// It as the accounts that sign in to it say it is: called `name`, `admins` its admins and
    /// `others` its members.
    /// Its admins are exactly `admins` from now on, as its platform says.
    case setAdmins(NonEmptySet<TurgaiPeople.UserID>)
    /// `person` takes part, as someone writing in it does, in `groups`: the way they came in says
    /// which.
    case admit(TurgaiPeople.UserID, into: NonEmptySet<GroupID>)
    case rename(to: SpaceName, by: TurgaiPeople.UserID)
    case makeGroup(GroupID, Permissions, by: TurgaiPeople.UserID)
    case setPermissions(GroupID, Permissions, by: TurgaiPeople.UserID)
    case removeGroup(GroupID, by: TurgaiPeople.UserID)
    /// `person`, one of its members, is in exactly `inGroups` from now on.
    case place(TurgaiPeople.UserID, inGroups: NonEmptySet<GroupID>, by: TurgaiPeople.UserID)
    case makeAdmin(TurgaiPeople.UserID, by: TurgaiPeople.UserID)
    case removeAdmin(TurgaiPeople.UserID, by: TurgaiPeople.UserID)
    case addBot(Bot, by: TurgaiPeople.UserID)
    case changeBot(Bot, by: TurgaiPeople.UserID)
    case removeBot(BotID, by: TurgaiPeople.UserID)
    case chooseMain(BotID, by: TurgaiPeople.UserID)
    case addIntegration(Integration, by: TurgaiPeople.UserID)
    case changeIntegration(Integration, by: TurgaiPeople.UserID)
    case removeIntegration(IntegrationID, by: TurgaiPeople.UserID)
    case invite(SpaceInvite)
    case takeBack(SpaceInviteID, by: TurgaiPeople.UserID)
    /// `person` joins with the invite whose token hashes to `hash`, at `now`.
    case join(with: SpaceInviteHash, as: TurgaiPeople.UserID, at: Date)
    case leave(TurgaiPeople.UserID)
    case archive(by: TurgaiPeople.UserID)
    case unarchive(by: TurgaiPeople.UserID)
    /// `rule` is its own from now on, as someone who decides for it answered.
    case rule(Rule)
    /// `rule`, for one time, is used up by what it allowed.
    case useUp(Rule)
    /// What goes through `through` is gone: its rules for it go too.
    case dropRules(through: Through)
    /// One of its objects started on `node`.
    case objectJoined(ObjectIdentity, on: Cluster.Node)
    /// `nodes` are gone: its objects that last started on one of them are unavailable.
    case nodesGone(Set<Cluster.Node>)
}

/// A space a person is in, as their list shows it: what it's called, whether it's in use, and
/// what they may do in it.
public struct SpaceListing: Hashable, Codable, Sendable {
    public let id: SpaceID
    public let name: SpaceName
    public let status: SpaceStatus
    public let permissions: Permissions

    public init(id: SpaceID, name: SpaceName, status: SpaceStatus, permissions: Permissions) {
        self.id = id
        self.name = name
        self.status = status
        self.permissions = permissions
    }
}

/// Why a space didn't do what it was asked.
public enum SpaceRefusal: Error, Equatable, Codable, Sendable, CustomStringConvertible {
    /// It's made already.
    case alreadyMade
    /// It isn't made yet.
    case notMadeYet
    /// A guest neither makes a space nor joins one.
    case guestsStayOut
    /// Whoever asked may not do that here.
    case notAllowed
    /// They're not in it.
    case notInIt
    /// They're its last admin: someone else has to be one first.
    case lastAdmin
    /// It has no group by that name.
    case noSuchGroup(GroupID)
    /// It has a group by that name already.
    case groupExists(GroupID)
    /// Its members group stays: whoever joins it is in it.
    case membersGroupStays
    /// The guests group stays: a guest coming into the space is in it.
    case guestsGroupStays
    /// Someone is in that group and no other: they're placed in another first.
    case someoneIsOnlyIn(GroupID)
    /// They're one of its admins, who are in every group.
    case anAdmin
    /// It has no bot like that.
    case noSuchBot(BotID)
    /// It has that bot already.
    case botExists(BotID)
    /// Its main bot stays: another is chosen as main first.
    case mainBotStays
    /// It has no integration like that.
    case noSuchIntegration(IntegrationID)
    /// It has that integration already.
    case integrationExists(IntegrationID)
    /// No invite like it works: it was used, taken back, or ran out, or there never was one.
    case inviteDoesNotWork
    /// It's archived: it's read, and nothing new happens in it.
    case archived

    public var description: String {
        switch self {
        case .alreadyMade: "This space is made already."
        case .notMadeYet: "This space isn't made yet."
        case .guestsStayOut: "A guest can't make or join a space: sign in first."
        case .notAllowed: "You're not allowed to do that in this space."
        case .notInIt: "You're not in this space."
        case .lastAdmin: "You're its last admin: make someone else an admin first."
        case .noSuchGroup(let group): "This space has no group called \(group)."
        case .groupExists(let group): "This space has a group called \(group) already."
        case .membersGroupStays: "The members group stays: whoever joins the space is in it."
        case .guestsGroupStays: "The guests group stays: a guest coming into the space is in it."
        case .someoneIsOnlyIn(let group): "Someone is in \(group) and no other group: place them in another first."
        case .anAdmin: "They're an admin: admins are in every group."
        case .noSuchBot: "This space has no such bot."
        case .botExists: "This space has that bot already."
        case .mainBotStays: "The main bot stays: choose another as main first."
        case .noSuchIntegration: "This space has no such integration."
        case .integrationExists: "This space has that integration already."
        case .inviteDoesNotWork: "This invite doesn't work: it's been used, taken back, or has run out."
        case .archived: "This space is archived: what's in it can be read, and nothing new happens in it."
        }
    }
}

/// A space through its life: before it's made, in use, or archived. What each holds is what it
/// can do: only making works before it's made.
public enum SpaceState: Hashable, Codable, Sendable {
    /// Nothing has happened to it yet: what its events fold from.
    case empty(SpaceID)
    case active(Space)
    /// Kept to be read: nothing new happens in it.
    case archived(Space)

    public var id: SpaceID {
        switch self {
        case .empty(let id): id
        case .active(let space), .archived(let space): space.id
        }
    }

    /// It, once it's made.
    public var space: Space? {
        switch self {
        case .empty: nil
        case .active(let space), .archived(let space): space
        }
    }

    /// It, once it's made: refused before.
    func made() throws(SpaceRefusal) -> Space {
        guard let space else { throw .notMadeYet }
        return space
    }

    /// Whether it's in use, once it's made.
    public var status: SpaceStatus? {
        switch self {
        case .empty: nil
        case .active: .active
        case .archived: .archived
        }
    }

    /// It as `person`'s list shows it: none before it's made, or when they're not in it.
    public func listing(for person: TurgaiPeople.UserID) -> SpaceListing? {
        guard let space, let status, let permissions = space.permissions(of: person) else { return nil }
        return SpaceListing(
            id: space.id, name: space.name, status: status, permissions: permissions)
    }
}

extension SpaceState {
    /// A made space: its admins, who may do everything in it; its members, each in some of its
    /// groups; its groups, each with what it may; who may run each exact request it decides; and
    /// what's asked of it until it's answered.
    public struct Space: Hashable, Codable, Sendable {
        public let id: SpaceID
        public fileprivate(set) var name: SpaceName
        /// Who decides for it: never no one.
        public fileprivate(set) var admins: NonEmptySet<TurgaiPeople.UserID>
        /// Everyone else in it, each with the groups they're in.
        public fileprivate(set) var members: [TurgaiPeople.UserID: NonEmptySet<GroupID>]
        /// Its groups, each with what it may.
        public fileprivate(set) var groups: [GroupID: Permissions]
        /// Its bots: never none, one of them its main.
        public fileprivate(set) var bots: Bots
        /// Its ways in from platforms, by id.
        public fileprivate(set) var integrations: [IntegrationID: Integration]
        /// The invites made that aren't spent, by id.
        public fileprivate(set) var invites: [SpaceInviteID: SpaceInvite]
        /// What it decided about requests from then on: what may run, and what never may, for whom
        /// and through what. The rest, whoever decides for it is asked.
        public fileprivate(set) var rules: Set<Rule>
        /// Where its objects are, each as it last joined: one that never did is asleep, reached as
        /// it's called.
        public fileprivate(set) var objects: [ObjectIdentity: ObjectPresence] = [:]

        fileprivate init(
            id: SpaceID, name: SpaceName, admins: NonEmptySet<TurgaiPeople.UserID>, groups: [GroupID: Permissions],
            main: Bot
        ) {
            self.id = id
            self.name = name
            self.admins = admins
            self.members = [:]
            self.groups = groups
            self.bots = Bots(main: main)
            self.integrations = [:]
            self.invites = [:]
            self.rules = []
        }

        private enum CodingKeys: String, CodingKey {
            case id, name, admins, members, groups, bots, integrations, invites, rules, objects
        }

        /// What a space kept before it had rules: who may run each exact request it decided.
        private enum KeptBefore: String, CodingKey {
            case access
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(SpaceID.self, forKey: .id)
            name = try values.decode(SpaceName.self, forKey: .name)
            admins = try values.decode(NonEmptySet<TurgaiPeople.UserID>.self, forKey: .admins)
            members = try values.decode([TurgaiPeople.UserID: NonEmptySet<GroupID>].self, forKey: .members)
            groups = try values.decode([GroupID: Permissions].self, forKey: .groups)
            bots = try values.decode(Bots.self, forKey: .bots)
            integrations = try values.decode([IntegrationID: Integration].self, forKey: .integrations)
            invites = try values.decode([SpaceInviteID: SpaceInvite].self, forKey: .invites)
            objects = try values.decodeIfPresent([ObjectIdentity: ObjectPresence].self, forKey: .objects) ?? [:]
            if let rules = try values.decodeIfPresent(Set<Rule>.self, forKey: .rules) {
                self.rules = rules
            } else {
                // As it was kept before: each grant, with whom it was shared to run.
                let access =
                    try decoder.container(keyedBy: KeptBefore.self)
                    .decodeIfPresent([Grant: Access].self, forKey: .access) ?? [:]
                rules = Set(
                    access.flatMap { grant, access in
                        Sharing(grant, with: Set(access.levels.filter { $0.value == .read }.keys)).rules
                    })
            }
        }

        /// What `person` may do here: everything for an admin, what their groups may for anyone else,
        /// and none when they're not in it.
        public func permissions(of person: TurgaiPeople.UserID) -> Permissions? {
            if admins.contains(person) { return .all }
            return members[person].map { $0.elements.compactMap { groups[$0] }.reduce(.none) { $0.union($1) } }
        }

        /// Which of its people, admins or members, `actor` is the own actor of: none for someone not
        /// in it.
        public func person(_ actor: UserAddress) -> TurgaiPeople.UserID? {
            admins.elements.union(members.keys).first { $0.actor == actor }
        }

        /// Whether `person` is in it: one of its admins, or of its members.
        public func has(_ person: TurgaiPeople.UserID) -> Bool {
            admins.contains(person) || members[person] != nil
        }

        /// The groups whatever's shared with a group reaches `person` through: an admin's are all of
        /// them.
        public func groupsReaching(_ person: TurgaiPeople.UserID) -> Set<GroupID> {
            admins.contains(person) ? Set(groups.keys) : members[person]?.elements ?? []
        }

        /// Who's in it, each with the groups they're in, as `person`, one of them who may see its
        /// people, sees them: guests aren't among them.
        public func people(for person: TurgaiPeople.UserID) throws(SpaceRefusal) -> [TurgaiPeople.UserID: Set<GroupID>]
        {
            guard let permissions = permissions(of: person) else { throw .notInIt }
            guard permissions.people != nil else { throw .notAllowed }
            let everyone = admins.elements.union(members.keys).filter { !$0.isGuest }
            return Dictionary(uniqueKeysWithValues: everyone.map { ($0, groupsReaching($0)) })
        }

        /// Whom a call `person` makes here is on behalf of: them, in this space, with what they may
        /// do in it, the groups they're in, and what it allows them whatever their work goes
        /// through. Refused when they're not in it.
        public func scope(of person: TurgaiPeople.UserID) throws(SpaceRefusal) -> CallScope {
            guard let permissions = permissions(of: person) else { throw .notInIt }
            return scope(of: .person(person.actor), may: permissions, in: groupsReaching(person))
        }

        /// Whom work `asker` asks for here is for: one of its people, as above; or one of its own
        /// actors, which is in no group and may only what a rule allows it. Refused for anyone
        /// else: someone who isn't in it, and an actor that isn't its own.
        public func scope(of asker: Party) throws(SpaceRefusal) -> CallScope {
            switch asker {
            case .person(let actor):
                guard let person = person(actor) else { throw .notInIt }
                return try scope(of: person)
            case .actor(let actor):
                guard actor.space == id.address else { throw .notInIt }
                return scope(of: asker, may: .none, in: [])
            }
        }

        /// The scope of `asker`, who may what `permissions` says and is in `groups`: with what its
        /// rules allow them through anything.
        private func scope(of asker: Party, may permissions: Permissions, in groups: Set<GroupID>) -> CallScope {
            let asThem = CallScope(asker, in: id.address, may: permissions, groups: groups, granted: [])
            let allowed = rules.filter { $0.allows && $0.through == nil && $0.whom.includes(asThem) }
            let never = rules.filter { !$0.allows && $0.through == nil && $0.whom.includes(asThem) }.map(\.what)
            return CallScope(
                asker, in: id.address, may: permissions, groups: groups,
                granted: Set(allowed.map(\.what)).subtracting(never))
        }

        /// What it says of exactly `request`, asked for `asker` by work that goes through
        /// `through`: that it may run, that it never may, or nothing, which whoever decides for it
        /// is asked. A rule says, when one covers it; with none, whoever may run any request may
        /// run one their work goes through nothing to make, and no other. Refused when `asker`
        /// isn't in it.
        /// `lasting`, only its rules from now on count: what's decided whenever it's asked.
        public func decision(on action: Action, for asker: Party, through: Through?, lasting: Bool = false)
            throws(SpaceRefusal) -> Bool?
        {
            let scope = try scope(of: asker)
            let counted = (lasting ? rules.filter { !$0.once } : Array(rules)) + Search.rules(in: id.address)
            if let ruled = counted.decision(on: action, for: scope, through: through) { return ruled }
            return through == nil && scope.permissions.requests == .runAny ? true : nil
        }

        /// The rule for one time that `action`, done for `asker` through `through`, uses up: none
        /// when a rule from now on allows it too.
        public func ruleUsed(by action: Action, for asker: Party, through: Through?) throws(SpaceRefusal) -> Rule? {
            (Array(rules) + Search.rules(in: id.address)).used(by: action, for: try scope(of: asker), through: through)
        }

        /// The invites that still work at `now`, the earliest made first.
        public func openInvites(at now: Date) -> [SpaceInvite] {
            invites.values.filter { $0.works(at: now) }.sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
        }

        /// Whether `person` may answer what's asked of it: who decides for it. Not someone who
        /// isn't in it.
        public func mayAnswer(_ person: TurgaiPeople.UserID) -> Bool {
            permissions(of: person)?.requests != nil
        }

        /// The rules answering `open` as `answer` makes, through what they asked through: for good,
        /// one for whoever asked, or one for each group they're in; once, one for whoever asked, for
        /// one time; no, none.
        public func rules(answering open: Request.Asked, _ answer: Request.Answer) -> [Rule] {
            let whom: [Audience]
            switch answer {
            case .no:
                return []
            case .once:
                // For one time, for whoever asked: what's asked for again uses it up.
                return open.grants.map { Rule($0, for: Audience(open.by), through: open.through, allows: true, once: true) }
            case .always, .never:
                whom = [Audience(open.by)]
            case .everyone:
                // Everyone in the groups whoever asked is in; an actor is in none, so it alone.
                if case .person(let actor) = open.by, let person = person(actor) {
                    whom = groupsReaching(person).sorted { $0.rawValue < $1.rawValue }.map { .group(id.address, $0) }
                } else {
                    whom = [Audience(open.by)]
                }
            }
            return open.grants.flatMap { grant in
                whom.map { Rule(grant, for: $0, through: open.through, allows: answer.allows) }
            }
        }

        /// Whether `person` may do what `allows` says with what they may.
        fileprivate func check(_ person: TurgaiPeople.UserID, _ allows: (Permissions) -> Bool) throws(SpaceRefusal) {
            guard let permissions = permissions(of: person) else { throw .notInIt }
            guard allows(permissions) else { throw .notAllowed }
        }
    }
}

/// A space's bots: never none, one of them its main.
public struct Bots: Hashable, Codable, Sendable {
    /// The one that answers when no other is asked for, or the one asked for is gone.
    public fileprivate(set) var main: Bot
    public fileprivate(set) var others: [BotID: Bot]

    fileprivate init(main: Bot) {
        self.main = main
        self.others = [:]
    }

    /// The bot `id` names, when it has it.
    public subscript(id: BotID) -> Bot? {
        id == main.id ? main : others[id]
    }

    /// All of them, the main first.
    public var all: [Bot] {
        [main] + others.values.sorted { $0.name.rawValue < $1.name.rawValue }
    }
}

/// What an answer shared, before a space had rules: who may run what the grant covers, through
/// anything, or, for one of the space's own actors, as its own work.
public struct Sharing: Hashable, Codable, Sendable {
    public let grant: Grant
    public let audiences: Set<Audience>

    public init(_ grant: Grant, with audiences: Set<Audience>) {
        self.grant = grant
        self.audiences = audiences
    }

    /// The rules it is, as a space's rules keep it: one for each audience, which may run what the
    /// grant covers. One of the space's own actors may as its own work; anyone else, through
    /// anything.
    public var rules: [Rule] {
        audiences.map { audience in
            guard case .actor(.virtual(let id)) = audience, let actor = id.spaceActor else {
                return Rule(grant, for: audience, through: nil, allows: true)
            }
            return Rule(grant, for: audience, through: .object(actor), allows: true)
        }
    }
}

/// What a space does: from a command and its state, what happens, or why it won't; and from what
/// happened, its state. Deciding never changes it; evolving never refuses.
public enum SpaceDecider {
    /// A space nothing has happened to yet.
    public static func initial(_ id: SpaceID) -> SpaceState {
        .empty(id)
    }

    /// What happens when `state` is asked to do `command`.
    public static func decide(_ command: SpaceCommand, _ state: SpaceState) throws(SpaceRefusal) -> [SpaceEvent] {
        switch state {
        case .empty: try deciding(command, unmade: state.id)
        case .active(let space): try deciding(command, in: space, archived: false)
        case .archived(let space): try deciding(command, in: space, archived: true)
        }
    }

    /// `state` after `event`: the one place it changes.
    public static func evolve(_ state: SpaceState, _ event: SpaceEvent) -> SpaceState {
        switch (state, event) {
        case (.empty(let id), .made(let name, let admins, let groups, let main)):
            .active(SpaceState.Space(id: id, name: name, admins: admins, groups: groups, main: main))
        case (.empty, _):
            state
        case (.active(let space), .archived):
            .archived(space)
        case (.archived(let space), .unarchived):
            .active(space)
        case (.active(let space), _):
            .active(evolving(space, event))
        case (.archived(let space), _):
            .archived(evolving(space, event))
        }
    }

    /// The space after `events`, in order.
    public static func evolve(_ state: SpaceState, _ events: [SpaceEvent]) -> SpaceState {
        events.reduce(state, evolve)
    }

    // MARK: Deciding

    private static func deciding(_ command: SpaceCommand, unmade id: SpaceID) throws(SpaceRefusal) -> [SpaceEvent] {
        switch command {
        case .make(let name, let person, let bot):
            guard !person.isGuest else { throw .guestsStayOut }
            return [.made(name, admins: NonEmptySet(person), groups: [.members: .members, .guests: .none], main: bot)]
        case .makeForPlatform(let name, let admins, let groups, let bot):
            return [
                .made(
                    name, admins: admins,
                    groups: groups.merging([.members: .members, .guests: .none]) { made, _ in made }, main: bot)
            ]
        case .objectJoined, .nodesGone:
            return []
        default:
            throw .notMadeYet
        }
    }

    private static func deciding(_ command: SpaceCommand, in space: SpaceState.Space, archived: Bool)
        throws(SpaceRefusal)
        -> [SpaceEvent]
    {
        switch command {
        case .make, .makeForPlatform:
            throw .alreadyMade
        case .setAdmins(let admins):
            return having(space, admins: admins.elements)
        case .admit(let person, let groups):
            guard !space.has(person) else { return [] }
            if let unknown = groups.elements.first(where: { space.groups[$0] == nil }) { throw .noSuchGroup(unknown) }
            return [.joined(person, inGroups: groups)]
        case .rename(let name, let person):
            try space.check(person) { $0.configureSpace }
            return name == space.name ? [] : [.named(name)]
        case .makeGroup(let group, let permissions, let person):
            try space.check(person) { $0.configureSpace }
            guard space.groups[group] == nil else { throw .groupExists(group) }
            return [.groupMade(group, permissions)]
        case .setPermissions(let group, let permissions, let person):
            try space.check(person) { $0.configureSpace }
            guard let current = space.groups[group] else { throw .noSuchGroup(group) }
            return current == permissions ? [] : [.permissionsSet(group, permissions)]
        case .removeGroup(let group, let person):
            try space.check(person) { $0.configureSpace }
            guard group != .members else { throw .membersGroupStays }
            guard group != .guests else { throw .guestsGroupStays }
            guard space.groups[group] != nil else { return [] }
            guard !space.members.values.contains(NonEmptySet(group)) else { throw .someoneIsOnlyIn(group) }
            return [.groupRemoved(group)]
        case .place(let person, let groups, let placer):
            try space.check(placer) { $0.people == .manage }
            guard !space.admins.contains(person) else { throw .anAdmin }
            guard let current = space.members[person] else { throw .notInIt }
            if let unknown = groups.elements.first(where: { space.groups[$0] == nil }) { throw .noSuchGroup(unknown) }
            return current == groups ? [] : [.placed(person, inGroups: groups)]
        case .makeAdmin(let person, let maker):
            try space.check(maker) { $0.configureSpace }
            guard space.has(person) else { throw .notInIt }
            return space.admins.contains(person) ? [] : [.adminMade(person)]
        case .removeAdmin(let person, let remover):
            try space.check(remover) { $0.configureSpace }
            return try steppingDown(space, person)
        case .addBot(let bot, let person):
            try space.check(person) { $0.bots == .configure }
            guard space.bots[bot.id] == nil else { throw .botExists(bot.id) }
            return [.botAdded(bot)]
        case .changeBot(let bot, let person):
            try space.check(person) { $0.bots == .configure }
            guard let current = space.bots[bot.id] else { throw .noSuchBot(bot.id) }
            return current == bot ? [] : [.botChanged(bot)]
        case .removeBot(let id, let person):
            try space.check(person) { $0.bots == .configure }
            guard id != space.bots.main.id else { throw .mainBotStays }
            return space.bots[id] == nil ? [] : [.botRemoved(id)]
        case .chooseMain(let id, let person):
            try space.check(person) { $0.bots == .configure }
            guard space.bots[id] != nil else { throw .noSuchBot(id) }
            return id == space.bots.main.id ? [] : [.mainChosen(id)]
        case .addIntegration(let integration, let person):
            try space.check(person) { $0.integrations }
            guard space.integrations[integration.id] == nil else { throw .integrationExists(integration.id) }
            return [.integrationAdded(integration)]
        case .changeIntegration(let integration, let person):
            try space.check(person) { $0.integrations }
            guard let current = space.integrations[integration.id] else { throw .noSuchIntegration(integration.id) }
            return current == integration ? [] : [.integrationChanged(integration)]
        case .removeIntegration(let id, let person):
            try space.check(person) { $0.integrations }
            return space.integrations[id] == nil ? [] : [.integrationRemoved(id)]
        case .invite(let invite):
            try space.check(invite.by) { $0.people == .manage }
            guard !archived else { throw .archived }
            return [.invited(invite)]
        case .takeBack(let id, let person):
            try space.check(person) { $0.people == .manage }
            return space.invites[id] == nil ? [] : [.inviteTakenBack(id)]
        case .join(let hash, let person, let now):
            guard !person.isGuest else { throw .guestsStayOut }
            guard !archived else { throw .archived }
            guard let invite = space.invites.values.first(where: { $0.hash == hash }), invite.works(at: now) else {
                throw .inviteDoesNotWork
            }
            guard !space.has(person) else { return [] }
            return [.inviteUsed(invite.id, by: person), .joined(person, inGroups: NonEmptySet(.members))]
        case .leave(let person):
            guard space.has(person) else { throw .notInIt }
            guard !space.admins.contains(person) || space.admins.count > 1 else { throw .lastAdmin }
            return [.left(person)]
        case .archive(let person):
            try space.check(person) { $0.configureSpace }
            return archived ? [] : [.archived(by: person)]
        case .unarchive(let person):
            try space.check(person) { $0.configureSpace }
            return archived ? [.unarchived(by: person)] : []
        case .rule(let rule):
            return space.rules.contains(rule) ? [] : [.ruled(rule)]
        case .useUp(let rule):
            return rule.once && space.rules.contains(rule) ? [.ruleUsed(rule)] : []
        case .dropRules(let through):
            return space.rules.contains { $0.isGone(with: through) } ? [.rulesDropped(through: through)] : []
        case .objectJoined(let identity, let node):
            return space.objects[identity] == .on(node) ? [] : [.objectJoined(identity, on: node)]
        case .nodesGone(let nodes):
            return space.objects.compactMap { identity, presence -> ObjectIdentity? in
                guard case .on(let node) = presence, nodes.contains(node) else { return nil }
                return identity
            }
            .sorted { $0.rawValue < $1.rawValue }.map(SpaceEvent.objectLeft)
        }
    }

    /// Its admins becoming exactly `admins`: each who isn't one is made one; then each who's no
    /// longer one steps down into the members group.
    private static func having(_ space: SpaceState.Space, admins: Set<TurgaiPeople.UserID>) -> [SpaceEvent] {
        guard !admins.isEmpty else { return [] }
        let making = admins.subtracting(space.admins.elements).sorted { $0.key < $1.key }.map(SpaceEvent.adminMade)
        let stepping = space.admins.elements.subtracting(admins).sorted { $0.key < $1.key }
            .map { SpaceEvent.adminSteppedDown($0, inGroups: NonEmptySet(.members)) }
        return making + stepping
    }

    /// `person` no longer one of its admins, into the members group: refused for its last admin.
    private static func steppingDown(_ space: SpaceState.Space, _ person: TurgaiPeople.UserID) throws(SpaceRefusal)
        -> [SpaceEvent]
    {
        guard space.admins.contains(person) else { return [] }
        guard space.admins.count > 1 else { throw .lastAdmin }
        return [.adminSteppedDown(person, inGroups: NonEmptySet(.members))]
    }

    // MARK: Evolving

    private static func evolving(_ space: SpaceState.Space, _ event: SpaceEvent) -> SpaceState.Space {
        var next = space
        switch event {
        case .made, .archived, .unarchived:
            break
        case .objectJoined(let identity, let node):
            next.objects[identity] = .on(node)
        case .objectLeft(let identity):
            next.objects[identity] = .gone
        case .named(let name):
            next.name = name
        case .joined(let person, let groups), .placed(let person, let groups):
            next.members[person] = groups
        case .left(let person):
            next.members[person] = nil
            // Its last admin never leaves: deciding refuses it.
            next.admins = space.admins.removing(person) ?? space.admins
        case .adminMade(let person):
            next.admins = space.admins.inserting(person)
            next.members[person] = nil
        case .adminSteppedDown(let person, let groups):
            // Its last admin never steps down: deciding refuses it.
            next.admins = space.admins.removing(person) ?? space.admins
            next.members[person] = groups
        case .botAdded(let bot):
            next.bots.others[bot.id] = bot
        case .botChanged(let bot):
            if bot.id == space.bots.main.id { next.bots.main = bot } else { next.bots.others[bot.id] = bot }
        case .botRemoved(let id):
            // Never the main: deciding refuses it.
            next.bots.others[id] = nil
            next.rules = space.rules.filter { !$0.isGone(with: .bot(id.role)) }
        case .mainChosen(let id):
            // One of its others: deciding says so.
            guard let chosen = space.bots.others[id] else { return next }
            next.bots.others[id] = nil
            next.bots.others[space.bots.main.id] = space.bots.main
            next.bots.main = chosen
        case .integrationAdded(let integration), .integrationChanged(let integration):
            next.integrations[integration.id] = integration
        case .integrationRemoved(let id):
            next.integrations[id] = nil
        case .groupMade(let group, let permissions), .permissionsSet(let group, let permissions):
            next.groups[group] = permissions
        case .groupRemoved(let group):
            next.groups[group] = nil
            // No one is in it alone: deciding refuses that.
            next.members = space.members.compactMapValues { $0.removing(group) }
        case .shared(let sharing):
            next.rules.formUnion(sharing.rules)
        case .ruled(let rule):
            next.rules = space.rules.filter { !rule.replaces($0) }.union([rule])
        case .ruleUsed(let rule):
            next.rules.remove(rule)
        case .rulesDropped(let through):
            next.rules = space.rules.filter { !$0.isGone(with: through) }
        case .invited(let invite):
            next.invites[invite.id] = invite
        case .inviteUsed(let id, _), .inviteTakenBack(let id):
            next.invites[id] = nil
        }
        return next
    }
}

extension SpaceTopic {
    /// What of a space `events` change, as those following it see it: its people as they come, go
    /// or move between groups; its bots; its integrations. What each group may changes what each
    /// person may see of its bots and integrations.
    public static func changed(by events: [SpaceEvent]) -> Set<SpaceTopic> {
        var changed: Set<SpaceTopic> = []
        for event in events {
            switch event {
            case .made:
                changed.formUnion([.people, .bots, .integrations])
            case .joined, .placed, .left, .adminMade, .adminSteppedDown:
                changed.insert(.people)
            case .groupMade, .permissionsSet, .groupRemoved:
                changed.formUnion([.people, .bots, .integrations])
            case .botAdded, .botChanged, .botRemoved, .mainChosen:
                changed.insert(.bots)
            case .integrationAdded, .integrationChanged, .integrationRemoved, .archived, .unarchived:
                changed.insert(.integrations)
            case .named, .shared, .ruled, .ruleUsed, .rulesDropped, .invited, .inviteUsed, .inviteTakenBack, .objectJoined, .objectLeft:
                break
            }
        }
        return changed
    }
}
