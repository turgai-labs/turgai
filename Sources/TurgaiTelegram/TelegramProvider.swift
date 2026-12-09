public import Logging
import TurgaiEssentials
public import TurgaiIntegrations

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

public struct TelegramProviderConfiguration: Sendable {
    public let timeout: Int
    public let retryDelay: Duration
    public let delivery: TelegramDeliveryConfiguration

    public init(
        timeout: Int = 50, retryDelay: Duration = .seconds(1),
        delivery: TelegramDeliveryConfiguration = TelegramDeliveryConfiguration()
    ) {
        self.timeout = max(0, timeout)
        self.retryDelay = retryDelay
        self.delivery = delivery
    }
}

public enum TelegramProviderError: Error, Equatable, Sendable {
    case alreadyRunning
}

/// Telegram, as a chat platform something is integrated with: one bot, polling for what happens in
/// its chats and showing in them what it's given.
///
/// What it hears it hands over and waits for, then keeps its place past it: stopped in between, it's
/// given the same update again, and hands it over under the same ids, so whoever hears it knows it
/// for the same. What can't be handled is said in the chat once, and it goes on.
public actor TelegramProvider: IntegrationProvider {
    public typealias Hear = @Sendable (Heard) async throws -> Void

    private let client: TelegramAPIClient
    private let allowedChatIDs: Set<Int64>
    private let initialOffset: Int64?
    /// Keeps its place in Telegram's updates.
    private let checkpoint: @Sendable (Int64) async throws -> Void
    /// The names of the commands whoever it's integrated with knows: `/name` is one of them, and
    /// anything else is something said.
    private let commands: Set<String>
    private let configuration: TelegramProviderConfiguration
    private let logger: Logger
    private let shower: TelegramShower
    /// The bot itself, once Telegram has said: mentions and replies to it are to whoever answers.
    private var me: TelegramUser?
    /// Who each username is, in each chat, as people have written there since it started: a mention
    /// says only the username.
    private var usernames: [Int64: [String: Int64]] = [:]
    private var outputs: [Int64: TelegramChatOutput] = [:]
    /// Where an output made while it runs goes, to be run: none while it isn't running.
    private var starting: AsyncStream<TelegramChatOutput>.Continuation?

    public init(
        client: TelegramAPIClient,
        allowedChatIDs: Set<Int64> = [],
        initialOffset: Int64? = nil,
        commands: Set<String> = [],
        checkpoint: @escaping @Sendable (Int64) async throws -> Void,
        configuration: TelegramProviderConfiguration = TelegramProviderConfiguration(),
        logger: Logger = Logger(label: "turgai.telegram")
    ) {
        self.client = client
        self.allowedChatIDs = allowedChatIDs
        self.initialOffset = initialOffset
        self.commands = commands
        self.checkpoint = checkpoint
        self.configuration = configuration
        self.logger = logger
        self.shower = TelegramShower(client: client, delivery: configuration.delivery)
    }

    // MARK: Running

    /// Polls Telegram and serves its chats until its task is cancelled, or Telegram refuses its
    /// token.
    public func run(hearing hear: @escaping Hear) async throws {
        guard starting == nil else { throw TelegramProviderError.alreadyRunning }
        let (outputs, starting) = AsyncStream.makeStream(of: TelegramChatOutput.self)
        self.starting = starting
        defer {
            starting.finish()
            self.starting = nil
            self.outputs = [:]
        }
        do {
            try await withThrowingTaskGroup(of: Void.self) { work in
                work.addTask {
                    // Each chat's output is sent while the provider runs.
                    await withDiscardingTaskGroup { chats in
                        for await output in outputs { chats.addTask { await output.run() } }
                        chats.cancelAll()
                    }
                }
                work.addTask { try await self.poll(hearing: hear) }
                defer { work.cancelAll() }
                try await work.next()
            }
        } catch is CancellationError {
            return
        } catch let error as TelegramAPIError where error.isAuthenticationFailure {
            logger.error(
                "Telegram polling stopped: Telegram rejected the bot token (HTTP 401). Update the token and restart Turgai."
            )
        }
    }

    /// Asks Telegram for updates, and takes each as ``receive(_:hearing:)`` does: each taken one
    /// moves its place on.
    private func poll(hearing hear: @escaping Hear) async throws {
        var offset = initialOffset
        let updates = client.updates(
            startingAt: offset, timeout: configuration.timeout, retryDelay: configuration.retryDelay, logger: logger)
        logger.debug("Telegram polling started")
        for try await update in updates {
            try Task.checkCancellation()
            try await receive(update, hearing: hear)
            // Updates that weren't for anyone are passed too; otherwise they'd come again after
            // every restart.
            guard update.updateID < Int64.max else { continue }
            let next = update.updateID + 1
            if let offset, next <= offset { continue }
            try await checkpoint(next)
            offset = next
        }
    }

    /// Takes one update, as a webhook is given it: what it says happened is handed to `hear`, and
    /// waited for. What `hear` throws is said in the chat, once; stopped meanwhile, it throws, and
    /// the update isn't passed.
    public func receive(_ update: TelegramUpdate, hearing hear: Hear) async throws {
        let chat = update.message?.chat.id ?? update.callbackQuery?.message?.chat.id
        guard let chat, allowedChatIDs.isEmpty || allowedChatIDs.contains(chat) else { return }
        if let tapped = update.callbackQuery {
            // Answered, so its button stops spinning: one that isn't spins until Telegram gives up.
            do {
                try await client.answerCallbackQuery(tapped.id)
            } catch {
                logger.warning("A button press wasn't answered", metadata: ["error": "\(error)"])
            }
        }
        // Who it is, to know what's said to it: asked again with the next update until it's known.
        if me == nil {
            do {
                me = try await client.me()
            } catch {
                logger.warning("The bot doesn't know who it is yet", metadata: ["error": "\(error)"])
            }
        }
        // Who's called what here, from whoever writes and whoever is replied to.
        for user in [update.message?.from, update.message?.replyToMessage?.from].compactMap({ $0 }) {
            if let username = user.username, !user.isBot { usernames[chat, default: [:]][username.lowercased()] = user.id }
        }
        guard let heard = Self.heard(for: update, bot: me, usernames: usernames[chat] ?? [:], commands: commands)
        else { return }

        var answer: AnswerID?
        if case .message(let message) = heard, let source = update.message {
            answer = message.answer
            do {
                try await shower.asked(
                    message.answer, by: source.messageID, in: chat, showingDrafts: source.chat.type == "private")
            } catch {
                logger.warning("A message wasn't marked as seen", metadata: ["error": "\(error)"])
            }
        }
        do {
            try await hear(heard)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            logger.warning("What was heard in a chat failed", metadata: ["chat": "\(chat)", "error": "\(error)"])
            _ = await show(.failed(answer, text: String(describing: error)), in: ChatID(rawValue: String(chat)))
        }
    }

    // MARK: Showing

    /// `showing`, shown in `chat`: once it's sent, when it must arrive. A chat it isn't allowed in
    /// isn't one of its; while it isn't running, nothing gets there.
    public func show(_ showing: Showing, in chat: ChatID) async -> Shown {
        guard let id = Int64(chat.rawValue), allowedChatIDs.isEmpty || allowedChatIDs.contains(id) else {
            return .noSuchChat
        }
        guard let starting else { return .missed }
        let output: TelegramChatOutput
        if let existing = outputs[id] {
            output = existing
        } else {
            output = TelegramChatOutput(chat: id, shower: shower, configuration: configuration.delivery, logger: logger)
            outputs[id] = output
            starting.yield(output)
        }
        return await output.show(showing)
    }

    /// The file `attachment` of one of its chats.
    public nonisolated func fetch(_ attachment: String) async throws -> ChatFile {
        let file = try await client.downloadFile(attachment)
        return ChatFile(body: file.body, contentType: file.contentType)
    }

    // MARK: What an update says happened

    /// The answer to the message `message` of the chat `chat`, as what's shown of it names it: made
    /// of the two, so the same message is always answered under the same.
    public static func answer(toMessage message: Int64, in chat: Int64) -> AnswerID {
        var bytes: [UInt8] = []
        withUnsafeBytes(of: chat.bigEndian) { bytes.append(contentsOf: $0) }
        withUnsafeBytes(of: message.bigEndian) { bytes.append(contentsOf: $0) }
        return AnswerID(
            rawValue: UUID(
                uuid: (
                    bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8],
                    bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
                )))
    }

    /// Who `message` is said to, as its mentions and the message it replies to say: no one in
    /// particular when it's to `bot`, or names no one; the people it names otherwise. A username it
    /// can't tell is no one in particular.
    static func addressees(of message: TelegramMessage, bot: TelegramUser?, usernames: [String: Int64])
        -> ChatMessage.Addressees
    {
        var toBot = false
        var people: Set<Int64> = []
        /// `user`, as one the message is said to: before the bot knows itself, any bot is taken
        /// to be it.
        func said(to user: TelegramUser) {
            if user.id == bot?.id || (bot == nil && user.isBot) {
                toBot = true
            } else if !user.isBot {
                people.insert(user.id)
            }
        }
        if let replied = message.replyToMessage?.from { said(to: replied) }
        let written = Array((message.text ?? message.caption ?? "").utf16)
        for entity in (message.text != nil ? message.entities : message.captionEntities) ?? [] {
            switch entity.type {
            case "text_mention":
                if let user = entity.user { said(to: user) }
            case "mention":
                guard entity.offset >= 0, entity.length > 1, entity.offset + entity.length <= written.count else {
                    continue
                }
                let name = String(
                    decoding: written[(entity.offset + 1)..<(entity.offset + entity.length)], as: UTF16.self
                )
                .lowercased()
                if name == bot?.username?.lowercased() {
                    toBot = true
                } else if let id = usernames[name] {
                    people.insert(id)
                }
            default:
                continue
            }
        }
        guard !toBot, !people.isEmpty else { return .anyone }
        return .users(people.sorted().map { ChatUser(id: String($0), displayName: nil, handle: nil) })
    }

    /// What `update` says happened in its chat: something said, a command of `commands` given, or
    /// an access request answered by its button. None for an update with nothing in it.
    public static func heard(
        for update: TelegramUpdate, bot: TelegramUser? = nil, usernames: [String: Int64] = [:],
        commands: Set<String> = []
    ) -> Heard? {
        let tapped = update.callbackQuery
        guard let message = update.message ?? tapped?.message, let sender = tapped?.from ?? message.from else {
            return nil
        }
        let attachments = tapped == nil ? Self.attachments(of: message) : []
        let text = tapped?.data ?? message.text ?? message.caption ?? ""
        guard !text.trimmed().isEmpty || !attachments.isEmpty else { return nil }

        let chat = ChatID(rawValue: String(message.chat.id))
        let name = [sender.firstName, sender.lastName]
            .compactMap { value in
                let trimmed = value?.trimmed()
                return trimmed?.isEmpty == false ? trimmed : nil
            }
            .joined(separator: " ")
        let by = ChatUser(id: String(sender.id), displayName: name.isEmpty ? nil : name, handle: sender.username)
        if let data = tapped?.data, let answer = TelegramAnswerButton.answer(in: data) {
            return .answered(answer.id, answer.answer, in: chat, by: by)
        }
        if let command = Self.command(in: text), commands.contains(command) {
            return .command(name: command, argument: Self.argument(in: text), in: chat, by: by)
        }
        return .message(
            ChatMessage(
                id: ChatMessageID(rawValue: String(message.messageID)), chat: chat, by: by, text: text,
                attachments: attachments, at: Date(timeIntervalSince1970: TimeInterval(message.date)),
                to: tapped == nil ? addressees(of: message, bot: bot, usernames: usernames) : .anyone,
                // What a button says is said anew each time it's tapped.
                answer: tapped == nil ? answer(toMessage: message.messageID, in: message.chat.id) : AnswerID()))
    }

    private static func attachments(of message: TelegramMessage) -> [ChatAttachment] {
        var attachments: [ChatAttachment] = []
        if let photo = message.photo?.max(by: { Int64($0.width) * Int64($0.height) < Int64($1.width) * Int64($1.height) }) {
            attachments.append(ChatAttachment(id: photo.fileID, kind: .image, filename: nil, mimeType: "image/jpeg"))
        }
        if let document = message.document {
            attachments.append(
                ChatAttachment(
                    id: document.fileID, kind: document.mimeType?.hasPrefix("image/") == true ? .image : .file,
                    filename: document.filename, mimeType: document.mimeType))
        }
        return attachments
    }

    /// The command `text` starts with, by its name: `/name`, or `/name@bot`.
    private static func command(in text: String) -> String? {
        guard let first = text.trimmed().split(whereSeparator: \.isWhitespace).first, first.first == "/" else {
            return nil
        }
        return (first.dropFirst().split(separator: "@", maxSplits: 1).first ?? "").lowercased()
    }

    private static func argument(in text: String) -> String? {
        let parts = text.trimmed().split(whereSeparator: \.isWhitespace)
        guard parts.count >= 2 else { return nil }
        let value = parts[1].trimmed()
        return value.isEmpty ? nil : String(value)
    }
}
