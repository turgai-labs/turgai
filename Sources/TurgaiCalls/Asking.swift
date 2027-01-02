#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

public import ScopedEffect
import VirtualActors

/// A tool's command, and where: what can be allowed. A rule is about one, with everything under
/// where it says; with no scope, it's the command wherever it goes. Nothing here knows what a
/// command means: its tool names it, and a space compares them.
public struct Grant: Hashable, Sendable, CustomStringConvertible {
    public let command: CommandName
    /// Where, widest first: it's about whatever goes there or under it.
    public let scope: [String]

    public init(_ command: CommandName, scope: [String] = []) {
        self.command = command
        self.scope = scope
    }

    /// Whether it's about `action`: its command, going where this says or under it.
    public func covers(_ action: Action) -> Bool {
        command == action.command && action.place.scope.starts(with: scope)
    }

    /// As the people deciding read it: `http.send at example.com`.
    public var description: String {
        scope.isEmpty ? "\(command)" : "\(command) at \(scope.joined(separator: "/"))"
    }
}

/// One thing about to be done, compared as a value: the command that does it, and where this one
/// goes, as its effect says.
public struct Action: Hashable, Sendable, CustomStringConvertible {
    public let command: CommandName
    /// Where it goes, how much of that allowing it for good allows, and how people read it.
    public let place: EffectPlace

    public init(_ command: CommandName, at place: EffectPlace) {
        self.command = command
        self.place = place
    }

    /// What `effect` asks leave for when no tool's command made it: by its own name, where it goes.
    public init(_ effect: some PlacedEffect) {
        self.init(effect.command, at: effect.place)
    }

    /// As the people deciding read it: `GET https://example.com`.
    public var description: String { place.words }

    /// Exactly it: its command, where this one goes.
    public var exactly: Grant { Grant(command, scope: place.scope) }

    /// What allowing it for good allows: its command, as far as its effect says that goes.
    public var grant: Grant { Grant(command, scope: Array(place.scope.prefix(place.lasting))) }

    /// One of the space's objects used by another, for its own work: a space's own command, as no
    /// tool makes it.
    public static func use(_ object: SpaceActor) -> Action {
        Action(
            CommandName(tool: "object", command: "use"),
            at: EffectPlace(scope: [object.name], words: "use \(object.name)"))
    }
}

/// What a piece of work goes through to ask for something: the one whose code, or whose turn,
/// makes the request. A rule allows it through that one and no other.
public enum Through: Hashable, Codable, Sendable, CustomStringConvertible {
    /// One of the space's objects, such as a page: its code makes the request.
    case object(SpaceActor)
    /// One of the space's bots, by its role, in whichever conversation it answers: its turn makes
    /// the request.
    case bot(String)

    public var description: String {
        switch self {
        case .object(let object): object.name
        case .bot(let role): role
        }
    }
}

/// What a space decided about a grant: whether what it's about may be done, for whom, and
/// through what; from now on, or once.
public struct Rule: Hashable, Codable, Sendable {
    public let what: Grant
    /// Whom it's for: one person, a group, everyone, or one of the space's own actors working by
    /// itself.
    public let whom: Audience
    /// What the work goes through: none for what was shared before a rule said, which is through
    /// anything.
    public let through: Through?
    /// Whether it may be done: never, when not.
    public let allows: Bool
    /// Whether it's for one time: the action it allows uses it up.
    public let once: Bool

    public init(_ what: Grant, for whom: Audience, through: Through?, allows: Bool, once: Bool = false) {
        self.what = what
        self.whom = whom
        self.through = through
        self.allows = allows
        self.once = once
    }

    private enum CodingKeys: String, CodingKey {
        case what, whom, through, allows, once
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        what = try values.decode(Grant.self, forKey: .what)
        whom = try values.decode(Audience.self, forKey: .whom)
        through = try values.decodeIfPresent(Through.self, forKey: .through)
        allows = try values.decode(Bool.self, forKey: .allows)
        // Kept before a rule could be for one time: from then on.
        once = try values.decodeIfPresent(Bool.self, forKey: .once) ?? false
    }

    /// Whether it's about `action`, done for `scope` through `through`.
    public func covers(_ action: Action, for scope: CallScope, through: Through?) -> Bool {
        what.covers(action) && whom.includes(scope) && (self.through == nil || self.through == through)
    }

    /// Whether it takes the place of `other`: a rule about the same thing, for the same audience,
    /// through the same, whichever way each decides it.
    public func replaces(_ other: Rule) -> Bool {
        what == other.what && whom == other.whom && through == other.through
    }

