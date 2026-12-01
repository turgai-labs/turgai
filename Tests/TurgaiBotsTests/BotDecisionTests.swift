import Testing
import TurgaiCalls
import TurgaiConversations

@testable import TurgaiBots

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A bot's turns in a conversation, as its decisions run them.
struct BotDecisionTests {
    private let conversationID = ConversationID(
        channel: ChannelID("test"),
        externalAddress: ExternalConversationAddress("conversation-1")
    )
    private let participantID = ParticipantID("user-1")
    private let person = Person.ann
    /// The bot whose turns these are.
    private let bot = BotID(rawValue: "helper")
    /// When the model answers, in these turns.
    private let replied = Date(timeIntervalSince1970: 3)
    /// The agent's turn that answers, in these turns.
    private let agentTurn = AgentTurnID(rawValue: "agent-turn-1")

    /// What `action` comes to, as the bot runs it: its events applied, and its effects.
    private func step(_ state: BotState, _ action: BotAction) -> (BotState, [BotEffect]) {
        let decision = BotDecision(action, for: bot, in: conversationID, as: state)
        return (state.applying(decision.events), decision.effects)
    }

    private func makeMessage(
        id: UUID = UUID(),
        text: String,
        at: Date = Date(timeIntervalSince1970: 100)
    ) -> InboundMessage {
        InboundMessage(
            id: MessageID(rawValue: id),
            conversationID: conversationID,
            participantID: participantID,
            person: person,
            text: text,
            receivedAt: at
        )
    }

