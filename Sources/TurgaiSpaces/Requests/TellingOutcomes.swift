import AttributedCalls
import DistributedCluster
import DurableWorkflows
import TurgaiBots
import TurgaiCalls
import TurgaiObjects
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension Request {
    /// A request that ended: what was asked, how it ended, and the space it's of. What's told of
    /// it, and to whom.
    public struct Ended: Hashable, Codable, Sendable {
        public let asked: Asked
        public let ending: Ending
        public let space: SpaceID

        public init(_ asked: Asked, _ ending: Ending, in space: SpaceID) {
            self.asked = asked
            self.ending = ending
            self.space = space
        }

        /// One telling for each request: started again, it's the same one.
        static func telling(_ id: Request.ID) -> WorkflowID {
            WorkflowID(rawValue: "turgai-request-ended-\(id.rawValue.uuidString)")
        }

        /// Whoever can't be reached is tried again, a while longer each time.
        static let retryPolicy = RetryPolicy(
            initialInterval: .seconds(1), backoffCoefficient: 2, maximumInterval: .seconds(60), maximumAttempts: 8)
    }
}

/// Tells how a request ended, until it's told: across a restart, and again when someone couldn't
/// be reached.
@Workflow
public struct TellOutcomeWorkflow {
    public typealias Activities = TellOutcomeActivities
    public typealias Input = Request.Ended
    public typealias Output = DurableVoid

    public init() {}

    public func run(input: Input, context: WorkflowContext) async throws -> Output {
        try await context.executeActivity(TellOutcomeActivities.Activities.Tell.self, input: input)
    }
}

@ActivityContainer
public struct TellOutcomeActivities {
    public init() {}

    /// Tells whoever's work stopped for the request `input` says ended, as their own work, as
    /// anything that comes back to them is: an object of the space, whose own calls wait on it, or
    /// a bot answering in a conversation, which goes on in a round the answer opens. Then its
    /// space's requests keep that they were told.
    @Activity
    public func tell(input: Request.Ended, context: ActivityContext) async throws -> DurableVoid {
        try await Self.tell(input, on: context.system)
        return DurableVoid()
    }

    static func tell(_ ended: Request.Ended, on system: ClusterSystem) async throws {
        let (asked, space) = (ended.asked, ended.space)
        if let stopped = asked.stopped {
            let id = VirtualActorID(stopped)
            if DynamicObject.identity(of: id) != nil {
                try await DynamicObject.ended(
                    asked.id, asksAgain: ended.ending.asksAgain, for: id,
                    reachedBy: try await space.reference(on: system), on: system)
            } else if ConversationBot.role(ofBot: id) != nil {
                let bot: ConversationBot = try await system.virtualActors.getActor(identifiedBy: id)
                try await CallChain.asWork(of: id) { try await bot.ended(asked, ended.ending) }
            }
        }
        try await CallChain.asWork(of: SpaceRequests.actorID(for: space)) {
            try await SpaceRequests.of(space, on: system).told(asked.id)
        }
    }
}
