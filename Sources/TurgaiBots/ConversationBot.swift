import AttributedCalls
public import Distributed
public import DistributedCluster
public import EventSourcing
public import Hail
public import RunningActors
public import TurgaiCalls
import TurgaiEssentials
public import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A bot, in a room: it's given rounds to answer there, and says its replies there. Each round goes
/// straight to its agent, under the round's id, and what the agent does comes straight back: what's
/// said while the agent answers joins its answer, and one reply then answers all of it.
///
/// It keeps where it is, and what it was given and hasn't answered. Brought back, it goes on with
/// what it owes: its agent doesn't answer the same round twice, and gives the reply it has.
///
/// It knows nothing of what's around it but what it needs: its room, who decides what its work may
/// do, and who keeps what it heard. Whoever starts it says which those are.
@EventSourced
@VirtualActor
public distributed actor ConversationBot {
    public typealias Event = BotFact
    public typealias ActorSystem = ClusterSystem
    public typealias State = BotState

    /// What it's answering, as it runs: the stream its rounds go into, and what it decides from.
    struct Running {
        /// Which answering this is: what a stream that's over says of itself doesn't touch the next.
        let token: UUID
        /// Where what it's given goes: its agent reads it from here, each as an input.
        let rounds: AsyncStream<Hail.Input>.Continuation
        /// What whoever it answers is saying, as it comes: where the chunks of each part of each
        /// message go.
        var saying: [Saying: AsyncStream<Data>.Continuation] = [:]
        let task: Task<Void, Never>
        var answering: Answering
    }

    /// A part of a message someone is making.
    struct Saying: Hashable {
        let message: UUID
        let part: Int
    }

    /// How what it's answering is stopped.
    public enum Stopping: Codable, Sendable {
        /// Someone stopped it: the rounds end with no reply, and its room hears so.
        case stopped
        /// Its room was emptied: it owes nothing, and says nothing.
        case emptied
        /// It's out of its room.
        case left
    }

    public var state = BotState()

    public let snapshotting: Snapshotting<BotFact, BotState> = .every(numberOfEvents: 50, retention: .keepLast(2))

    /// Who it is, as its id says: its own id, its name, and its agent, which is its name with its
    /// conversation; and what reaches its space, which decides what its work may do and keeps what
    /// it heard.
    public struct Config: Sendable {
        /// Its own id, wherever and whenever it runs: what it keeps is kept under it.
        public let id: VirtualActorID
        public let name: Role
        /// Its agent: what Hail calls it, which is where it runs too.
        public let agent: AgentID
        /// Who decides what its work may do.
        public let access: StoredReference
        /// Who keeps what it heard.
        public let memory: StoredReference
    }

    public let config: Config
    var running: Running?
    /// Rounds for someone other than whom it's answering now: answered once that's over, each on
    /// behalf of whoever it's for.
    var waiting: [Round] = []
    /// The request naming its room, while one runs.
    var namingPass: Task<Void, Never>?

    /// The bot `id` is: which bot, in which conversation of which space, its id says,
    /// `/space/S/conversation/C/answering/B`. Its space it asks its node's `spaces` for.
    public init(actorSystem: ClusterSystem, id: VirtualActorID, spaces: Spaces) async throws {
        guard let steps = id.steps, steps.count == 3, steps[2].kind == "answering",
            let conversation = ConversationAddress(VirtualActorID(Array(steps[..<2])))
        else { throw BotRefusal.notABot(id) }
        let name = Role(steps[2].name)
        let space = try await spaces.space(of: conversation, on: actorSystem)
        self.actorSystem = actorSystem
        self.config = Config(
            id: id, name: name, agent: AgentID(role: name, contextID: AgentContextID(conversation.description)),
            access: space, memory: space)
        try await actorSystem.journal.register(actor: self, with: "\(id.rawValue)/answering")
    }

    /// How a bot that was answering is brought back as a node starts: it goes on with what it owes.
    public static let recovery = RunningActors.Recovery.of(
        ConversationBot.self, keptFor: VirtualActorID.self
    ) { bot, id in
        try await CallChain.asWork(of: id) { try await bot.recovered() }
    }

    /// Brought back after a restart: it goes on.
    public distributed func recovered() async throws {
        try await answerOwed()
    }

    /// What it runs ends with it: as its node shuts down, nothing goes on answering for a bot no one
    /// holds. What it owes is kept, so the next node it starts on goes on with it.
    deinit {
        running?.task.cancel()
        namingPass?.cancel()
    }

    /// It sleeps while it answers nothing.
    public func shouldDeactivate() async -> Bool {
        running == nil && waiting.isEmpty
    }

    public func handleEvent(_ event: BotFact) {
        state.apply(event)
    }

    // MARK: What it needs

    /// The room it's in: refused when it's in none.
    private func room() throws -> (some BotRoom, ConversationAddress) {
        guard let room = state.room else { throw BotRefusal.inNoRoom }
        return (try $BotRoom.resolve(id: try room.reference.id(on: actorSystem), using: actorSystem), room.place)
    }

    /// Whether it's its space's main bot, who answers what's said to no one in particular: its
    /// space says, as it is now.
    public func isMain() async throws -> Bool {
        try await access().isMain(config.name)
    }

    private func access() throws -> some BotAccess {
        try $BotAccess.resolve(id: try config.access.id(on: actorSystem), using: actorSystem)
    }

    private func memory() throws -> some BotMemory {
        try $BotMemory.resolve(id: try config.memory.id(on: actorSystem), using: actorSystem)
    }

    /// Its agent, with its room's history.
    func agent() async throws -> Agent {
        try await actorSystem.agent(config.agent)
    }

    /// It, as whoever reaches it, wherever and whenever it runs: as its room keeps it.
    private func itself() async throws -> ConversationBot {
        try await actorSystem.virtualActors.getActor(identifiedBy: config.id)
    }

    /// It read the message `message`, as its room is told.
    public func read(_ message: UUID) async throws {
        try await tell(.read(message))
    }

    /// `event` told to its room.
    func tell(_ event: BotEvent) async throws {
        try await room().0.hear(event, from: try await itself())
    }

    // MARK: Told by whoever brings it in

    /// It's in `room`, at `place`, from now on: it follows it, and is given the rounds opened for it
    /// there.
    public distributed func join(_ room: some BotRoom, at place: ConversationAddress) async throws {
        let joined = Room(reference: try StoredReference(room.id, on: actorSystem), place: place)
        try await emit { state in (state.joining(joined), ()) }
        try await room.join(try await itself())
    }

    /// What its answering asked whoever decides for its space, `request`, for which its turn said
    /// it waits, ended, as `ending` says: answered, it goes on in a round the answer opens, for
    /// whoever asked; allowed some other way, it goes on as if allowed from now on; no longer
    /// needed, there's nothing to go on with.
    public distributed func ended(_ request: Request.Asked, _ ending: Request.Ending) async throws {
        let answer: Request.Answer
        switch ending {
        case .answered(let given): answer = given
        case .closed(.satisfied): answer = .always
        case .closed(.withdrawn): return
        }
        try await take(
            Round(id: Round.ID(rawValue: request.id.rawValue), opening: .answered(request, answer), behalf: request.by))
    }

    /// The role of the bot the actor `id` is, answering in a conversation: none for any other actor.
    public static func role(ofBot id: VirtualActorID) -> Role? {
        guard let steps = id.steps, steps.count == 3, steps[1].kind == "conversation", steps[2].kind == "answering"
        else { return nil }
        return Role(steps[2].name)
    }

    /// `round`, opened for it in its room: kept as owed, then answered.
    public distributed func take(_ round: Round) async throws {
        _ = try room()
        try await emit { state in (state.given(round), ()) }
        try await answerOwed()
    }

    /// `frame` of the part `part` of the message `message` that `behalf` is making in its room, as
    /// they make it: given to its agent with what it's answering for them, or it starts answering
    /// with it. As it starts, its agent is given an input that says who's saying it, called `from`,
    /// how it's made, as `kind` says, and what it is, whose chunks follow; ended, they've said all
    /// they will for now. A chunk or an end of something it wasn't given the start of is nothing
    /// it takes.
    public distributed func take(
        _ frame: Round.Frame, of message: UUID, part: Int, by behalf: Party, made kind: Round.Kind = .spoken,
        from: String? = nil
    ) async throws {
        _ = try room()
        let saying = Saying(message: message, part: part)
        switch frame {
        case .start(let mediaType):
            if running == nil {
                try await answer(Answering(hearing: behalf, kind: kind))
            } else {
                guard running?.answering.behalf == behalf else { return }
                running?.answering.hears()
            }
            let (chunks, giving) = AsyncStream.makeStream(of: Data.self)
            running?.saying[saying] = giving
            running?.rounds.yield(
                Hail.Input(about: About(from: from, kind: kind), .bytes(of: MediaType(rawValue: mediaType)), chunks))
        case .chunk(let data):
            guard running?.answering.behalf == behalf else { return }
            running?.saying[saying]?.yield(data)
        case .end:
            guard running?.answering.behalf == behalf, let giving = running?.saying.removeValue(forKey: saying)
            else { return }
            giving.finish()
            // Nothing else of theirs still coming, they've said all they will for now.
            if running?.saying.isEmpty == true { try await heardAll(by: behalf) }
        }
    }

    /// `behalf` has said all they will, for now.
    public distributed func heardAll(by behalf: Party) async throws {
        guard let token = running?.token, running?.answering.behalf == behalf,
            let effects = running?.answering.heardAll()
        else { return }
        for case .finish in effects where running?.token == token { running?.rounds.finish() }
    }

    /// What it's answering stopped, as `how` says.
    public distributed func stop(_ how: Stopping) async throws {
        let stopped = running
        running = nil
        stopped?.task.cancel()
        stopped?.rounds.finish()
        switch how {
        case .stopped:
            if let ended = stopped?.answering.ending(with: .stopped, at: Date()) {
                try await tell(.failed(ended))
                try await emit { state in (state.answering(ended.rounds), ()) }
            }
            try await answerOwed()
        case .emptied:
            waiting = []
            try await emit { _ in ([.emptied], ()) }
        case .left:
            waiting = []
            try await emit { _ in ([.left], ()) }
        }
    }

    // MARK: Rounds

    /// Every round it owes goes where it belongs: to its agent with what it's answering, when
    /// that's for the same party; after it otherwise. One that's there already stays.
    private func answerOwed() async throws {
        for round in state.owed {
            switch Answering.place(round, in: running?.answering, waiting: waiting) {
            case .known: continue
            case .waits: waiting.append(round)
            case .joins:
                running?.answering.join(round)
                running?.rounds.yield(try round.input)
            case .starts:
                try await answer(Answering(round))
                running?.rounds.yield(try round.input)
                try await tell(.started(round.id))
            }
        }
    }

    /// Starts answering, as `answering` starts: its agent reads what it's given, on behalf of
    /// whoever that's for, and what the agent does comes back here until all of it has ended.
    private func answer(_ answering: Answering) async throws {
        let (rounds, giving) = AsyncStream.makeStream(of: Hail.Input.self)
        let (behalf, config, place) = (answering.behalf, self.config, try room().1)
        let token = UUID()
        let talks = try await actorSystem.agentRuntime.models(for: config.agent).model(for: .talk) != nil
        let aloud = Answering.asking(answering.kind, talks: talks) == .aloud
        // Kept running: a restart brings the bot back, and it goes on with what it owes.
        let task = actorSystem.runningActors.keep(
            ConversationBot.self, id: config.id, for: config.id
        ) { [weak self] in
            let scope = AnsweringScope(
                read: { [weak self] in
                    // Its scope, as it's settled now that the work starts, and its agent.
                    guard
                        let scope = try await self?.whenLocal({ try await $0.access().opening(scopeOf: behalf) }),
                        let agent = try await self?.whenLocal({ try await $0.agent() })
                    else { throw CancellationError() }
                    // The agent's turns start a chain of their own, on behalf of whoever they
                    // answer, in the room they answer in: what they call comes from it.
                    try await CallChain.asking(scope, in: place) {
                        // What's spoken it answers aloud, when one of its models talks.
                        if aloud {
                            for try await update in agent.streamResponse(to: rounds, generating: Spoken.self) {
                                _ = try await self?.whenLocal { try await $0.saw(update, in: token) }
                            }
                        } else {
                            for try await update in agent.streamResponse(to: rounds, generating: AgentReply.self) {
                                _ = try await self?.whenLocal { try await $0.saw(update, in: token) }
                            }
                        }
                    }
                    // A stream that was stopped ends as one that's over does.
                    try Task.checkCancellation()
                },
                beat: { [weak self] in _ = try await self?.whenLocal { try await $0.beat(in: token) } },
                ended: { [weak self] reason in await self?.whenLocal { await $0.ended(token, with: reason) } })
            do {
                try await withScope(scope) { .model(Self.failureWords(for: $0)) }
            } catch is CancellationError {
                // Stopped: the scope said so as it finished.
            } catch {
                self?.actorSystem.log.error(
                    "Answering failed", metadata: ["bot": "\(config.id.rawValue)", "error": "\(error)"])
            }
        }
        running = Running(token: token, rounds: giving, task: task, answering: answering)
    }

    /// One thing its agent did, in the answering `token`: it does what answering decides of it.
    private func saw<Answer: BotAnswer>(_ update: AgentRunUpdate<Answer>, in token: UUID) async throws {
        guard running?.token == token, let effects = running?.answering.saw(update) else { return }
        for effect in effects {
            switch effect {
            case .tell(let event): try await tell(event)
            case .answered(let rounds): try await emit { state in (state.answering(rounds), ()) }
            case .remember(let message, let party, let response):
                try await memory().heard(
                    message, by: party, at: try room().1, answered: response, from: config.name)
            case .name(let message, let response): nameIfUntitled(after: message, answered: response)
            case .finish:
                if running?.token == token { running?.rounds.finish() }
            }
        }
    }

    /// Shows it's still answering, in the answering `token`.
    private func beat(in token: UUID) async throws {
        guard let current = running, current.token == token, let beat = current.answering.beat else { return }
        try await tell(beat)
    }

    /// The answering `token` is over. Rounds it left open ended for `reason`, and its room is told;
    /// then what it still owes is answered.
    private func ended(_ token: UUID, with reason: Failure.Reason?) async {
        guard let over = running, over.token == token else { return }
        running = nil
        do {
            if let ended = over.answering.ending(with: reason, at: Date()) {
                try await tell(.failed(ended))
                try await emit { state in (state.answering(ended.rounds), ()) }
            }
            waiting = []
            try await answerOwed()
        } catch {
            actorSystem.log.error(
                "Its room wasn't told how answering ended",
                metadata: ["bot": "\(config.id.rawValue)", "error": "\(error)"])
        }
    }

    // MARK: After a reply

    /// Names its room from `message` and its answer, when it has no title yet: one request to its
    /// model, as its node's agent runtime gives it, while it goes on. One that fails leaves it for
    /// the next reply.
    private func nameIfUntitled(after message: Round.Message, answered response: String) {
        guard namingPass == nil else { return }
        let (actorSystem, agentID) = (self.actorSystem, config.agent)
        namingPass = Task { [weak self] in
            do {
                guard let room = try await self?.whenLocal({ try $0.room().0 }), try await room.needsTitle() else {
                    await self?.whenLocal { $0.namingPass = nil }
                    return
                }
                let runtime = actorSystem.agentRuntime
                // Named by the agent's model for text, the one that answers.
                guard let model = try await runtime.models(for: agentID).model(for: .text) else {
                    throw AgentRuntimeError.configurationError("None of the agent's models can text.")
                }
                let endpoint = try await runtime.endpoint(for: model.id.identifier, agentID: agentID)
                let name = try await ConversationNamingService.name(
                    endpoint: endpoint, said: message.text, answered: response)
                try await room.suggest(title: name.title)
            } catch {
                actorSystem.log.warning(
                    "Could not name the room", metadata: ["error": .string(String(describing: error))])
            }
            await self?.whenLocal { $0.namingPass = nil }
        }
    }

    // MARK: Asked by whoever it works for

    /// What its agent knows, shown in its room for `party`, without opening a model turn. The
    /// snapshot is read from Hail's agent in one operation, so token usage and lifecycle data
    /// describe one coherent state.
    public distributed func showContext(for party: Party) async throws {
        let scope = try await access().opening(scopeOf: party)
        let agent = try await agent()
        let snapshot = try await CallChain.asking(scope, in: try room().1) {
            try await agent.contextSnapshot
        }
        try await tell(.notice(ContextPresentation.text(for: snapshot)))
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
    /// `party`. The model reads the live tool schemas and produces each call itself, and its reply
    /// is the report.
    public distributed func diagnose(for party: Party) async throws {
        try await tell(
            .notice("Running tool diagnostics — the agent will exercise its tools now. This takes a few minutes."))
        try await take(Round(opening: .said(Round.Message(text: Self.diagnosticsRequest, at: Date())), behalf: party))
    }

    // MARK: Why a round has no answer

    /// Why a round has no answer, in words for whoever it was answering.
    public static func failureWords(for error: any Error) -> String {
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

/// Why a bot refuses what it's asked.
public enum BotRefusal: Error, Codable, Sendable, Equatable {
    /// It's in no room: nothing can be opened for it, or said by it.
    case inNoRoom
    /// An actor asked for by this id is no conversation's bot.
    case notABot(VirtualActorID)
}

/// The lifecycle of answering a stream of rounds, as the scope runs it: reading what the agent does
/// until every round has ended, a heartbeat meanwhile, and how it ended told once.
private struct AnsweringScope: ScopeLifecycle {
    typealias Result = Void
    typealias Update = Never

    let read: @Sendable () async throws -> Void
    let beat: @Sendable () async throws -> Void
    /// How it ended: with nothing left open, or why what's open has no reply.
    let ended: @Sendable (Failure.Reason?) async -> Void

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
        case .failed(let reason): await ended(reason)
        case .cancelled: await ended(.stopped)
        }
    }
}