    private func makeTurnID(_ value: UInt8) -> TurgaiConversations.TurnID {
        TurgaiConversations.TurnID(rawValue: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, value)))
    }

    private func makeReply(_ text: String) -> ConversationReply {
        ConversationReply(text)!
    }

    /// A turn that needed what its scope didn't allow waits for the answer, which continues it:
    /// its asker is told the answer, as their next message, whoever gave it.
    @Test
    func anAnswerContinuesTheTurnThatWaitedForIt() {
        let asked = InboundMessage(
            conversationID: conversationID, participantID: participantID, person: person,
            text: "What's the forecast?",
            receivedAt: Date(timeIntervalSince1970: 1))
        let turn = TurgaiConversations.TurnID()
        var state = step(
            BotState(),
            .receive(message: asked, turnID: turn)
        ).0
        let forecast = ExactRequest.http(method: "GET", url: "https://example.com/forecast", body: Data())
        let request = AccessRequest(
            id: AccessRequestID(UUID()), request: forecast, by: .person(UserAddress(asked.person.id)), place: nil,
            standing: .waiting)

        state = step(state, .awaiting(request.id)).0
        #expect(state.awaiting[request.id]?.message == asked)
        // The same request again is the same wait.
        #expect(BotDecision(.awaiting(request.id), for: bot, in: conversationID, as: state).events.isEmpty)
        state = step(state, .modelCompleted(turnID: turn, completion: .void, at: replied)).0

        let next = TurgaiConversations.TurnID()
        let (continued, effects) = step(
            state, .answered(request, .once, turnID: next, at: Date(timeIntervalSince1970: 2)))
        #expect(continued.awaiting.isEmpty)
        guard case .runReply(let reply)? = effects.first(where: { if case .runReply = $0 { true } else { false } })
        else {
            Issue.record("the waiting turn didn't continue")
            return
        }
        #expect(reply.turnID == next)
        #expect(reply.message.person == asked.person)
        #expect(reply.message.text == "Allowed once: GET https://example.com/forecast")
        // An answer no turn waits for continues nothing.
        #expect(
            BotDecision(
                .answered(request, .no, turnID: TurgaiConversations.TurnID(), at: Date()), for: bot, in: conversationID,
                as: continued
            ).events.isEmpty)
    }

    @Test
    func receivingMessageStartsTurnAndPersists() {
        let state = BotState()

        let (next, effects) = step(
            state,
            .receive(message: makeMessage(text: "  hello  "), turnID: makeTurnID(1))
        )

        guard case .running(let turnID) = next.inbox.status else {
            Issue.record("Expected a running turn")
            return
        }
        #expect(next.inbox.pendingMessages.isEmpty)
        #expect(
            effects.contains(where: { effect in
                if case .runReply(let request) = effect {
                    return request.conversationID == conversationID
                        && request.turnID == turnID
                        && request.message.text == "hello"
                }
                return false
            }))
    }

    @Test
    func messagesReceivedDuringTurnAreQueuedAndProcessedInOrder() {
        let initial = BotState()
        let (running, _) = step(
            initial,
            .receive(message: makeMessage(text: "first"), turnID: makeTurnID(1))
        )
        guard case .running(let firstTurnID) = running.inbox.status else {
            Issue.record("Expected first turn to be running")
            return
        }

        let (queued, _) = step(
            running,
            .receive(message: makeMessage(text: "second"), turnID: makeTurnID(2))
        )
        #expect(queued.inbox.pendingMessages.count == 1)

        let (completed, completionEffects) = step(
            queued,
            .modelCompleted(
                turnID: firstTurnID,
                completion: .reply(makeReply("first answer"), agentTurn: agentTurn),
                at: replied
            )
        )

        guard case .running(let secondTurnID) = completed.inbox.status else {
            Issue.record("Expected queued message to start a second turn")
            return
        }
        #expect(completed.inbox.pendingMessages.isEmpty)
        #expect(
            completionEffects.contains(where: { effect in
                if case .runReply(let request) = effect {
                    return request.turnID == secondTurnID
                        && request.message.text == "second"
                }
                return false
            }))
    }

    @Test
    func receivingTheSameMessageAgainIsIdempotent() {
        let message = makeMessage(text: "scheduled prompt")
        let initial = BotState()
        let (running, _) = step(
            initial,
            .receive(
                message: message,
                turnID: makeTurnID(1))
        )
        guard case .running(let turnID) = running.inbox.status else {
            Issue.record("Expected the first message to start a turn")
            return
        }

        let (completed, _) = step(
            running,
            .modelCompleted(
                turnID: turnID,
                completion: .reply(makeReply("answer"), agentTurn: agentTurn),
                at: replied
            )
        )
        let (duplicate, effects) = step(
            completed,
            .receive(
                message: message,
                turnID: makeTurnID(2))
        )

        #expect(duplicate == completed)
        #expect(effects.isEmpty)
    }

    @Test
    func modelCompletionDoesNotPublishBecauseReplyScopeOwnsDelivery() {
        let state = BotState()
        let (running, _) = step(
            state,
            .receive(message: makeMessage(text: "hello"), turnID: makeTurnID(1))
        )
        guard case .running(let turnID) = running.inbox.status else {
            Issue.record("Expected a running turn")
            return
        }

        let (completed, effects) = step(
            running,
            .modelCompleted(
                turnID: turnID,
                completion: .reply(makeReply("hello"), agentTurn: agentTurn),
                at: replied
            )
        )

        #expect(completed.inbox.status == .idle)
        // Said to its conversation, and kept until the conversation takes it.
        let said = BotMessage.reply(BotReply(turnID: turnID, bot: bot, reply: ConversationReply("hello")!, at: replied))
        #expect(completed.unsaid == [said])
        #expect(effects == [.tell(said)])
        // It keeps which of its agent's turns answered it.
        #expect(completed.agentTurns == [agentTurn: turnID])

        let (delivered, deliveryEffects) = step(completed, .said(turnID))
        #expect(delivered.unsaid.isEmpty)
        #expect(deliveryEffects.isEmpty)
    }

    @Test
    func voidCompletionClosesTurnWithoutQueueingReply() {
        let state = BotState()
        let (running, _) = step(
            state,
            .receive(message: makeMessage(text: "work"), turnID: makeTurnID(1))
        )
        guard case .running(let turnID) = running.inbox.status else {
            Issue.record("Expected a running turn")
            return
        }

        let (completed, effects) = step(
            running,
            .modelCompleted(turnID: turnID, completion: .void, at: replied)
        )

        #expect(completed.inbox.status == .idle)
        #expect(completed.unsaid.isEmpty)
        #expect(effects == [.tell(.show(.reply(.completed(conversationID: conversationID, turnID: turnID))))])
    }

    @Test
    func recoveryRestartsRunningTurnWithoutChangingItsState() {
        let pending = PendingConversationMessage(
            message: makeMessage(text: "hello"),
            turnID: makeTurnID(1))
        let running = BotState().applying([.inbox(.turnStarted(pending))])

        let (recovered, effects) = step(running, .resume)

        #expect(recovered == running)
        #expect(
            effects == [
                .runReply(
                    ConversationTurnRequest(
                        conversationID: conversationID,
                        turnID: pending.turnID,
                        message: pending.message
                    )
                )
            ])
    }

    @Test
    func recoveryStartsAQueuedTurnLeftAfterAnIdleCrashWindow() {
        let pending = PendingConversationMessage(
            message: makeMessage(text: "queued"),
            turnID: makeTurnID(1))
        // Queued, and then the process stopped before its turn started.
        let state = BotState().applying([.inbox(.queued(pending))])

        let (recovered, effects) = step(state, .resume)

        #expect(recovered.inbox.status == .running(pending.turnID))
        #expect(recovered.inbox.activeMessage == pending)
        #expect(recovered.inbox.pendingMessages.isEmpty)
        #expect(
            effects.contains(where: { effect in
                if case .runReply(let request) = effect {
                    return request.turnID == pending.turnID
                }
                return false
            }))
    }

    @Test
    func staleModelEventsAreIgnored() {
        let state = BotState()
        let (running, _) = step(
            state,
            .receive(message: makeMessage(text: "hello"), turnID: makeTurnID(1))
        )
        let staleTurnID = makeTurnID(99)

        let (next, effects) = step(
            running,
            .modelCompleted(
                turnID: staleTurnID,
                completion: .reply(makeReply("stale"), agentTurn: agentTurn),
                at: replied
            )
        )

        #expect(next == running)
        #expect(effects.isEmpty)
    }

    /// A message waiting when a turn fails is the person's next word: it starts right away, as
    /// after a reply. With nothing waiting, the failure stays until it's cleared.
    @Test
    func aFailedTurnLetsTheNextQueuedMessageStart() {
        let state = BotState()
        let (running, _) = step(
            state,
            .receive(message: makeMessage(text: "first"), turnID: makeTurnID(1))
        )
        let (queued, _) = step(
            running,
            .receive(message: makeMessage(text: "second"), turnID: makeTurnID(2))
        )
        let failure = ConversationFailure(kind: .model, message: "Ollama unavailable")
        let (next, effects) = step(
            queued, .modelFailed(turnID: makeTurnID(1), failure: failure, agentTurn: nil, at: replied))

        #expect(next.inbox.status == .running(makeTurnID(2)))
        #expect(next.inbox.pendingMessages.isEmpty)
        #expect(
            effects.contains(where: { effect in
                if case .runReply = effect { return true }
                return false
            }))

        let (failed, failureEffects) = step(
            next, .modelFailed(turnID: makeTurnID(2), failure: failure, agentTurn: nil, at: replied))
        #expect(failed.inbox.status == .failed(failure))
        // Said to its conversation: the turn ended with no reply.
        #expect(
            failureEffects == [
                .tell(.failure(BotFailure(turnID: makeTurnID(2), bot: bot, failure: failure, at: replied)))
            ])
    }

    @Test
    func resetCancelsActiveTurnAndClearsConversation() {
        let state = BotState()
        let (running, _) = step(
            state,
            .receive(message: makeMessage(text: "hello"), turnID: makeTurnID(1))
        )
        guard case .running(let turnID) = running.inbox.status else {
            Issue.record("Expected a running turn")
            return
        }

        let (reset, effects) = step(running, .reset)

        #expect(reset.inbox.status == .idle)
        #expect(reset.inbox.pendingMessages.isEmpty)
        #expect(effects == [.cancelModel(turnID)])
    }

    /// Stopping cancels the turn running and keeps everything said; the model's failure, as
    /// cancelled, then closes the turn. With nothing running, it does nothing.
    @Test
    func stopCancelsTheRunningTurnAndKeepsTheConversation() {
        let state = BotState()
        let (running, _) = step(
            state,
            .receive(message: makeMessage(text: "hello"), turnID: makeTurnID(1))
        )
        guard case .running(let turnID) = running.inbox.status else {
            Issue.record("Expected a running turn")
            return
        }

        let (stopped, effects) = step(running, .stop)

        #expect(stopped == running)
        #expect(effects == [.cancelModel(turnID)])

        let (idle, idleEffects) = step(state, .stop)
        #expect(idle == state)
        #expect(idleEffects.isEmpty)
    }
}
