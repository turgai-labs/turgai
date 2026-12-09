import AttributedCalls
import Distributed
import DistributedCluster
import EventSourcing
import Hail
import RunningActors
import TurgaiCalls
import TurgaiConversations
import TurgaiEssentials
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A space, as its bots know it: what each asks it and tells it as it answers. Each reaches it by
/// the reference it's started with, wherever and whenever it runs.
@Resolvable
public protocol BotSpace: DistributedActor where ActorSystem == ClusterSystem {
    /// The scope of work that starts for `person`, one of a conversation's people, as it starts.
    distributed func opening(scopeFor person: Person) async throws -> CallScope

    /// Whoever the current chain is on behalf of needing exactly `request`, which their scope didn't
    /// allow: the request it opens, when it opens one.
    distributed func needed(_ request: ExactRequest) async throws -> AccessRequest?

    /// `message`, which its bot `bot` answered with `response` in one of its conversations: read
    /// into its person's memory, by that bot's model, once they've been quiet.
    distributed func heard(_ message: InboundMessage, answered response: String, by bot: Role) async throws
}

/// One of a space's bots, in one of its conversations: a participant of its own there, as a person
/// is. It's told what's said, answers what's said to it in turns of its own, one at a time, and
/// says its replies there. Its agent, a virtual actor its space owns, runs each turn.
@EventSourced
@VirtualActor
public distributed actor ConversationBot {
    public typealias Event = BotEvent
    public typealias ActorSystem = ClusterSystem
    public typealias State = BotState
    public typealias Dependency = Config

    /// Which bot, in which conversation, and what reaches the space both are its.
    public struct Config: Codable, Sendable {
        public let spaceReference: StoredReference
        public let conversationID: ConversationID
        public let bot: Role

        public init(spaceReference: StoredReference, conversationID: ConversationID, bot: Role) {
            self.spaceReference = spaceReference
            self.conversationID = conversationID
            self.bot = bot
        }
    }

    public var state = BotState()

    public let snapshotting: Snapshotting<BotEvent, BotState> = .every(numberOfEvents: 50, retention: .keepLast(2))

    let config: Config
    /// The space it's a bot of, read from what reaches it.
    let home: SpaceAddress
    /// The turn it's answering, while one is.
    var answering: (turnID: AnswerID, task: Task<Void, Never>)?
    /// Its agent's turn each of its turns opened, until it ends: what a failure or a cancellation
    /// links to, as a reply does on its own.
    var agentTurns: [AnswerID: AgentTurnID] = [:]
    /// The turn it's answering, as what it does in it shows it.
    var followedTurn: FollowedTurn?
    /// The request naming its conversation, while one runs.
    var namingPass: Task<Void, Never>?
    /// The last thing going to its conversation, each next one told after it.
    private var telling: Task<Void, Never>?

    public init(actorSystem: ClusterSystem, dependency: Config) async throws {
        self.actorSystem = actorSystem
        self.config = dependency
        self.home = try dependency.spaceReference.space(on: actorSystem)
        try await actorSystem.journal.register(
            actor: self,
            with: "\(dependency.conversationID.address(in: home).description)/answering/\(dependency.bot.rawValue)")
    }

    /// Who it is in its conversation.
    var bot: BotID { BotID(rawValue: config.bot.rawValue) }

    /// Its id: its conversation's, then its own there.
    static func actorID(of bot: Role, in conversation: ConversationID, of space: SpaceAddress) -> VirtualActorID {
        VirtualActorID("answering", bot.rawValue, in: conversation.address(in: space).id)
    }

    /// `bot` in the conversation `conversation`, wherever and whenever it runs, as its space, which
    /// `spaceReference` reaches, has it.
    public static func of(
        _ bot: Role, in conversation: ConversationID, reachedBy spaceReference: StoredReference,
        on system: ClusterSystem
    ) async throws -> ConversationBot {
        try await system.virtualActors.getActor(
            identifiedBy: actorID(of: bot, in: conversation, of: try spaceReference.space(on: system)),
            dependency: Config(spaceReference: spaceReference, conversationID: conversation, bot: bot))
    }

    /// How a bot answering a turn is brought back as a node starts: the turn that was running goes
    /// on, and what it said that wasn't taken is said again, as its own doing.
    public static let recovery = RunningActors.Recovery.of(
        ConversationBot.self, dependency: Config.self, keptFor: Config.self
    ) { bot, config, _ in
        let space = try config.spaceReference.space(on: bot.actorSystem)
        try await Call.asWork(of: actorID(of: config.bot, in: config.conversationID, of: space)) {
            try await bot.recovered()
        }
    }

    /// Brought back after a restart: it goes on.
    public distributed func recovered() async throws {
        try await dispatch(.resume)
    }

    /// What it runs ends with it: as its node shuts down, nothing goes on answering for a bot no one
    /// holds. Its turn is kept running, so the next node it starts on goes on with it.
    deinit {
        answering?.task.cancel()
        namingPass?.cancel()
    }

    /// It sleeps while it answers nothing and has said everything.
    public func shouldDeactivate() async -> Bool {
        answering == nil && state.inbox.activeTurnID == nil && state.unsaid.isEmpty
    }

    /// Its space, through what reaches it, wherever and whenever it runs.
    private func itsSpace() throws -> some BotSpace {
        try $BotSpace.resolve(id: try config.spaceReference.id(on: actorSystem), using: actorSystem)
    }

    /// Its conversation, wherever and whenever it runs.
    func room() async throws -> Conversation {
        try await Conversation.identified(by: config.conversationID, reachedBy: config.spaceReference, on: actorSystem)
    }

    /// It, as whoever reaches it, wherever and whenever it runs: as its conversation keeps it.
    private func itself() async throws -> ConversationBot {
        try await Self.of(config.bot, in: config.conversationID, reachedBy: config.spaceReference, on: actorSystem)
    }

    /// It follows its conversation from now on, as its space brings it in.
    public distributed func join() async throws {
        try await room().receive(Following.join, from: try await itself())
    }

    /// Applies events during both live execution and journal recovery.
    public func handleEvent(_ event: BotEvent) {
        state.apply(event)
    }

    /// Which of its conversation's turns each of its agent's turns was.
    public distributed func turns() -> ConversationAgentTurns {
        ConversationAgentTurns(links: state.agentTurns)
    }

    // MARK: Told

    /// Decides `action` from its state, keeps what that decides, then does it.
    private func dispatch(_ action: BotAction) async throws {
        let decision = try await emit { state in
            let decision = BotDecision(action, for: bot, in: config.conversationID, as: state)
            return (decision.events, decision)
        }
        for effect in decision.effects {
            switch effect {
            case .runReply(let request): await startModel(for: request)
            case .tell(let message): tell(message)
            case .cancelModel: stopAnswering()
            }
        }
    }

    /// `message` told to its conversation, after what it told it before: what it says, once its
    /// conversation takes it, isn't said again.
    func tell(_ message: BotMessage) {
        let before = telling
        telling = Task {
            await before?.value
            do {
                try await room().receive(message, from: try await itself())
                if let turnID = message.turnID { try await dispatch(.said(turnID)) }
            } catch {
                // Said again when it's brought back.
                actorSystem.log.warning("Its conversation wasn't told", metadata: ["error": "\(error)"])
            }
        }
    }

    /// The turn it's answering stopped, as a reset does.
    func stopAnswering() {
        answering?.task.cancel()
        answering = nil
    }

    private func startModel(for request: ConversationTurnRequest) async {
        do {
            // The turn's scope, as its space settles it now that it starts.
            let scope = try await itsSpace().opening(scopeFor: request.message.person)
            answer(request, as: scope)
        } catch {
            actorSystem.log.error(
                "Turn not started",
                metadata: [
                    "conversationID": .string(config.conversationID.stableKey), "bot": .string(bot.rawValue),
                    "error": .string(String(describing: error)),
                ])
            await modelEvent(
                .failed(
                    turnID: request.turnID, kind: .model,
                    message: "The turn couldn't start: its space didn't say what it may do.", agentTurn: nil))
        }
    }

    /// What its model did with a turn, as the turn's run tells it.
    func modelEvent(_ event: ConversationModelEvent) async {
        let action: BotAction =
            switch event {
            case .completed(let turnID, let completion):
                .modelCompleted(turnID: turnID, completion: completion, at: Date())
            case .failed(let turnID, let kind, let message, let agentTurn):
                .modelFailed(
                    turnID: turnID, failure: ConversationFailure(kind: kind, message: message), agentTurn: agentTurn,
                    at: Date())
            }
        do {
            try await dispatch(action)
        } catch {
            actorSystem.log.error(
                "Could not keep what a turn came to", metadata: ["error": .string(String(describing: error))])
        }
    }

    /// A turn of its own needed exactly `request`, which its scope didn't allow: it asks its space,
    /// in the turn's chain, and its conversation shows what's asked.
    func needed(_ request: ExactRequest) async throws {
        guard state.inbox.activeTurnID != nil, let opened = try await itsSpace().needed(request) else { return }
        // The turn waits for the answer, which continues it.
        try await dispatch(.awaiting(opened.id))
        tell(.show(.asked(conversationID: config.conversationID, opened)))
    }

    /// `message`, which it answered with `response` in a turn of its own: its space is told, and
    /// reads it into its person's memory once they've been quiet.
    func heard(_ message: InboundMessage, answered response: String) async throws {
        try await itsSpace().heard(message, answered: response, by: config.bot)
    }

    /// What its agent knows of its conversation, shown there for `person`, who its space checked is
    /// one of its people, without opening a model turn. The snapshot is read from Hail's agent in
    /// one operation, so token usage and lifecycle data describe one coherent state.
    public distributed func showContext(for person: Person) async throws {
        let scope = try await itsSpace().opening(scopeFor: person)
        let agent = try await agent()
        let snapshot = try await CallChain.$current.withValue(
            .start(scope, in: config.conversationID.address(in: home))
        ) {
            try await agent.contextSnapshot
        }
        tell(
            .show(
                .notice(
                    conversationID: config.conversationID, turnID: nil, text: ContextPresentation.text(for: snapshot))))
    }

    /// The diagnostics task given to the agent. Deliberately generic: it
    /// names no tools, so coverage follows the live tool set instead of a
    /// hardcoded list that could drift.
    private static let diagnosticsRequest = """
        Diagnostics: call each of your tools once with harmless arguments, \
        undoing anything you create as you go. Then reply with a short \
        summary of what passed and what failed.
        """

    /// Its agent exercising its tools and reporting what passed or failed, in a turn of its own for
    /// `person`, who its space checked is one of its conversation's people. The model reads the
    /// live tool schemas and produces each call itself, and its reply is the report.
    public distributed func diagnose(for person: Person) async throws {
        tell(
            .show(
                .notice(
                    conversationID: config.conversationID, turnID: nil,
                    text: "Running tool diagnostics — the agent will exercise its tools now. This takes a few minutes."
                )))
        try await dispatch(
            .receive(
                message: InboundMessage(
                    conversationID: config.conversationID,
                    participantID: ParticipantID(channel: config.conversationID.channel, rawValue: person.id),
                    person: person, text: Self.diagnosticsRequest, receivedAt: Date()),
                turnID: AnswerID()))
    }
}

