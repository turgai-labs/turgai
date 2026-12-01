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

/// A bot answering in its conversation: its agent there, a virtual actor its space owns, runs each
/// turn, and what it does on the way is shown to whoever follows the conversation.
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

    /// Runs the turn that answers `request`, on behalf of `turnScope`: its reply, or why there's
    /// none, comes back to it. A turn it was answering is cancelled first.
    func answer(_ request: ConversationTurnRequest, as turnScope: CallScope) {
        answering?.task.cancel()
        let actorSystem = self.actorSystem
        let conversationID = config.conversationID
        let place = conversationID.address(in: home)
        let scope = TurnScope(
            conversationID: conversationID,
            turnID: request.turnID,
            broadcast: { [weak self] event in await self?.whenLocal { $0.tell(.show(event)) } },
            phase: { [weak self] in await self?.whenLocal { $0.followedTurn?.phase ?? .thinking } ?? .thinking },
            complete: { [weak self] completion in
                await self?.whenLocal {
                    _ = $0.ended(request.turnID)
                    await $0.modelEvent(.completed(turnID: request.turnID, completion: completion))
                }
            },
            operation: { [weak self] in
                guard let self else { throw CancellationError() }
                // The agent's turn starts a chain of its own, on behalf of whoever it answers, in
                // the conversation it answers in: what it calls comes from it. What it does
                // meanwhile comes back with it, and reaches whoever follows the conversation.
                let started = ContinuousClock.now
                let turn = request.turnID.rawValue
                actorSystem.log.debug(
                    "Turn started", metadata: ["conversation": "\(conversationID.stableKey)", "turn": "\(turn)"])
                let agent = try await self.whenLocal { try await $0.agent() }
                let response = try await CallChain.$current.withValue(.start(turnScope, in: place)) {
                    try await agent?.answer(request) { [weak self] event in
                        await self?.whenLocal { await $0.follow(event, of: request.turnID) }
                    }
                }
                guard let response else { throw CancellationError() }
                actorSystem.log.debug(
                    "Turn answered",
                    metadata: [
                        "conversation": "\(conversationID.stableKey)", "turn": "\(turn)",
                        "took": "\(ContinuousClock.now - started)",
                    ])
                await self.whenLocal {
                    await $0.remember(request, answered: response.reply.text)
                    $0.nameIfUntitled(after: request, answered: response.reply.text)
                }
                return .reply(response.reply, agentTurn: response.agentTurn)
            }
        )
        // Kept running: a restart brings the bot back, and the turn goes on.
        let config = self.config
        let task = actorSystem.runningActors.keep(
            ConversationBot.self, id: Self.actorID(of: config.bot, in: conversationID, of: home), dependency: config,
            for: config
        ) { [weak self] in
            let failure: ConversationFailure
            do {
                _ = try await withScope(scope) { error in Self.modelFailure(for: error) }
                return
            } catch is CancellationError {
                failure = ConversationFailure(kind: .cancelled, message: "Stopped.")
            } catch let thrown as ConversationFailure {
                failure = thrown
                Self.log(failure.message, of: request, on: actorSystem)
            } catch {
                // The scope already showed the mapped failure. The bot still needs it, so the
                // durable turn closes, while the original error stays in the logs.
                failure = Self.modelFailure(for: error)
                Self.log(String(describing: error), of: request, on: actorSystem)
            }
            await self?.whenLocal {
                let agentTurn = $0.ended(request.turnID)
                await $0.modelEvent(
                    .failed(turnID: request.turnID, kind: failure.kind, message: failure.message, agentTurn: agentTurn))
            }
        }
        answering = (request.turnID, task)
    }

    /// The turn `turnID` ended: its agent's own turn it opened, if it did.
    private func ended(_ turnID: TurgaiConversations.TurnID) -> AgentTurnID? {
        if answering?.turnID == turnID { answering = nil }
        return agentTurns.removeValue(forKey: turnID)
    }

    // MARK: Following the agent's turn

    /// One thing the agent did in the turn `turnID`, shown as part of it.
    private func follow(_ event: HailModelEvent, of turnID: TurgaiConversations.TurnID) async {
        let conversationID = config.conversationID
        if case .started(let agentTurn) = event {
            agentTurns[turnID] = agentTurn
            followedTurn = FollowedTurn(id: turnID)
            return
        }
        if case .completed = event {
            followedTurn = nil
            return
        }
        var turn = followedTurn ?? FollowedTurn(id: turnID)
        defer { followedTurn = turn }
        switch event {
        case .reasoning:
            show(phase: .thinking, of: &turn)
        case .status(let message):
            tell(.show(.reply(.status(conversationID: conversationID, turnID: turnID, message: message))))
        case .toolCalled(let name, let arguments, let at):
            tell(.show(.reply(.status(conversationID: conversationID, turnID: turnID, message: "Using \(name)…"))))
            tell(
                .show(
                    .reply(
                        .step(
                            conversationID: conversationID, turnID: turnID,
                            step: .toolCalled(name: name, arguments: arguments, at: at)))))
        case .toolFinished(let name, let output, let failure, let at):
            tell(
                .show(
                    .reply(
                        .step(
                            conversationID: conversationID, turnID: turnID,
                            step: .toolFinished(name: name, output: output, failure: failure, at: at)))))
        case .reply(let text):
            show(phase: .typing, of: &turn)
            turn.text = text
            tell(.show(.reply(.partial(conversationID: conversationID, turnID: turnID, text: turn.text))))
        case .needed(let request):
            // The turn's scope didn't allow it: it asks its space, in the turn's own chain.
            do {
                try await needed(request)
            } catch {
                actorSystem.log.error(
                    "Could not ask for what a turn needed",
                    metadata: ["request": .string("\(request)"), "error": .string("\(error)")])
            }
        case .started, .completed:
            break
        }
    }

    private func show(phase: ReplyPhase, of turn: inout FollowedTurn) {
        guard turn.phase != phase else { return }
        turn.phase = phase
        tell(.show(.reply(.phase(conversationID: config.conversationID, turnID: turn.id, phase: phase))))
    }

    // MARK: After a turn

    /// What was said and answered in `request`, handed to its space, which keeps it for its author's
    /// memory when they remember.
    private func remember(_ request: ConversationTurnRequest, answered response: String) async {
        guard !request.message.text.trimmed().isEmpty else { return }
        do {
            try await heard(request.message, answered: response)
        } catch {
            actorSystem.log.warning(
                "Could not record memory observation", metadata: ["error": .string(String(describing: error))])
        }
    }

    /// Names its conversation from `request` and its answer, when it has no title yet: one request
    /// to its model, as its node's agent runtime gives it, while it goes on. One that fails leaves
    /// it for the next turn.
    private func nameIfUntitled(after request: ConversationTurnRequest, answered response: String) {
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
                    endpoint: endpoint, said: request.message.text, answered: response)
                if let title = ConversationTitle(name.title) { try await room.name(title) }
            } catch {
                actorSystem.log.warning(
                    "Could not name the conversation", metadata: ["error": .string(String(describing: error))])
            }
            await self?.whenLocal { $0.namingPass = nil }
        }
    }

    static func modelFailure(for error: any Error) -> ConversationFailure {
        ConversationFailure(kind: .model, message: failureWords(for: error))
    }

    /// Why a turn has no answer, in words for whoever it was answering.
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

    private static func log(_ error: String, of request: ConversationTurnRequest, on actorSystem: ClusterSystem) {
        actorSystem.log.error(
            "Model turn failed",
            metadata: [
                "conversationID": .string(request.conversationID.stableKey),
                "turnID": .string(request.turnID.rawValue.uuidString),
                "error": .string(error),
            ]
        )
    }
}

