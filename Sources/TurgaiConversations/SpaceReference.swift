public import Distributed
public import DistributedCluster
public import TurgaiCalls

/// A space, as its conversations know it, the rooms: what each asks it and tells it. Each reaches it by the
/// reference it's started with, wherever and whenever it runs.
@Resolvable
public protocol SpaceReference: DistributedActor where ActorSystem == ClusterSystem {
    /// `person` saying something to `named` in its conversation `conversation`, whose bots are
    /// `bots`: refused when it isn't in use, or they're not in it. Said to no one in particular, its
    /// main bot, who answers that, is brought into it first when it isn't in it. Which of `bots` it
    /// no longer has.
    distributed func saying(
        to named: Set<Participant>, by person: Person, in conversation: ConversationID, among bots: Set<BotID>
    ) async throws -> Set<BotID>

    /// `change`, of its conversation `conversation`, for `people`, its people it changes for: what
    /// each of them is told of their conversations.
    distributed func changed(_ change: ConversationChange, for people: [Person], in conversation: ConversationID)
        async throws
}
