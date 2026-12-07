import TurgaiCalls
import TurgaiConversations
import TurgaiPeople

/// Whether what was done in a chat was taken: its chat's connection keeps where it read up to only
/// past what was. Transport coordination, not anyone's state.
public actor ConversationInputReceipt {
    private var outcome: Outcome = .pending
    private var waiter: CheckedContinuation<Bool, Never>?

    private enum Outcome {
        case pending
        case accepted
        case rejected
        case cancelled
    }

    public init() {}

    /// Waits until what was done is taken, refused, or no longer handled, as its chat ends.
    public func wait() async -> Bool {
        switch outcome {
        case .accepted:
            return true
        case .rejected, .cancelled:
            return false
        case .pending:
            return await withCheckedContinuation { continuation in
                switch outcome {
                case .accepted:
                    continuation.resume(returning: true)
                case .rejected, .cancelled:
                    continuation.resume(returning: false)
                case .pending:
                    waiter = continuation
                }
            }
        }
    }

    public func acknowledge() {
        guard case .pending = outcome else { return }
        outcome = .accepted
        waiter?.resume(returning: true)
        waiter = nil
    }

    /// Rejects the delivery because application handling failed. The caller
    /// must not checkpoint the provider update in this case.
    public func reject() {
        guard case .pending = outcome else { return }
        outcome = .rejected
        waiter?.resume(returning: false)
        waiter = nil
    }

    public func cancel() {
        guard case .pending = outcome else { return }
        outcome = .cancelled
        waiter?.resume(returning: false)
        waiter = nil
    }
}

/// A channel-neutral input plus the checkpoint receipt owned by the adapter.
/// The input itself remains a pure domain value.
public struct ConversationInputDelivery: Sendable {
    /// The space whose conversation it's for.
    public let space: SpaceID
    public let input: ConversationInput
    public let receipt: ConversationInputReceipt

    public init(in space: SpaceID, input: ConversationInput, receipt: ConversationInputReceipt) {
        self.space = space
        self.input = input
        self.receipt = receipt
    }
}

/// A command given in a chat, as its connection reads it from the platform's update.
public enum ConversationCommand: Sendable, Equatable {
    /// `/link`: a code to link this way in with another, or one entered from it.
    case link(
        LinkAsk,
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    case reminders(
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    case tasks(
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    case pauseTask(
        id: String,
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    case unpauseTask(
        id: String,
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    case cancelTask(
        id: String,
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    case cancelReminder(
        id: String,
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    /// The objects the person may read here, each to show.
    case objects(
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    /// One of those objects, by its id, shown as its card.
    case object(
        id: String,
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    /// One of the person's remembered facts, by its id, forgotten.
    case forgetFact(
        id: String,
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    /// What the person says is remembered again.
    case memoryOn(
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    /// What the person says is no longer remembered.
    case memoryOff(
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
}

public enum ConversationInput: Sendable, Equatable {
    case message(
        InboundMessage,
        turnID: TelegramRoundID
    )
    /// The session, a chat's on its platform, shown what happens in it, for everyone in the chat.
    case connectChat(ConversationID)
    /// `by` emptying it.
    case reset(ConversationID, by: UserID)
    /// `by` stopping the reply it's working on, everything said kept.
    case stop(ConversationID, by: UserID)
    /// Someone answered an access request of its space, as the link they answered through says.
    case answer(conversationID: ConversationID, AccessRequestID, AccessAnswer, by: UserID)
    case memory(
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    case forget(
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    case context(
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    case diagnose(
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    case command(ConversationCommand)
}
