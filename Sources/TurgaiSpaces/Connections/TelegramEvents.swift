import Logging
import TurgaiCalls
import TurgaiConversations
import TurgaiPeople
import TurgaiTelegram

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

public enum TelegramCommand: String, Sendable, Equatable {
    case start
    case link
    case reset
    case memory
    case forget
    case context
    case diagnose
    case reminders
    case tasks
    case pauseTask = "pause-task"
    case unpauseTask = "unpause-task"
    case cancelTask = "cancel-task"
    case cancelReminder = "cancel-reminder"
    case objects
    case object
    case forgetFact = "forget-fact"
    case memoryOn = "memory-on"
    case memoryOff = "memory-off"
}

public enum TelegramInboundEvent: Equatable, Sendable {
    case message(
        InboundMessage,
        telegramMessageID: Int64,
        turnID: TelegramRoundID,
        supportsDrafts: Bool
    )
    case start(
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
    case reset(
        conversationID: ConversationID,
        participantID: ParticipantID,
        userID: UserID
    )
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
    /// Someone's answer to an access request of the chat's space, by tapping its button.
    case answer(conversationID: ConversationID, AccessRequestID, AccessAnswer, by: UserID)
}

/// The buttons an access request is answered with in its chat: each says the answer and the
/// request's ID, and nothing else.
public enum TelegramAnswerButton {
    private static let prefix = "turgai-access"

    public static func data(for id: AccessRequestID, _ answer: AccessAnswer) -> String {
        "\(prefix):\(word(for: answer)):\(id.rawValue.uuidString)"
    }

    /// The request and the answer a button's data says, if it's one of these.
    public static func answer(in data: String) -> (id: AccessRequestID, answer: AccessAnswer)? {
        let parts = data.split(separator: ":", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == prefix, let id = UUID(uuidString: parts[2]),
            let answer = [AccessAnswer.once, .always, .everyone, .no].first(where: { word(for: $0) == parts[1] })
        else { return nil }
        return (AccessRequestID(id), answer)
    }

    private static func word(for answer: AccessAnswer) -> String {
        switch answer {
        case .once: "once"
        case .always: "always"
        case .everyone: "everyone"
        case .no: "no"
        }
    }
}

public enum TelegramPublisherError: Error, Equatable, Sendable {
    case invalidConversation(ConversationID)
    /// A message id that isn't Telegram's.
    case invalidMessage(ChannelMessageID)
}

/// Transport limits for Telegram's streaming and activity endpoints.
///
/// These limits live in the Telegram adapter. They are deliberately not part
/// of Hail's turn model: the connection coalesces replaceable previews while
/// this boundary decides how quickly Telegram can receive updates.
public struct TelegramDeliveryConfiguration: Sendable, Equatable {
    public let minimumDraftInterval: Duration
    public let minimumTypingActionInterval: Duration
    public let fallbackRateLimitDelay: Duration
    public let maximumRateLimitRetries: Int