/// The turn a bot is answering: what it shows, so far.
struct FollowedTurn: Sendable {
    let id: TurgaiConversations.TurnID
    var phase: ReplyPhase = .thinking
    var text = ""
}

/// One bot turn's lifecycle, as the scope runs it.
private struct TurnScope: ScopeLifecycle {
    typealias Result = ConversationCompletion
    typealias Update = Never

    let conversationID: ConversationID
    let turnID: TurgaiConversations.TurnID
    let broadcast: @Sendable (OutboundEvent) async -> Void
    /// What the turn is doing now, as the bot follows it from the agent's activity.
    let phase: @Sendable () async -> ReplyPhase
    let complete: @Sendable (ConversationCompletion) async -> Void
    let operation: @Sendable () async throws -> ConversationCompletion

    func start() async {}

    func heartbeat() async {
        await broadcast(.reply(.keepAlive(conversationID: conversationID, turnID: turnID, phase: await phase())))
    }

    func perform(using _: PartialSink<Never>) async throws -> ConversationCompletion {
        try await operation()
    }

    func update(_ update: Never) async {}

    func finish(_ outcome: ScopeOutcome<ConversationCompletion>) async {
        switch outcome {
        case .completed(let completion):
            // Kept first: the reply goes to the conversation from what the bot keeps.
            await complete(completion)
        case .failed:
            // The failure is said as the turn's failure, once it's kept.
            break
        case .cancelled:
            break
        }
    }
}