    /// Whether it goes once `through` is gone: a rule for what goes through it, or for it working
    /// by itself.
    public func isGone(with through: Through) -> Bool {
        if self.through == through { return true }
        guard case .object(let object) = through else { return false }
        return whom == .actor(.virtual(VirtualActorID(object)))
    }
}

extension Collection<Rule> {
    /// The rules about `action`, done for `scope` through `through`.
    public func about(_ action: Action, for scope: CallScope, through: Through?) -> [Rule] {
        filter { $0.covers(action, for: scope, through: through) }
    }

    /// What they say of `action`, done for `scope` through `through`: that it may be done, that
    /// it never may, or nothing. A rule that never allows it counts before one that does.
    public func decision(on action: Action, for scope: CallScope, through: Through?) -> Bool? {
        let covering = about(action, for: scope, through: through)
        guard !covering.isEmpty else { return nil }
        return covering.allSatisfy(\.allows)
    }

    /// The one-time rule `action` uses up as it's done, when only a one-time rule allows it: none
    /// when a rule from now on allows it too, or none allows it.
    public func used(by action: Action, for scope: CallScope, through: Through?) -> Rule? {
        let covering = about(action, for: scope, through: through)
        guard covering.allSatisfy(\.allows), !covering.contains(where: { !$0.once }) else { return nil }
        return covering.first
    }
}

/// One of a space's own actors, as its id places it: its space, then each kind and name down to
/// it, such as the object `coffee-counter`, or the bot of one of its conversations.
public struct SpaceActor: Hashable, Codable, Sendable, CustomStringConvertible {
    /// A kind, and a name of that kind.
    public struct Step: Hashable, Codable, Sendable {
        public let kind: String
        public let name: String

        public init(_ kind: String, _ name: String) {
            self.kind = kind
            self.name = name
        }
    }

    public let space: SpaceAddress
    /// Its own kind and name, or the actor of its space it's under.
    public let first: Step
    /// The kinds and names after the first, down to its own.
    public let rest: [Step]

    public init(in space: SpaceAddress, _ first: Step, _ rest: [Step] = []) {
        self.space = space
        self.first = first
        self.rest = rest
    }

    /// Each kind and name, down to its own.
    public var steps: [Step] { [first] + rest }

    /// What it's called: its own name.
    public var name: String { (rest.last ?? first).name }

    public var description: String { name }
}

/// Who asks something of a space: one of its people, or one of its own actors, doing its own work.
public enum Party: Hashable, Codable, Sendable {
    case person(UserAddress)
    case actor(SpaceActor)

    /// The person, when it's one.
    public var person: UserAddress? {
        if case .person(let person) = self { person } else { nil }
    }
}

/// A request: someone's work asks whoever decides for its space to allow what no rule decides. It
/// waits for an answer; answered, or closed with none, it's ended, and whoever's work stopped for
/// it is told. It's a value: what was asked, and how it stands. A space's requests keep them.
public struct Request: Hashable, Codable, Sendable, Identifiable {
    /// What was asked.
    public let asked: Asked
    /// How it stands.
    public private(set) var standing: Standing

    public init(_ asked: Asked, standing: Standing = .waiting) {
        self.asked = asked
        self.standing = standing
    }

    public var id: ID { asked.id }

    /// Whether it waits for an answer.
    public var isWaiting: Bool { standing == .waiting }

    /// How it ended, while whoever's work stopped for it isn't told yet.
    public var untold: Ending? {
        if case .ended(let ending, false) = standing, asked.stopped != nil { ending } else { nil }
    }

    /// It, answered as `answer` says, when it waits: none when it doesn't.
    public func answered(_ answer: Answer) -> Request? {
        isWaiting ? Request(asked, standing: .ended(.answered(answer), told: false)) : nil
    }

    /// It, closed with no answer as `closing` says, when it waits: none when it doesn't.
    public func closed(_ closing: Closing) -> Request? {
        isWaiting ? Request(asked, standing: .ended(.closed(closing), told: false)) : nil
    }

    /// It, with whoever's work stopped for it told how it ended: none when it hasn't ended, or
    /// they're told already.
    public func told() -> Request? {
        guard case .ended(let ending, false) = standing else { return nil }
        return Request(asked, standing: .ended(ending, told: true))
    }

    /// How a request stands.
    public enum Standing: Hashable, Codable, Sendable {
        /// Waiting for an answer.
        case waiting
        /// Ended, as `ending` says; `told` once whoever's work stopped for it knows.
        case ended(Ending, told: Bool)
    }

    /// Which request it is.
    public struct ID: Hashable, Codable, Sendable, CustomStringConvertible {
        public let rawValue: UUID

