import Logging
public import TurgaiCalls
public import TurgaiIntegrations

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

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

public enum TelegramShowingError: Error, Equatable, Sendable {
    /// A chat id that isn't Telegram's.
    case invalidChat(ChatID)
    /// A message id that isn't Telegram's.
    case invalidMessage(ChatMessageID)
}

/// Transport limits for Telegram's streaming and activity endpoints: how quickly Telegram can be
/// given previews and typing, and how often a rate limit is waited out.
public struct TelegramDeliveryConfiguration: Sendable, Equatable {
    public let minimumDraftInterval: Duration
    public let minimumTypingActionInterval: Duration
    public let fallbackRateLimitDelay: Duration
    public let maximumRateLimitRetries: Int
    /// How long a message that wasn't sent waits before each further try.
    public let sendBackoff: [Duration]

    public init(
        minimumDraftInterval: Duration = .seconds(1),
        minimumTypingActionInterval: Duration = .seconds(4),
        fallbackRateLimitDelay: Duration = .seconds(1),
        maximumRateLimitRetries: Int = 3,
        sendBackoff: [Duration] = [.seconds(1), .seconds(2)]
    ) {
        self.sendBackoff = sendBackoff
        self.minimumDraftInterval = max(.zero, minimumDraftInterval)
        self.minimumTypingActionInterval = max(.zero, minimumTypingActionInterval)
        self.fallbackRateLimitDelay = max(.zero, fallbackRateLimitDelay)
        self.maximumRateLimitRetries = max(0, maximumRateLimitRetries)
    }
}

