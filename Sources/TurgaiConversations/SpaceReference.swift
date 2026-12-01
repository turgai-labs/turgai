public import Distributed
public import DistributedCluster
public import TurgaiCalls

/// A space, as its conversations know it, the rooms: what each asks it and tells it. Each reaches it by the
/// reference it's started with, wherever and whenever it runs.
@Resolvable
public protocol SpaceReference: DistributedActor where ActorSystem == ClusterSystem {
    /// What it still asks, waiting for an answer: what its conversations' links show.
    distributed func waiting() async throws -> [AccessRequest]

    /// Whether its bot `bot`, answering in one of its conversations, is still its own, as
    /// `person` says something there: refused when it isn't in use, or they're not in it.
    distributed func saying(by person: Person, answeredBy bot: BotID?) async throws -> Bool

    /// `change`, of its conversation `conversation`, for `people`, its people it changes for: what
    /// each of them is told of their conversations.
    distributed func changed(_ change: ConversationChange, for people: [Person], in conversation: ConversationID)
        async throws
}