        public init(_ rawValue: UUID) {
            self.rawValue = rawValue
        }

        public var description: String { rawValue.uuidString }
    }

    /// What's asked: the actions one piece of work needs together, whom for, through what, and
    /// whose work stopped for it.
    public struct Asked: Hashable, Sendable, Identifiable {
        public let id: ID
        /// What the work needs, in the order asked: one thing, or several together.
        public let actions: [Action]
        /// Whom it's for: who asked.
        public let by: Party
        /// What the work goes through to do it: none for work that goes through nothing of the
        /// space's.
        public let through: Through?
        /// What that's called, as people know it, when it was asked: a bot's name, or an object's.
        public let named: String?
        /// Whose work stopped for it, and goes on once it ends: a bot answering in a conversation,
        /// or one of the space's objects working by itself. None when no one's did, as for what a
        /// person does on a page.
        public let stopped: SpaceActor?
        /// The conversation it was asked in, when it was asked in one: it's shown there.
        public let place: ConversationAddress?

        public init(
            id: ID, actions: [Action], by: Party, through: Through? = nil, named: String? = nil,
            stopped: SpaceActor? = nil, place: ConversationAddress? = nil
        ) {
            self.id = id
            self.actions = actions
            self.by = by
            self.through = through
            self.named = named
            self.stopped = stopped
            self.place = place
        }

        /// What it's about: what the rules made by answering it cover, one for each action, once
        /// each.
        public var grants: [Grant] {
            actions.reduce(into: []) { grants, action in
                if !grants.contains(action.grant) { grants.append(action.grant) }
            }
        }

        /// Whether asking for `actions` together, for `asker`, through `through`, by work of
        /// `stopped`, is asking this again: it's about every one of them.
        public func asks(_ actions: [Action], for asker: Party, through: Through?, stopped: SpaceActor?) -> Bool {
            by == asker && self.through == through && self.stopped == stopped
                && actions.allSatisfy { action in grants.contains { $0.covers(action) } }
        }

        /// Whether it goes once the object `object` is gone: asked through it, by it, for its
        /// work, or to use it.
        public func isGone(with object: SpaceActor) -> Bool {
            through == .object(object) || by == .actor(object) || stopped == object || actions.contains(.use(object))
        }

        /// How it's asked in a conversation: what's asked for, through what, and, when answering
        /// for good decides more than that, what it decides.
        public var words: String {
            let who = named ?? through.map { "\($0)" } ?? "I"
            let asked =
                actions.count == 1
                ? "May \(who): \(actions[0])?"
                : "May \(who):\n" + actions.map { "- \($0)" }.joined(separator: "\n")
            // Allowing it for good allows no more than what's asked.
            guard grants != actions.map(\.exactly) else { return asked }
            return "\(asked)\nFrom now on: \(grants.map(\.description).joined(separator: "; "))."
        }
    }

    /// An answer to a request, by someone who decides for its space.
    public enum Answer: Hashable, Codable, Sendable {
        /// It may be done one time.
        case once
        /// It may be done from now on, for whoever asked, through what they asked through.
        case always
        /// It may be done from now on, for everyone in the groups whoever asked is in, through
        /// what they asked through.
        case everyone
        /// Not this time: asked for again, it's asked again.
        case no
        /// It may never be done, for whoever asked, through what they asked through: it isn't
        /// asked again.
        case never

        /// Whether it lets what was asked for be done.
        public var allows: Bool {
            switch self {
            case .once, .always, .everyone: true
            case .no, .never: false
            }
        }

        /// The answer, said with what it answers: what whoever asked is told.
        public func said(about asked: Asked) -> String {
            let exactly = asked.actions.map(\.description).joined(separator: "; ")
            let lasting = asked.grants.map(\.description).joined(separator: "; ")
            return switch self {
            case .once: "Allowed once: \(exactly)"
            case .always: "Allowed from now on: \(lasting)"
            case .everyone: "Allowed for everyone here from now on: \(lasting)"
            case .no: "Not allowed: \(exactly)"
            case .never: "Never allowed: \(lasting)"
            }
        }
    }

    /// Why a request closed with no answer.
    public enum Closing: String, Hashable, Codable, Sendable {
        /// What it asked was allowed some other way, as when the object it asks to use was shared.
        case satisfied
        /// Whoever asked no longer needs it, or what it was for is gone.
        case withdrawn
    }

    /// How a request ended.
    public enum Ending: Hashable, Codable, Sendable {
        case answered(Answer)
        case closed(Closing)