extension ConversationBot: ConversationParticipant {
    /// Who it is in its conversation.
    public distributed var participant: Participant { .bot(bot) }

    /// `event`, in its conversation, read: what's said to it, or to no one in particular, it
    /// answers; what's reset, stopped or answered for it changes what it does. It shows nothing to
    /// anyone, so nothing it reads counts as taken. Once it's no longer in its conversation, or
    /// that's deleted, it stops and no longer follows it.
    public distributed func told(_ event: OutboundEvent, in conversation: ConversationAddress) async throws -> Told {
        switch event {
        case .said(let message, let turnID?)
        where message.to.isEmpty || message.to.contains(.bot(bot)):
            try await dispatch(.receive(message: message, turnID: AnswerID(turnID)))
        case .reset:
            try await dispatch(.reset)
        case .stopped:
            try await dispatch(.stop)
        case .answered(_, let request, let answer, _, let round):
            // It goes on in the round its conversation opened for the answer.
            guard let round else { break }
            try await dispatch(.answered(request, answer, turnID: AnswerID(round), at: Date()))
        case .left(_, .bot(bot)), .deleted:
            try await dispatch(.reset)
            return .unfollowed
        case .said, .reply, .asked, .notice, .noticeWithActions, .noted, .unnoted, .left, .posted:
            break
        }
        return .read
    }
}

/// What its model did with one of a bot's turns, as the turn's run tells it.
public enum ConversationModelEvent: Codable, Sendable, Equatable {
    case completed(turnID: AnswerID, completion: ConversationCompletion)
    case failed(
        turnID: AnswerID,
        kind: ConversationFailureKind,
        message: String,
        /// The agent's turn it failed in, when the agent had opened one.
        agentTurn: AgentTurnID?
    )
}
