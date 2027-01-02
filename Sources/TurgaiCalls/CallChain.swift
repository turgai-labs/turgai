import AttributedCalls
import DistributedCluster
import VirtualActors

/// An actor a call reaches: a virtual one, by its id, the same wherever and whenever it runs; or
/// any other, by its id, which it is while it lives.
public enum CallActor: Hashable, Codable, Sendable, CustomStringConvertible {
    case virtual(VirtualActorID)
    case actor(ClusterSystem.ActorID)

    /// How it's written in what a chain says: the last part of a virtual actor's id, or where any
    /// other one is.
    public var description: String {
        switch self {
        case .virtual(let id): id.rawValue.split(separator: "/").last.map(String.init) ?? id.rawValue
        case .actor(let id): "\(id.node)\(id.path)"
        }
    }
}

/// What a piece of work may do, and where it happens: what its space said whoever asked may do
/// when the work started, and the conversation it's in, when it's in one. Everything the work calls
/// has it, and nothing keeps it after. Who made each call, who asked, and how far the calls went,
/// the actor system says itself.
public struct CallChain: Codable, Sendable, Equatable {
    /// Whoever asked, and what they may do, as their space said when the work started.
    public let scope: CallScope
    /// The conversation it happens in, when it happens in one: a turn's, or, for what an actor
    /// does itself, the one it was made in.
    public let place: ConversationAddress?

    /// The start of a piece of work for `scope`, in `place`.
    public static func start(_ scope: CallScope, in place: ConversationAddress?) -> CallChain {
        CallChain(scope: scope, place: place)
    }

    /// The same work with `scope`, as whoever decides for whoever asked has it now: in the same
    /// place.
    public func settled(as scope: CallScope) -> CallChain {
        CallChain(scope: scope, place: place)
    }

    /// Runs `work` as work for whoever `scope` is of, in `place`: from here on the actor system has
    /// it asked by them, and what it calls carries what they may do. How work starts for someone a
    /// node knows: a person it let in, or whoever an actor kept work for.
    public static func asking<Result>(
        _ scope: CallScope, in place: ConversationAddress?, _ work: () async throws -> Result
    ) async rethrows -> Result {
        try await start(scope, in: place).asking(work)
    }

    /// Runs `work` as the own work of the actor `actor`, brought back to it by its node, as a timer
    /// that's due or work kept across a restart is: asked by it, with nothing said of what anyone
    /// may do, so its space says what it may, as it is then. Nothing of whoever set it is kept.
    public static func asWork<Result>(
        of actor: VirtualActorID, _ work: () async throws -> Result
    ) async rethrows -> Result {
        try await $current.withValue(nil) { try await Call.asWork(of: actor, work) }
    }

    /// Runs `work` as this work, for whoever its scope is of: from here on the actor system has it
    /// asked by them.
    public func asking<Result>(_ work: () async throws -> Result) async rethrows -> Result {
        try await Call.onBehalf(of: scope.asker.actorID) {
            try await Self.$current.withValue(self, operation: work)
        }
    }

    /// What the work the current task is in may do, carried with its calls to other nodes.
    @TaskLocal public static var current: CallChain?
}

extension Party {
    /// Whoever the running work is for, as the actor system says it: one of a space's people, or
    /// one of its own actors working by itself. None when no one is known, or it's neither.
    public static var asking: Party? {
        Call.askedBy.flatMap { try? Party($0) }
    }

    /// Whoever the running work is for: refused when the actor system knows no one.
    public static func asking(at actor: CallActor) throws -> Party {
        guard let asking else { throw CallOnBehalfOfNoOne(actor: actor) }
        return asking
    }
}

/// A call that carried nothing about whom it's for, so on behalf of no one: every call starts with
/// someone.
public struct CallOnBehalfOfNoOne: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    public let actor: CallActor

    public init(actor: CallActor) {
        self.actor = actor
    }

    public var description: String { "a call to \(actor) is on behalf of no one" }
}

/// A call whose work carries what someone may do, while the actor system says it's for someone
/// else: what it carries counts for nothing.
public struct CallForSomeoneElse: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    public let actor: CallActor
    /// Whom the actor system says it's for.
    public let asker: Party

    public init(actor: CallActor, asker: Party) {
        self.actor = actor
        self.asker = asker
    }

    public var description: String { "a call to \(actor) carries what someone else may do" }
}

extension ClusterSystemSettings {
    /// Carries what a piece of work may do with its calls to other nodes. Every node that runs
    /// Turgai's agents or objects declares it.
    public mutating func propagateCallChain() {
        propagateTaskLocal(CallChain.$current, as: "turgai.call-chain")
    }
}