    public init(
        minimumDraftInterval: Duration = .seconds(1),
        minimumTypingActionInterval: Duration = .seconds(4),
        fallbackRateLimitDelay: Duration = .seconds(1),
        maximumRateLimitRetries: Int = 3
    ) {
        self.minimumDraftInterval = max(.zero, minimumDraftInterval)
        self.minimumTypingActionInterval = max(.zero, minimumTypingActionInterval)
        self.fallbackRateLimitDelay = max(.zero, fallbackRateLimitDelay)
        self.maximumRateLimitRetries = max(0, maximumRateLimitRetries)
    }
}

/// Interprets the scoped reply lifecycle as Telegram actions.
public actor TelegramEventPublisher {
    private struct DraftKey: Hashable, Sendable {
        let conversationID: ConversationID
        let turnID: TelegramRoundID
    }

    private let client: TelegramAPIClient
    private let maximumTextLength: Int
    private let delivery: TelegramDeliveryConfiguration
    private let clock = ContinuousClock()
    private var sourceMessageIDs: [ConversationID: [TelegramRoundID: Int64]] = [:]
    private var draftIDs: [ConversationID: [TelegramRoundID: Int64]] = [:]
    private var draftEnabledConversations: Set<ConversationID> = []
    private var lastSentDraftText: [DraftKey: String] = [:]
    private var lastTypingActionReservation: [ConversationID: ContinuousClock.Instant] = [:]
    private var nextDraftID: Int64 = 1
    private static let deliveryBackoff: [Duration] = [.seconds(1), .seconds(2)]

    public init(
        client: TelegramAPIClient,
        maximumTextLength: Int = 4_096,
        delivery: TelegramDeliveryConfiguration = TelegramDeliveryConfiguration()
    ) {
        self.client = client
        self.maximumTextLength = max(1, maximumTextLength)
        self.delivery = delivery
    }

    public func publish(_ event: OutboundEvent) async throws {
        switch event {
        case .said, .stopped, .left, .deleted:
            // What people say is shown where they said it; the rest isn't the chat's to show.
            break
        case .reply(let reply):
            switch reply {
            case .step:
                break
            case .started(let conversationID, let round):
                let turnID = TelegramRoundID(round)
                await setReaction(
                    .thinking,
                    conversationID: conversationID,
                    turnID: turnID
                )
                try await sendTypingAction(for: conversationID)

            case .phase(let conversationID, let round, let phase):
                let turnID = TelegramRoundID(round)
                switch phase {
                case .thinking:
                    await setReaction(
                        .thinking,
                        conversationID: conversationID,
                        turnID: turnID
                    )
                    try await sendTypingAction(for: conversationID)
                case .typing:
                    await setReaction(
                        .typing,
                        conversationID: conversationID,
                        turnID: turnID
                    )
                    try await sendTypingAction(for: conversationID)
                }

            case .partial(let conversationID, let round, let text):
                let turnID = TelegramRoundID(round)
                guard draftEnabledConversations.contains(conversationID) else {
                    return
                }
                let chatID = try chatID(for: conversationID)
                let html = TelegramHTMLFormatter.streamingFirstChunk(
                    markdown: text,
                    maximumLength: maximumTextLength
                )
                guard !html.isEmpty else { return }
                let key = DraftKey(conversationID: conversationID, turnID: turnID)
                guard lastSentDraftText[key] != html else { return }
                let draftID = draftID(for: conversationID, turnID: turnID)
                try await client.sendMessageDraft(chatID, draftID, html, .html)
                lastSentDraftText[key] = html

            case .keepAlive(let conversationID, let round, let phase):
                let turnID = TelegramRoundID(round)
                guard phase == .thinking || phase == .typing else { return }
                if draftEnabledConversations.contains(conversationID),
                    let html = lastSentDraftText[
                        DraftKey(conversationID: conversationID, turnID: turnID)
                    ]
                {
                    let chatID = try chatID(for: conversationID)
                    let draftID = draftID(for: conversationID, turnID: turnID)
                    // Telegram drafts are ephemeral. Refresh the current
                    // draft during a long model/tool round so the user keeps
                    // seeing the latest visible text until the final message
                    // is sent.
                    try? await client.sendMessageDraft(
                        chatID,
                        draftID,
                        html,
                        .html
                    )
                }
                try await sendTypingAction(for: conversationID)

            case .status(let conversationID, _, _):
                try await sendTypingAction(for: conversationID)

            case .finished(let conversationID, let round, let text, _):
                let turnID = TelegramRoundID(round)
                let chatID = try chatID(for: conversationID)
                let replyTo = replyParameters(
                    conversationID: conversationID,
                    turnID: turnID
                )
                await setReaction(
                    nil,
                    conversationID: conversationID,
                    turnID: turnID
                )
                for chunk in TelegramHTMLFormatter.chunks(
                    markdown: text,
                    maximumLength: maximumTextLength
                ) {
                    _ = try await sendMessage(
                        text: chunk,
                        chatID: chatID,
                        replyParameters: replyTo
                    )
                }
                sourceMessageIDs[conversationID]?[turnID] = nil
                draftIDs[conversationID]?[turnID] = nil
                lastSentDraftText[DraftKey(conversationID: conversationID, turnID: turnID)] = nil

            case .completed(let conversationID, let round):
                let turnID = TelegramRoundID(round)
                _ = try chatID(for: conversationID)
                await setReaction(
                    nil,
                    conversationID: conversationID,
                    turnID: turnID
                )
                sourceMessageIDs[conversationID]?[turnID] = nil
                draftIDs[conversationID]?[turnID] = nil
                lastSentDraftText[DraftKey(conversationID: conversationID, turnID: turnID)] = nil

            case .failed(let conversationID, let round, let text):
                let turnID = round.map(TelegramRoundID.init)
                let chatID = try chatID(for: conversationID)
                let replyTo = replyParameters(
                    conversationID: conversationID,
                    turnID: turnID
                )
                if let turnID {
                    await setReaction(
                        nil,
                        conversationID: conversationID,
                        turnID: turnID
                    )
                }
                for chunk in TelegramHTMLFormatter.chunks(
                    markdown: text,
                    maximumLength: maximumTextLength
                ) {
                    _ = try await sendMessage(
                        text: chunk,
                        chatID: chatID,
                        replyParameters: replyTo
                    )
                }
                if let turnID {
                    sourceMessageIDs[conversationID]?[turnID] = nil
                    draftIDs[conversationID]?[turnID] = nil
                    lastSentDraftText[DraftKey(conversationID: conversationID, turnID: turnID)] = nil
                }
            }

        case .posted(let conversationID, let post):
            // What an object posted, said with its name.
            let chatID = try chatID(for: conversationID)
            for chunk in TelegramHTMLFormatter.chunks(
                markdown: "**\(post.by.name)**\n\(post.text)", maximumLength: maximumTextLength)
            {
                _ = try await sendMessage(text: chunk, chatID: chatID, replyParameters: nil)
            }
        case .notice(let conversationID, let round, let text):
            let turnID = round.map(TelegramRoundID.init)
            let chatID = try chatID(for: conversationID)
            let replyTo = replyParameters(
                conversationID: conversationID,
                turnID: turnID
            )
            for chunk in TelegramHTMLFormatter.chunks(
                markdown: text,
                maximumLength: maximumTextLength
            ) {
                _ = try await sendMessage(
                    text: chunk,
                    chatID: chatID,
                    replyParameters: replyTo
                )
            }

        case .noticeWithActions(let conversationID, let round, let text, let actions):
            let turnID = round.map(TelegramRoundID.init)
            let chatID = try chatID(for: conversationID)
            let replyTo = replyParameters(
                conversationID: conversationID,
                turnID: turnID
            )
            let chunks = TelegramHTMLFormatter.chunks(
                markdown: text,
                maximumLength: maximumTextLength
            )
            let markup = TelegramInlineKeyboardMarkup(
                inlineKeyboard: actions.map { action in
                    [TelegramInlineKeyboardButton(text: action.label, callbackData: action.command)]
                }
            )
            for (index, chunk) in chunks.enumerated() {
                _ = try await client.sendMessageWithMarkup(
                    chatID,
                    chunk,
                    .html,
                    replyTo,
                    index == chunks.index(before: chunks.endIndex) ? markup : nil
                )
            }

        case .reset(let conversationID):
            sourceMessageIDs[conversationID] = nil
            draftIDs[conversationID] = nil
            draftEnabledConversations.remove(conversationID)
            lastSentDraftText = lastSentDraftText.filter {
                $0.key.conversationID != conversationID
            }
            lastTypingActionReservation[conversationID] = nil

        case .noted(let conversationID, let message):
            try await mark(message, .noted, in: conversationID)

        case .unnoted(let conversationID, let message):
            try await mark(message, nil, in: conversationID)

        case .asked(let conversationID, let request):
            // Asked in the chat; whoever taps answers, and its space decides whose answer counts.
            let markup = TelegramInlineKeyboardMarkup(
                inlineKeyboard: [
                    [
                        TelegramInlineKeyboardButton(
                            text: "Once", callbackData: TelegramAnswerButton.data(for: request.id, .once)),
                        TelegramInlineKeyboardButton(
                            text: "Always", callbackData: TelegramAnswerButton.data(for: request.id, .always)),
                        TelegramInlineKeyboardButton(
                            text: "Everyone", callbackData: TelegramAnswerButton.data(for: request.id, .everyone)),
                        TelegramInlineKeyboardButton(
                            text: "No", callbackData: TelegramAnswerButton.data(for: request.id, .no)),
                    ]
                ]
            )
            _ = try await client.sendMessageWithMarkup(
                try chatID(for: conversationID), "Allow this?\n\n\(request.request)", nil, nil, markup)

        case .answered(let conversationID, let request, let answer, _, _):
            let said =
                switch answer {
                case .once: "Allowed once"
                case .always: "Allowed from now on"
                case .everyone: "Allowed for everyone here from now on"
                case .no: "Not allowed"
                }
            _ = try await sendMessage(
                text: "\(said):\n\n\(request.request)", chatID: try chatID(for: conversationID), replyParameters: nil)
        }
    }

    public func setDraftsEnabled(
        _ enabled: Bool,
        for conversationID: ConversationID
    ) {
        if enabled {
            draftEnabledConversations.insert(conversationID)
        } else {
            draftEnabledConversations.remove(conversationID)
        }
    }

    /// Records the Telegram message that started a turn so the terminal reply
    /// can use Telegram's native reply relationship.
    public func markSeen(
        conversationID: ConversationID,
        telegramMessageID: Int64,
        turnID: TelegramRoundID
    ) async throws {
        sourceMessageIDs[conversationID, default: [:]][turnID] = telegramMessageID
        let chatID = try chatID(for: conversationID)
        try await client.setMessageReaction(chatID, telegramMessageID, .seen)
    }

    /// Sends a standalone message outside any model turn (greetings, status
    /// replies, and other host-originated text).
    public func sendText(conversationID: ConversationID, text: String) async throws {
        let chatID = try chatID(for: conversationID)
        for chunk in TelegramHTMLFormatter.chunks(
            markdown: text,
            maximumLength: maximumTextLength
        ) {
            _ = try await sendMessage(
                text: chunk,
                chatID: chatID,
                replyParameters: nil
            )
        }
    }

    private func sendMessage(
        text: String,
        chatID: Int64,
        replyParameters: TelegramReplyParameters?,
        backoff: ArraySlice<Duration> = TelegramEventPublisher.deliveryBackoff[...],
        rateLimitRetriesRemaining: Int? = nil
    ) async throws -> TelegramMessage {
        let rateLimitRetriesRemaining =
            rateLimitRetriesRemaining
            ?? delivery.maximumRateLimitRetries

        do {
            return try await client.sendMessage(
                chatID,
                text,
                .html,
                replyParameters
            )
        } catch let error as TelegramAPIError {
            if case .rateLimited(let retryAfter) = error {
                guard rateLimitRetriesRemaining > 0 else {
                    throw error
                }

                try await Task.sleep(
                    for: retryAfter ?? delivery.fallbackRateLimitDelay
                )
                try Task.checkCancellation()
                return try await sendMessage(
                    text: text,
                    chatID: chatID,
                    replyParameters: replyParameters,
                    backoff: backoff,
                    rateLimitRetriesRemaining: rateLimitRetriesRemaining - 1
                )
            }

            guard let delay = backoff.first else { throw error }
            try await Task.sleep(for: delay)
            try Task.checkCancellation()
            return try await sendMessage(
                text: text,
                chatID: chatID,
                replyParameters: replyParameters,
                backoff: backoff.dropFirst(),
                rateLimitRetriesRemaining: rateLimitRetriesRemaining
            )
        } catch {
            guard let delay = backoff.first else { throw error }
            try await Task.sleep(for: delay)
            try Task.checkCancellation()
            return try await sendMessage(
                text: text,
                chatID: chatID,
                replyParameters: replyParameters,
                backoff: backoff.dropFirst(),
                rateLimitRetriesRemaining: rateLimitRetriesRemaining
            )
        }
    }

    private func chatID(for conversationID: ConversationID) throws -> Int64 {
        guard conversationID.channel.providerName == "telegram",
            let chatID = Int64(conversationID.externalAddress.rawValue)
        else {
            throw TelegramPublisherError.invalidConversation(conversationID)
        }
        return chatID
    }

    private func sendTypingAction(for conversationID: ConversationID) async throws {
        let chatID = try chatID(for: conversationID)
        guard reserveTypingActionSlot(for: conversationID) else {
            return
        }
        try await withRateLimitRetry { [self] in
            try await self.client.sendChatAction(chatID, "typing")
        }
    }

    private func reserveTypingActionSlot(for conversationID: ConversationID) -> Bool {
        let now = clock.now
        if let last = lastTypingActionReservation[conversationID],
            now < last.advanced(by: delivery.minimumTypingActionInterval)
        {
            return false
        }
        lastTypingActionReservation[conversationID] = now
        return true
    }

    private func withRateLimitRetry<Value: Sendable>(
        _ operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        do {
            return try await operation()
        } catch let error as TelegramAPIError {
            guard case .rateLimited(let retryAfter) = error,
                delivery.maximumRateLimitRetries > 0
            else {
                throw error
            }

            return try await withRateLimitRetry(
                operation,
                remainingRetries: delivery.maximumRateLimitRetries - 1,
                retryAfter: retryAfter
            )
        }
    }

    private func withRateLimitRetry<Value: Sendable>(
        _ operation: @escaping @Sendable () async throws -> Value,
        remainingRetries: Int,
        retryAfter: Duration?
    ) async throws -> Value {
        try await Task.sleep(
            for: retryAfter ?? delivery.fallbackRateLimitDelay
        )
        try Task.checkCancellation()

        do {
            return try await operation()
        } catch let error as TelegramAPIError {
            guard case .rateLimited(let nextRetryAfter) = error,
                remainingRetries > 0
            else {
                throw error
            }

            return try await withRateLimitRetry(
                operation,
                remainingRetries: remainingRetries - 1,
                retryAfter: nextRetryAfter
            )
        }
    }

    private func draftID(
        for conversationID: ConversationID,
        turnID: TelegramRoundID
    ) -> Int64 {
        if let draftID = draftIDs[conversationID]?[turnID] {
            return draftID
        }

        let draftID = nextDraftID
        nextDraftID = nextDraftID == Int64.max ? 1 : nextDraftID + 1
        draftIDs[conversationID, default: [:]][turnID] = draftID
        return draftID
    }

    private func replyParameters(
        conversationID: ConversationID,
        turnID: TelegramRoundID?
    ) -> TelegramReplyParameters? {
        guard let turnID,
            let messageID = sourceMessageIDs[conversationID]?[turnID]
        else {
            return nil
        }
        return TelegramReplyParameters(messageID: messageID)
    }

    /// Marks `message` with `reaction`, or takes its mark off: a message from another channel, or
    /// one Telegram gave no id, has no mark here.
    private func mark(
        _ message: NotedMessage, _ reaction: TelegramReaction?, in conversationID: ConversationID
    ) async throws {
        guard let channelID = message.channelID else { return }
        guard let messageID = Int64(channelID.rawValue) else {
            throw TelegramPublisherError.invalidMessage(channelID)
        }
        try await client.setMessageReaction(try chatID(for: conversationID), messageID, reaction)
    }

    private func setReaction(
        _ reaction: TelegramReaction?,
        conversationID: ConversationID,
        turnID: TelegramRoundID
    ) async {
        guard let messageID = sourceMessageIDs[conversationID]?[turnID],
            let chatID = try? chatID(for: conversationID)
        else {
            return
        }

        try? await client.setMessageReaction(chatID, messageID, reaction)
    }

}