        /// Whether the work that stopped for it asks again, and finds how it's decided now; it's
        /// refused when not.
        public var asksAgain: Bool {
            switch self {
            case .answered(let answer): answer.allows
            case .closed(.satisfied): true
            case .closed(.withdrawn): false
            }
        }
    }

    /// What a space's requests are told to do.
    public enum Command: Hashable, Sendable {
        /// Someone's work asks for what `asked` says.
        case ask(Asked)
        /// The request is answered, by someone who may decide for it.
        case answer(ID, Answer)
        /// The requests, each still waiting, close with no answer.
        case close(Set<ID>, Closing)
        /// Whoever's work stopped for the request was told how it ended.
        case told(ID)
    }

    /// What happened to a space's requests.
    public enum Event: Hashable, Codable, Sendable {
        case asked(Asked)
        case answered(ID, Answer)
        case closed(ID, Closing)
        case told(ID)
    }
}

extension [Request] {
    /// Those that wait for an answer, oldest asked first.
    public var waiting: [Request.Asked] {
        filter(\.isWaiting).map(\.asked)
    }

    /// The request that waits for what `asked` says someone's work asks for: the one that asks
    /// the same already.
    public func waiting(for asked: Request.Asked) -> Request.Asked? {
        waiting.first { $0.asks(asked.actions, for: asked.by, through: asked.through, stopped: asked.stopped) }
    }

    /// Those that ended, and whose work stopped for them isn't told yet.
    public var untold: [Request] {
        filter { $0.untold != nil }
    }

    /// What happens when they're told to do `command`: nothing, for what doesn't apply to them as
    /// they are.
    public func decide(_ command: Request.Command) -> [Request.Event] {
        switch command {
        case .ask(let asked):
            // Asked already, it's the request that waits.
            waiting(for: asked) == nil && !contains { $0.id == asked.id } ? [.asked(asked)] : []
        case .answer(let id, let answer):
            first { $0.id == id }?.answered(answer) == nil ? [] : [.answered(id, answer)]
        case .close(let ids, let closing):
            filter { ids.contains($0.id) && $0.isWaiting }.map { .closed($0.id, closing) }
        case .told(let id):
            first { $0.id == id }?.told() == nil ? [] : [.told(id)]
        }
    }

    /// What they become after `event`: those that wait, and those ended whose work that stopped for
    /// them isn't told yet. One that's ended with no one to tell, or whose someone is told, is kept
    /// no longer.
    public func evolve(_ event: Request.Event) -> [Request] {
        let next: [Request]
        switch event {
        case .asked(let asked):
            next = self + [Request(asked)]
        case .answered(let id, let answer):
            next = map { $0.id == id ? $0.answered(answer) ?? $0 : $0 }
        case .closed(let id, let closing):
            next = map { $0.id == id ? $0.closed(closing) ?? $0 : $0 }
        case .told(let id):
            next = map { $0.id == id ? $0.told() ?? $0 : $0 }
        }
        return next.filter { $0.isWaiting || $0.untold != nil }
    }
}

// MARK: - What was kept before

extension CommandName {
    /// The HTTP tool's command that sends a request.
    static let httpSend = CommandName(tool: "http", command: "send")
}

extension EffectPlace {
    /// Where `url` goes: its host, with its port when it names one, then its path; allowed for
    /// good at its host.
    static func web(_ url: String, words: String) -> EffectPlace {
        EffectPlace(scope: webScope(url), lasting: 1, words: words)
    }

    static func webScope(_ url: String) -> [String] {
        let components = URLComponents(string: url)
        let host = (components?.host ?? "").lowercased() + (components?.port.map { ":\($0)" } ?? "")
        return [host] + (components?.path ?? "").split(separator: "/").map(String.init)
    }

    /// Where the file at `path` is, with nothing in its path that goes back up.
    static func fileScope(_ path: String) -> [String] {
        URL(fileURLWithPath: path).standardizedFileURL.path.split(separator: "/").map(String.init)
    }
}

extension Action: Codable {
    private enum CodingKeys: String, CodingKey {
        case command, place
        case http, readFile, listFiles, writeFile, program, use
    }

    private struct Web: Decodable { let method: String, url: String, body: Data }
    private struct Read: Decodable { let path: String }
    private struct Written: Decodable { let path: String, content: String }
    private struct Run: Decodable {
        let run: String, arguments: [String], directory: String
        enum CodingKeys: String, CodingKey {
            case run = "_0"
            case arguments
            case directory = "in"
        }