/// Shows things in Telegram chats: an answer as reactions on the message that asked for it, typing,
/// a draft while it's written and a reply once it's whole; notices, buttons, and marks.
actor TelegramShower {
    private struct Answer: Hashable, Sendable {
        let chat: Int64
        let id: AnswerID
    }

    private let client: TelegramAPIClient
    private let maximumTextLength: Int
    private let delivery: TelegramDeliveryConfiguration
    private let clock = ContinuousClock()
    /// The message each answer under way answers.
    private var asked: [Answer: Int64] = [:]
    private var drafts: [Answer: Int64] = [:]
    /// The chats that show a draft while an answer is written.
    private var draftChats: Set<Int64> = []
    private var lastDraft: [Answer: String] = [:]
    private var lastTyping: [Int64: ContinuousClock.Instant] = [:]
    private var nextDraftID: Int64 = 1

    init(
        client: TelegramAPIClient, maximumTextLength: Int = 4_096,
        delivery: TelegramDeliveryConfiguration = TelegramDeliveryConfiguration()
    ) {
        self.client = client
        self.maximumTextLength = max(1, maximumTextLength)
        self.delivery = delivery
    }

    /// `message`, in `chat`, asks for `answer`: it's marked as seen, and the answer is shown on it
    /// and as a reply to it. A chat that shows drafts shows the answer as it's written.
    func asked(_ answer: AnswerID, by message: Int64, in chat: Int64, showingDrafts: Bool) async throws {
        showDrafts(showingDrafts, in: chat)
        asked[Answer(chat: chat, id: answer)] = message
        try await client.setMessageReaction(chat, message, .seen)
    }

    /// Whether `chat` shows an answer as it's written.
    func showDrafts(_ shows: Bool, in chat: Int64) {
        if shows { draftChats.insert(chat) } else { draftChats.remove(chat) }
    }

    /// `showing`, shown in `chat`.
    func show(_ showing: Showing, in chat: Int64) async throws {
        switch showing {
        case .started(let answer):
            await react(.thinking, to: answer, in: chat)
            try await typing(in: chat)

        case .phase(let answer, let phase):
            await react(phase == .thinking ? .thinking : .typing, to: answer, in: chat)
            try await typing(in: chat)

        case .preview(let answer, let text):
            guard draftChats.contains(chat) else { return }
            let html = TelegramHTMLFormatter.streamingFirstChunk(markdown: text, maximumLength: maximumTextLength)
            let key = Answer(chat: chat, id: answer)
            guard !html.isEmpty, lastDraft[key] != html else { return }
            try await client.sendMessageDraft(chat, draft(for: key), html, .html)
            lastDraft[key] = html

        case .working(let answer, let phase):
            let key = Answer(chat: chat, id: answer)
            if phase != nil, draftChats.contains(chat), let html = lastDraft[key] {
                // Telegram drafts are ephemeral: the one shown is refreshed during a long round, so
                // its reader keeps seeing the latest text until the whole answer is sent.
                do {
                    try await client.sendMessageDraft(chat, draft(for: key), html, .html)
                } catch {
                    // The typing action below still shows it's at work.
                }
            }
            try await typing(in: chat)

        case .finished(let answer, let text):
            let reply = replyParameters(for: answer, in: chat)
            await react(nil, to: answer, in: chat)
            try await send(text, in: chat, replyingTo: reply)
            forget(answer, in: chat)

        case .ended(let answer):
            await react(nil, to: answer, in: chat)
            forget(answer, in: chat)

        case .failed(let answer, let text):
            let reply = answer.flatMap { replyParameters(for: $0, in: chat) }
            if let answer { await react(nil, to: answer, in: chat) }
            try await send(text, in: chat, replyingTo: reply)
            if let answer { forget(answer, in: chat) }

        case .posted(let name, let text):
            try await send("**\(name)**\n\(text)", in: chat, replyingTo: nil)

        case .notice(let text, let answer, let buttons):
            let reply = answer.flatMap { replyParameters(for: $0, in: chat) }
            guard !buttons.isEmpty else { return try await send(text, in: chat, replyingTo: reply) }
            let chunks = TelegramHTMLFormatter.chunks(markdown: text, maximumLength: maximumTextLength)
            let markup = TelegramInlineKeyboardMarkup(
                inlineKeyboard: buttons.map { [TelegramInlineKeyboardButton(text: $0.label, callbackData: $0.command)] })
            for (index, chunk) in chunks.enumerated() {
                _ = try await client.sendMessageWithMarkup(
                    chat, chunk, .html, reply, index == chunks.index(before: chunks.endIndex) ? markup : nil)
            }

        case .asked(let request):
            // Asked in the chat; whoever taps answers, and whoever it's integrated with decides
            // whose answer counts.
            let markup = TelegramInlineKeyboardMarkup(
                inlineKeyboard: [
                    [("Once", AccessAnswer.once), ("Always", .always), ("Everyone", .everyone), ("No", .no)].map {
                        TelegramInlineKeyboardButton(
                            text: $0.0, callbackData: TelegramAnswerButton.data(for: request.id, $0.1))
                    }
                ])
            _ = try await client.sendMessageWithMarkup(chat, "Allow this?\n\n\(request.request)", nil, nil, markup)

        case .answered(let request, let answer):
            let said =
                switch answer {
                case .once: "Allowed once"
                case .always: "Allowed from now on"
                case .everyone: "Allowed for everyone here from now on"
                case .no: "Not allowed"
                }
            _ = try await sendMessage(text: "\(said):\n\n\(request.request)", chatID: chat, replyParameters: nil)

        case .noted(let message):
            try await client.setMessageReaction(chat, try Self.message(message), .noted)

        case .unnoted(let message):
            try await client.setMessageReaction(chat, try Self.message(message), nil)

        case .emptied:
            asked = asked.filter { $0.key.chat != chat }
            drafts = drafts.filter { $0.key.chat != chat }
            lastDraft = lastDraft.filter { $0.key.chat != chat }
            draftChats.remove(chat)
            lastTyping[chat] = nil
        }
    }

    /// `text`, sent to `chat` in as many messages as it takes.
    private func send(_ text: String, in chat: Int64, replyingTo reply: TelegramReplyParameters?) async throws {
        for chunk in TelegramHTMLFormatter.chunks(markdown: text, maximumLength: maximumTextLength) {
            _ = try await sendMessage(text: chunk, chatID: chat, replyParameters: reply)
        }
    }

    private func forget(_ answer: AnswerID, in chat: Int64) {
        let key = Answer(chat: chat, id: answer)
        asked[key] = nil
        drafts[key] = nil
        lastDraft[key] = nil
    }

    private static func message(_ id: ChatMessageID) throws(TelegramShowingError) -> Int64 {
        guard let message = Int64(id.rawValue) else { throw .invalidMessage(id) }
        return message
    }

    private func sendMessage(
        text: String,
        chatID: Int64,
        replyParameters: TelegramReplyParameters?,
        backoff: ArraySlice<Duration>? = nil,
        rateLimitRetriesRemaining: Int? = nil
    ) async throws -> TelegramMessage {
        let backoff = backoff ?? delivery.sendBackoff[...]
        let rateLimitRetriesRemaining = rateLimitRetriesRemaining ?? delivery.maximumRateLimitRetries
        do {
            return try await client.sendMessage(chatID, text, .html, replyParameters)
        } catch let error as TelegramAPIError {
            if case .rateLimited(let retryAfter) = error {
                guard rateLimitRetriesRemaining > 0 else { throw error }
                try await Task.sleep(for: retryAfter ?? delivery.fallbackRateLimitDelay)
                try Task.checkCancellation()
                return try await sendMessage(
                    text: text, chatID: chatID, replyParameters: replyParameters, backoff: backoff,
                    rateLimitRetriesRemaining: rateLimitRetriesRemaining - 1)
            }
            guard let delay = backoff.first else { throw error }
            try await Task.sleep(for: delay)
            try Task.checkCancellation()
            return try await sendMessage(
                text: text, chatID: chatID, replyParameters: replyParameters, backoff: backoff.dropFirst(),
                rateLimitRetriesRemaining: rateLimitRetriesRemaining)
        } catch {
            guard let delay = backoff.first else { throw error }
            try await Task.sleep(for: delay)
            try Task.checkCancellation()
            return try await sendMessage(
                text: text, chatID: chatID, replyParameters: replyParameters, backoff: backoff.dropFirst(),
                rateLimitRetriesRemaining: rateLimitRetriesRemaining)
        }
    }

    /// Shows the chat that something's being written, no more often than Telegram takes it.
    private func typing(in chat: Int64) async throws {
        let now = clock.now
        if let last = lastTyping[chat], now < last.advanced(by: delivery.minimumTypingActionInterval) { return }
        lastTyping[chat] = now
        var retries = delivery.maximumRateLimitRetries
        while true {
            do {
                return try await client.sendChatAction(chat, "typing")
            } catch let error as TelegramAPIError {
                guard case .rateLimited(let retryAfter) = error, retries > 0 else { throw error }
                retries -= 1
                try await Task.sleep(for: retryAfter ?? delivery.fallbackRateLimitDelay)
                try Task.checkCancellation()
            }
        }
    }

    private func draft(for answer: Answer) -> Int64 {
        if let draft = drafts[answer] { return draft }
        let draft = nextDraftID
        nextDraftID = nextDraftID == Int64.max ? 1 : nextDraftID + 1
        drafts[answer] = draft
        return draft
    }

    private func replyParameters(for answer: AnswerID, in chat: Int64) -> TelegramReplyParameters? {
        asked[Answer(chat: chat, id: answer)].map { TelegramReplyParameters(messageID: $0) }
    }

    /// `reaction` on the message `answer` answers, or its reaction taken off: a mark only, so one
    /// that isn't set changes nothing else.
    private func react(_ reaction: TelegramReaction?, to answer: AnswerID, in chat: Int64) async {
        guard let message = asked[Answer(chat: chat, id: answer)] else { return }
        do {
            try await client.setMessageReaction(chat, message, reaction)
        } catch {
            // A reaction is decoration: what it marks is still shown.
        }
    }
}
