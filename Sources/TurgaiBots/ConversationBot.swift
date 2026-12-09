import AttributedCalls
import Distributed
import DistributedCluster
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

    /// The scope of work that starts for `asker`, who asked for what an admin has answered.
    distributed func opening(scopeOf asker: Party) async throws -> CallScope

    /// Whoever the current chain is on behalf of needing exactly `request`, which their scope didn't
    /// allow: the request it opens, when it opens one.
    distributed func needed(_ request: ExactRequest) async throws -> AccessRequest?

    /// `message`, which its bot `bot` answered with `response` in one of its conversations: read
    /// into its person's memory, by that bot's model, once they've been quiet.
    distributed func heard(_ message: InboundMessage, answered response: String, by bot: Role) async throws
}

/// One of a space's bots, in one of its conversations: a participant of its own there, as a person
/// is. It keeps nothing. Each round its conversation tells it goes straight to its agent, a virtual
/// actor its space owns, and what the agent does comes straight back: what's said while the agent
/// answers joins its answer, and one reply then answers all of it.
///
/// What lasts is at its two ends. Its conversation keeps the rounds that have no answer, and tells
/// them again to a bot that joins; its agent keeps what it was given, under the round's id, and
/// doesn't answer the same round twice.
@VirtualActor
public distributed actor ConversationBot {
    public typealias ActorSystem = ClusterSystem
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

    /// What it's answering, as it runs: the stream its rounds go into, and what it decides from.
    struct Running {
        /// Which answering this is: what a stream that's over says of itself doesn't touch the next.
        let token: UUID
        /// Where the rounds it's given go: its agent reads them from here, one after another.
        let rounds: AsyncStream<RoundInput>.Continuation
        let task: Task<Void, Never>
        var answering: Answering
    }

    let config: Config
    /// The space it's a bot of, read from what reaches it.
    let home: SpaceAddress
    var running: Running?
    /// Rounds for someone other than whom it's answering now: answered once that's over, each on
    /// behalf of whoever it's for.
    var waiting: [Round] = []
    /// The request naming its conversation, while one runs.
    var namingPass: Task<Void, Never>?

    public init(actorSystem: ClusterSystem, dependency: Config) async throws {
        self.actorSystem = actorSystem
        self.config = dependency
        self.home = try dependency.spaceReference.space(on: actorSystem)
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

    /// How a bot that was answering is brought back as a node starts: it joins its conversation
    /// again, which tells it what has no answer yet.
    public static let recovery = RunningActors.Recovery.of(
        ConversationBot.self, dependency: Config.self, keptFor: Config.self
    ) { bot, config, _ in
        let space = try config.spaceReference.space(on: bot.actorSystem)
        try await Call.asWork(of: actorID(of: config.bot, in: config.conversationID, of: space)) {
            try await bot.join()
        }
    }

    /// What it runs ends with it: as its node shuts down, nothing goes on answering for a bot no one
    /// holds.
    deinit {
        running?.task.cancel()
        namingPass?.cancel()
    }

    /// It sleeps while it answers nothing.
    public func shouldDeactivate() async -> Bool {
        running == nil && waiting.isEmpty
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

    /// It follows its conversation from now on, as the bot it is there: its conversation tells it
    /// what was said to it and has no answer yet.
    public distributed func join() async throws {
        try await room().receive(ConversationMessage.join, from: try await itself())
    }

    /// `message` told to its conversation.
    func tell(_ message: BotMessage) async throws {
        try await room().receive(message, from: try await itself())
    }

    // MARK: Rounds

    /// `round`, which its conversation told it: given to its agent with what it's answering, when
    /// that's for the same person, and answered after it otherwise. One it has already changes
    /// nothing.
    private func take(_ round: Round) async throws {
        switch Answering.place(round, in: running?.answering, waiting: waiting) {
        case .known: return
        case .waits: waiting.append(round)
        case .joins:
            running?.answering.join(round)
            running?.rounds.yield(round.input)
        case .starts: try await answer(round)
        }
    }

    /// Starts answering, with `round`: its agent reads the rounds it's given, on behalf of whoever
    /// `round` is for, and what the agent does comes back here until all of them have ended.
    private func answer(_ round: Round) async throws {
        let (rounds, giving) = AsyncStream.makeStream(of: RoundInput.self)
        let (behalf, config) = (round.behalf, self.config)
        let place = config.conversationID.address(in: home)
        // Known before the task that carries it starts.
        let token = UUID()
        // Kept running: a restart brings the bot back, and it joins its conversation again.
        let task = actorSystem.runningActors.keep(
            ConversationBot.self, id: Self.actorID(of: config.bot, in: config.conversationID, of: home),
            dependency: config, for: config
        ) { [weak self] in
            let scope = AnsweringScope(
                read: { [weak self] in
                    // Its scope, as its space settles it now that the work starts, and its agent.
                    guard let scope = try await self?.whenLocal({ try await $0.opening(scopeFor: behalf) }),
                        let agent = try await self?.whenLocal({ try await $0.agent() })
                    else { throw CancellationError() }
                    // The agent's turns start a chain of their own, on behalf of whoever they
                    // answer, in the conversation they answer in: what they call comes from it.
                    try await CallChain.$current.withValue(.start(scope, in: place)) {
                        for try await update in agent.streamResponse(to: rounds, generating: AgentReply.self) {
                            _ = try await self?.whenLocal { try await $0.saw(update, in: token) }
                        }
                    }
                    // A stream that was stopped ends as one that's over does.
                    try Task.checkCancellation()
                },
                beat: { [weak self] in _ = try await self?.whenLocal { try await $0.beat(in: token) } },
                ended: { [weak self] failure in await self?.whenLocal { await $0.ended(token, with: failure) } })
            do {
                try await withScope(scope) { Self.modelFailure(for: $0) }
            } catch is CancellationError {
                // Stopped: the scope said so as it finished.
            } catch {
                self?.actorSystem.log.error(
                    "Answering failed",
                    metadata: ["conversation": "\(config.conversationID.stableKey)", "error": "\(error)"])
            }
        }
        running = Running(
            token: token, rounds: giving, task: task,
            answering: Answering(round, by: bot, in: config.conversationID))
        giving.yield(round.input)
        try await tell(.show(.reply(.started(conversationID: config.conversationID, turnID: round.id))))
    }

    /// The scope of work that starts for whoever a round is answered for, as its space settles it.
    private func opening(scopeFor behalf: Round.Behalf) async throws -> CallScope {
        switch behalf {
        case .person(let person): try await itsSpace().opening(scopeFor: person)
        case .asker(let asker): try await itsSpace().opening(scopeOf: asker)
        }
    }

    /// One thing its agent did, in the answering `token`: it does what answering decides of it.
    private func saw(_ update: AgentRunUpdate<AgentReply>, in token: UUID) async throws {
        guard running?.token == token, let effects = try running?.answering.saw(update) else { return }
        for effect in effects {
            switch effect {
            case .tell(let message): try await tell(message)
            case .remember(let message, let response):
                try await itsSpace().heard(message, answered: response, by: config.bot)
            case .name(let message, let response): nameIfUntitled(after: message, answered: response)
            case .ask(let request):
                // The turn's scope didn't allow it: it asks its space, in the turn's own chain, and
                // its conversation shows what's asked. The answer opens a round, which it goes on in.
                guard let opened = try await itsSpace().needed(request) else { continue }
                try await tell(.show(.asked(conversationID: config.conversationID, opened)))
            case .finish:
                if running?.token == token { running?.rounds.finish() }
            }
        }
    }

    /// Shows it's still answering, in the answering `token`.
    private func beat(in token: UUID) async throws {
        guard let current = running, current.token == token, let beat = current.answering.beat else { return }
        try await tell(.show(.reply(beat)))
    }

    /// The answering `token` is over. Rounds it left open ended with `failure`, and its conversation
    /// is told; then what waited is answered.
    private func ended(_ token: UUID, with failure: ConversationFailure?) async {
        guard let over = running, over.token == token else { return }
        running = nil
        do {
            if let ending = over.answering.ending(with: failure, at: Date()) { try await tell(ending) }
            try await answerWaiting()
        } catch {
            actorSystem.log.error(
                "Its conversation wasn't told how answering ended",
                metadata: ["conversation": "\(config.conversationID.stableKey)", "error": "\(error)"])
        }
    }

    /// What waited while it answered someone else, answered now.
    private func answerWaiting() async throws {
        let rounds = waiting
        waiting = []
        for round in rounds { try await take(round) }
    }

    /// What it's answering stopped. `told`, its conversation hears the rounds ended with no reply,
    /// as when one of its people stops it, and what waited is answered; otherwise nothing is said
    /// and nothing waits, as when the conversation was emptied or the bot is out of it.
    private func stop(told: Bool) async throws {
        let stopped = running
        running = nil
        stopped?.task.cancel()
        stopped?.rounds.finish()
        guard told else {
            waiting = []
            return
        }
        if let ending = stopped?.answering.ending(with: Answering.stopped, at: Date()) { try await tell(ending) }
        try await answerWaiting()
    }

    // MARK: After a reply

    /// Names its conversation from `message` and its answer, when it has no title yet: one request
    /// to its model, as its node's agent runtime gives it, while it goes on. One that fails leaves
    /// it for the next reply.
    private func nameIfUntitled(after message: InboundMessage, answered response: String) {
        guard namingPass == nil else { return }
        let actorSystem = self.actorSystem
        let agentID = Self.agentID(of: config.bot, in: config.conversationID, of: home)
        namingPass = Task { [weak self] in
            do {
                guard let room = try await self?.whenLocal({ try await $0.room() }), try await room.untitled() else {
                    await self?.whenLocal { $0.namingPass = nil }
                    return
                }
                let runtime = actorSystem.agentRuntime
                let model = try await runtime.modelConfiguration(for: agentID, on: actorSystem).model
                let endpoint = try await runtime.endpoint(for: model.identifier, agentID: agentID)
                let name = try await ConversationNamingService.name(
                    endpoint: endpoint, said: message.text, answered: response)
                if let title = ConversationTitle(name.title) { try await room.name(title) }
            } catch {
                actorSystem.log.warning(
                    "Could not name the conversation", metadata: ["error": .string(String(describing: error))])
            }
            await self?.whenLocal { $0.namingPass = nil }
        }
    }

    // MARK: Asked by its space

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
        try await tell(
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

    /// Its agent exercising its tools and reporting what passed or failed, in a round of its own for
    /// `person`, who its space checked is one of its conversation's people. The model reads the
    /// live tool schemas and produces each call itself, and its reply is the report.
    public distributed func diagnose(for person: Person) async throws {
        try await tell(
            .show(
                .notice(
                    conversationID: config.conversationID, turnID: nil,
                    text: "Running tool diagnostics — the agent will exercise its tools now. This takes a few minutes."
                )))
        try await take(
            Round(
                id: RoundID(),
                opening: .said(
                    InboundMessage(
                        conversationID: config.conversationID,
                        participantID: ParticipantID(channel: config.conversationID.channel, rawValue: person.id),
                        person: person, text: Self.diagnosticsRequest, receivedAt: Date()))))
    }
}

extension ConversationBot: ConversationParticipant {
    /// Who it is in its conversation.
    public distributed var participant: Participant { .bot(bot) }

    /// `event`, in its conversation, read: a round opened for it, by what's said to it or to no one
    /// in particular, or by an admin's answer to what it asked, goes to its agent; what's reset or
    /// stopped stops what it's answering. It shows nothing to anyone, so nothing it reads counts as
    /// taken. Once it's no longer in its conversation, or that's deleted, it stops and no longer
    /// follows it.
    public distributed func told(_ event: OutboundEvent, in conversation: ConversationAddress) async throws -> Told {
        switch event {
        case .said(let message, let round?)
        where message.to.isEmpty || message.to.contains(.bot(bot)):
            try await take(Round(id: round, opening: .said(message)))
        case .answered(_, let request, let answer, let admin, let round?):
            try await take(Round(id: round, opening: .answered(request, answer, by: admin)))
        case .reset:
            try await stop(told: false)
        case .stopped:
            try await stop(told: true)
        case .left(_, .bot(bot)), .deleted:
            try await stop(told: false)
            return .unfollowed
        case .said, .answered, .reply, .asked, .notice, .noticeWithActions, .noted, .unnoted, .left, .posted:
            break
        }
        return .read
    }
}

// MARK: Its agent

extension ConversationBot {
    /// What Hail calls `bot`'s agent in the conversation `conversation` of `space`: the bot's role,
    /// with the conversation as its context.
    public static func agentID(of bot: Role, in conversation: ConversationID, of space: SpaceAddress) -> AgentID {
        AgentID(role: bot, contextID: AgentContextID(conversation.address(in: space).description))
    }

    /// The conversation `agentID` answers in, and its space: none for an agent that's no
    /// conversation's bot.
    public static func place(ofAgent agentID: AgentID) -> (space: SpaceAddress, conversation: ConversationID)? {
        let context = agentID.contextID.rawValue
        guard let slash = context.firstIndex(of: "/"), slash != context.startIndex,
            let conversation = ConversationID(stableKey: String(context[context.index(after: slash)...]))
        else { return nil }
        return (SpaceAddress(String(context[..<slash])), conversation)
    }

    /// Its agent: one of its space's own, `/space/S/conversation/C/bot/B`, with its conversation's
    /// history.
    func agent() async throws -> Agent {
        try await Self.agent(of: config.bot, in: config.conversationID, of: home, on: actorSystem)
    }

    /// `bot`'s agent in the conversation `conversation` of `space`, wherever and whenever it runs.
    public static func agent(
        of bot: Role, in conversation: ConversationID, of space: SpaceAddress, on system: ClusterSystem
    ) async throws -> Agent {
        try await system.virtualActors.getActor(
            identifiedBy: VirtualActorID("bot", bot.rawValue, in: conversation.address(in: space).id),
            dependency: agentID(of: bot, in: conversation, of: space))
    }

    static func modelFailure(for error: any Error) -> ConversationFailure {
        ConversationFailure(kind: .model, message: failureWords(for: error))
    }

    /// Why a round has no answer, in words for whoever it was answering.
    static func failureWords(for error: any Error) -> String {
        if case let runtimeError as AgentRuntimeError = error {
            switch runtimeError {
            case .modelUnavailable:
                return "I’m having trouble reaching my main systems right now. Please try again in a moment."
            case .modelThoughtPastAnswer:
                return
                    "The model thought for the whole length of an answer without answering, so there's no reply. Ask again, perhaps in a smaller step."
            case .modelMisbehavior(let reason):
                return "The model's answer couldn't be used: \(HailErrorFormatter.sanitizedModelOutput(reason))"
            default:
                break
            }
        }

        if let adapterError = error as? HailAdapterError {
            switch adapterError {
            case .emptyResponse:
                return "I couldn’t produce a reply to that message. Please try again."
            }
        }
        return HailErrorFormatter.userFacingMessage(error)
    }
}

/// The lifecycle of answering a stream of rounds, as the scope runs it: reading what the agent does
/// until every round has ended, a heartbeat meanwhile, and how it ended told once.
private struct AnsweringScope: ScopeLifecycle {
    typealias Result = Void
    typealias Update = Never

    let read: @Sendable () async throws -> Void
    let beat: @Sendable () async throws -> Void
    /// How it ended: with nothing left open, or why what's open has no reply.
    let ended: @Sendable (ConversationFailure?) async -> Void

    func start() async {}

    func perform(using _: PartialSink<Never>) async throws {
        try await read()
    }

    func update(_ update: Never) async {}

    func heartbeat() async throws {
        try await beat()
    }

    func finish(_ outcome: ScopeOutcome<Void>) async {
        switch outcome {
        case .completed: await ended(nil)
        case .failed(let failure): await ended(failure)
        case .cancelled: await ended(ConversationFailure(kind: .cancelled, message: "Stopped."))
        }
    }
}