        var place: EffectPlace {
            EffectPlace(
                scope: [directory, run] + arguments, words: ([run] + arguments).joined(separator: " ") + " (in \(directory))")
        }
    }
    private struct Used: Decodable {
        let object: SpaceActor
        enum CodingKeys: String, CodingKey { case object = "_0" }
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if values.contains(.place) {
            self.init(
                try values.decode(CommandName.self, forKey: .command), at: try values.decode(EffectPlace.self, forKey: .place))
            return
        }
        // Kept by kind before a command had a name: each as the command that does it asks for it
        // now.
        if let web = try values.decodeIfPresent(Web.self, forKey: .http) {
            let sent = web.body.isEmpty ? "" : "\n\(String(decoding: web.body, as: UTF8.self))"
            self.init(.httpSend, at: .web(web.url, words: "\(web.method) \(web.url)\(sent)"))
        } else if let read = try values.decodeIfPresent(Read.self, forKey: .readFile) {
            self.init(
                CommandName(tool: "file", command: "read"),
                at: EffectPlace(scope: EffectPlace.fileScope(read.path), words: "read \(read.path)"))
        } else if let listed = try values.decodeIfPresent(Read.self, forKey: .listFiles) {
            self.init(
                CommandName(tool: "file", command: "list"),
                at: EffectPlace(scope: EffectPlace.fileScope(listed.path), words: "list \(listed.path)"))
        } else if let written = try values.decodeIfPresent(Written.self, forKey: .writeFile) {
            self.init(
                CommandName(tool: "file", command: "write"),
                at: EffectPlace(
                    scope: EffectPlace.fileScope(written.path), words: "write \(written.path)\n\(written.content)"))
        } else if let run = try values.decodeIfPresent(Run.self, forKey: .command) {
            self.init(CommandName(tool: "terminal", command: "run"), at: run.place)
        } else if let run = try values.decodeIfPresent(Run.self, forKey: .program) {
            self.init(CommandName(tool: "process", command: "run"), at: run.place)
        } else {
            self = .use(try values.decode(Used.self, forKey: .use).object)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(command, forKey: .command)
        try values.encode(place, forKey: .place)
    }
}

extension Grant: Codable {
    private enum CodingKeys: String, CodingKey {
        case command, scope
        case at, http, exactly
    }

    private struct At: Decodable { let action: String, location: String }
    private struct Endpoint: Decodable { let method: String, endpoint: String }
    private struct Exactly: Decodable {
        let action: Action
        enum CodingKeys: String, CodingKey { case action = "_0" }
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if values.contains(.scope) {
            self.init(
                try values.decode(CommandName.self, forKey: .command), scope: try values.decode([String].self, forKey: .scope))
        } else if let at = try values.decodeIfPresent(At.self, forKey: .at) {
            // Something done at a location, a URL: a file's, or else the web's, whatever its method.
            if at.location.hasPrefix("file://") {
                self.init(
                    CommandName(tool: "file", command: at.action),
                    scope: EffectPlace.fileScope(String(at.location.dropFirst("file://".count))))
            } else {
                self.init(.httpSend, scope: EffectPlace.webScope(at.location))
            }
        } else if let endpoint = try values.decodeIfPresent(Endpoint.self, forKey: .http) {
            self.init(.httpSend, scope: EffectPlace.webScope(endpoint.endpoint))
        } else {
            self = try values.decode(Exactly.self, forKey: .exactly).action.exactly
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(command, forKey: .command)
        try values.encode(scope, forKey: .scope)
    }
}

extension Request.Asked: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, actions, by, through, named, stopped, place
        case request, others
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Kept with one thing asked for, and those asked with it, before it kept its actions.
        let actions =
            try values.decodeIfPresent([Action].self, forKey: .actions)
            ?? ([try values.decode(Action.self, forKey: .request)]
                + (try values.decodeIfPresent([Action].self, forKey: .others) ?? []))
        self.init(
            id: try values.decode(Request.ID.self, forKey: .id), actions: actions,
            by: try values.decode(Party.self, forKey: .by),
            through: try values.decodeIfPresent(Through.self, forKey: .through),
            named: try values.decodeIfPresent(String.self, forKey: .named),
            stopped: try values.decodeIfPresent(SpaceActor.self, forKey: .stopped),
            place: try values.decodeIfPresent(ConversationAddress.self, forKey: .place))
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(actions, forKey: .actions)
        try values.encode(by, forKey: .by)
        try values.encodeIfPresent(through, forKey: .through)
        try values.encodeIfPresent(named, forKey: .named)
        try values.encodeIfPresent(stopped, forKey: .stopped)
        try values.encodeIfPresent(place, forKey: .place)
    }
}
