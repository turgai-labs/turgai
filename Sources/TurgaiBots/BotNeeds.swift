public import Distributed
public import DistributedCluster
public import Hail
public import TurgaiCalls

// What a bot needs of what's around it, each named for the need and not for who meets it.

/// The room a bot answers in: it follows it, and tells it what it does.
@Resolvable
public protocol BotRoom: DistributedActor, Codable where ActorSystem == ClusterSystem {
    /// `bot` follows it from now on: it's given the rounds opened for it.
    distributed func join(_ bot: ConversationBot) async throws
    /// What `bot` says or shows in it.
    distributed func hear(_ event: BotEvent, from bot: ConversationBot) async throws
    /// Whether it has no title yet.
    distributed func needsTitle() async throws -> Bool
    /// A title for it, from what was said and answered in it.
    distributed func suggest(title: String) async throws
}

/// Who decides what a bot's work may do.
@Resolvable
public protocol BotAccess: DistributedActor where ActorSystem == ClusterSystem {
    /// The scope of work that starts for `asker`, as it starts.
    distributed func opening(scopeOf asker: Party) async throws -> CallScope
    /// Whoever the current chain is on behalf of needing exactly `request`, which their scope didn't
    /// allow: the request it opens, when it opens one.
    distributed func needed(_ request: ExactRequest) async throws -> AccessRequest?
    /// Whether `bot` is its main bot, who answers what's said to no one in particular.
    distributed func isMain(_ bot: Role) async throws -> Bool
}

/// Who keeps what a bot heard, for whoever said it to remember.
@Resolvable
public protocol BotMemory: DistributedActor where ActorSystem == ClusterSystem {
    /// `message`, said by `party` at `place`, which `bot` answered with `response`.
    distributed func heard(
        _ message: Round.Message, by party: Party, at place: ConversationAddress, answered response: String, from bot: Role
    ) async throws
}
