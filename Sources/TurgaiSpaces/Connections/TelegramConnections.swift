import AsyncAlgorithms
import DistributedCluster
import Hail
import Logging
import ServiceLifecycle
import TurgaiConversations
import TurgaiMemory
import TurgaiPeople
import TurgaiTelegram

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Pure delivery policy for one Telegram connection.
///
/// The input stream is intentionally bounded by the bridge. This reducer
/// keeps the replaceable preview as a value, while reliable events stay in a
/// FIFO queue until their transport effect completes.
enum TelegramDelivery {

    enum Input: Sendable {
        case preview(Preview)
        case terminal(OutboundDelivery)
        case required(OutboundDelivery)
    }

    struct Preview: Sendable {
        let event: OutboundEvent
        let turnID: TelegramRoundID
    }

    struct State: Sendable {
        enum PreviewStatus: Sendable {
            case idle
            case sending(Preview)
            case waiting(Preview, until: ContinuousClock.Instant)

            var isSending: Bool {
                if case .sending = self { return true }
                return false
            }

            var isIdle: Bool {
                if case .idle = self { return true }
                return false
            }

            var turnID: TelegramRoundID? {
                switch self {
                case .idle:
                    nil
                case .sending(let preview), .waiting(let preview, _):
                    preview.turnID
                }
            }
        }

        var pendingPreview: Preview? = nil
        var pendingReliable: [OutboundDelivery] = []
        var previewStatus: PreviewStatus = .idle
        var reliableInFlight: OutboundDelivery?
        var nextPreviewAt: ContinuousClock.Instant?
        var rateLimitRetries = 0
        var terminalizedTurns: Set<TelegramRoundID> = []
        var inputFinished = false

        var isQuiescent: Bool {
            pendingPreview == nil
                && pendingReliable.isEmpty
                && previewStatus.isIdle
                && reliableInFlight == nil
        }

        var isFinished: Bool {
            inputFinished && isQuiescent
        }
    }

    enum Action: Sendable {
        case previewReceived(Preview, at: ContinuousClock.Instant)
        case terminalReceived(
            OutboundDelivery,
            turnID: TelegramRoundID?,
            at: ContinuousClock.Instant
        )
        case requiredReceived(OutboundDelivery, at: ContinuousClock.Instant)
        case previewSent(at: ContinuousClock.Instant)
        case previewRateLimited(until: ContinuousClock.Instant, at: ContinuousClock.Instant)
        case previewFailed(at: ContinuousClock.Instant)
        case reliableSent(at: ContinuousClock.Instant)
        case reliableFailed(at: ContinuousClock.Instant)
        case waitFinished(at: ContinuousClock.Instant)
        case inputFinished(at: ContinuousClock.Instant)
    }

    enum Effect: Sendable {
        case none
        case sendPreview(Preview)
        case sendReliable(OutboundDelivery)
        case wait(until: ContinuousClock.Instant)
    }

    static func reduce(
        _ state: inout State,
        _ action: Action,
        configuration: TelegramDeliveryConfiguration
    ) -> Effect {
        switch action {
        case .previewReceived(let preview, let at):
            guard !state.terminalizedTurns.contains(preview.turnID) else {
                return .none
            }
            state.pendingPreview = preview
            return startNext(&state, now: at, configuration: configuration)

        case .terminalReceived(let delivery, let turnID, let at):
            if let turnID {
                if state.pendingPreview?.turnID == turnID {
                    state.pendingPreview = nil
                }
                if state.previewStatus.turnID == turnID {
                    state.terminalizedTurns.insert(turnID)
                }
            }
            state.pendingReliable.append(delivery)
            return startNext(&state, now: at, configuration: configuration)

        case .requiredReceived(let delivery, let at):
            state.pendingReliable.append(delivery)
            return startNext(&state, now: at, configuration: configuration)

        case .previewSent(let at):
            guard case .sending(let preview) = state.previewStatus else {
                return .none
            }
            state.previewStatus = .idle
            state.terminalizedTurns.remove(preview.turnID)
            state.rateLimitRetries = 0
            state.nextPreviewAt = at.advanced(
                by: configuration.minimumDraftInterval
            )
            return startNext(&state, now: at, configuration: configuration)

        case .previewRateLimited(let until, let at):
            guard case .sending(let preview) = state.previewStatus else {
                return .none
            }

            switch state.nextPreviewAt {
            case let current? where current < until:
                state.nextPreviewAt = until
            case nil:
                state.nextPreviewAt = until
            default:
                break
            }

            if state.terminalizedTurns.contains(preview.turnID) {
                state.previewStatus = .idle
                state.terminalizedTurns.remove(preview.turnID)
                state.rateLimitRetries = 0
                return startNext(&state, now: at, configuration: configuration)
            }

            if state.rateLimitRetries >= configuration.maximumRateLimitRetries {
                state.previewStatus = .idle
                state.rateLimitRetries = 0
                return startNext(&state, now: at, configuration: configuration)
            }

            if state.pendingPreview == nil {
                state.pendingPreview = preview
            }
            state.rateLimitRetries += 1
            state.previewStatus = .waiting(preview, until: until)
            return .wait(until: until)

        case .previewFailed(let at):
            guard case .sending(let preview) = state.previewStatus else {
                return .none
            }
            state.previewStatus = .idle
            state.terminalizedTurns.remove(preview.turnID)
            state.rateLimitRetries = 0
            return startNext(&state, now: at, configuration: configuration)

        case .reliableSent(let at), .reliableFailed(let at):
            state.reliableInFlight = nil
            return startNext(&state, now: at, configuration: configuration)

        case .waitFinished(let at):
            guard case .waiting(let preview, _) = state.previewStatus else {
                return .none
            }
            state.previewStatus = .idle
            if state.terminalizedTurns.remove(preview.turnID) != nil {
                state.rateLimitRetries = 0
                if state.pendingPreview?.turnID == preview.turnID {
                    state.pendingPreview = nil
                }
            }
            return startNext(&state, now: at, configuration: configuration)

        case .inputFinished(let at):
            state.inputFinished = true
            return startNext(&state, now: at, configuration: configuration)
        }
    }

    private static func startNext(
        _ state: inout State,
        now: ContinuousClock.Instant,
        configuration: TelegramDeliveryConfiguration
    ) -> Effect {
        if state.reliableInFlight == nil,
            !state.pendingReliable.isEmpty,
            !state.previewStatus.isSending
        {
            let delivery = state.pendingReliable.removeFirst()
            state.reliableInFlight = delivery
            return .sendReliable(delivery)
        }

        guard state.reliableInFlight == nil,
            state.previewStatus.isIdle,
            let preview = state.pendingPreview
        else {
            return .none
        }

        guard !state.terminalizedTurns.contains(preview.turnID) else {
            state.pendingPreview = nil
            return .none
        }

        if let nextPreviewAt = state.nextPreviewAt, now < nextPreviewAt {
            state.previewStatus = .waiting(preview, until: nextPreviewAt)
            return .wait(until: nextPreviewAt)
        }

        state.pendingPreview = nil
        state.previewStatus = .sending(preview)
        return .sendPreview(preview)
    }

    static func turnID(of event: OutboundEvent) -> TelegramRoundID? {
        round(of: event).map(TelegramRoundID.init)
    }

    /// The conversation's round `event` is of, if it's of one.
    private static func round(of event: OutboundEvent) -> RoundID? {
        switch event {
        case .said(_, let turnID):
            turnID
        case .reply(let reply):
            switch reply {
            case .started(_, let turnID),
                .phase(_, let turnID, _),
                .status(_, let turnID, _),
                .step(_, let turnID, _),
                .partial(_, let turnID, _),
                .keepAlive(_, let turnID, _),
                .finished(_, let turnID, _, _),
                .completed(_, let turnID):
                turnID
            case .failed(_, let turnID, _):
                turnID
            }
        case .notice(_, let turnID, _):
            turnID
        case .noticeWithActions(_, let turnID, _, _):
            turnID
        case .reset, .asked, .answered, .noted, .unnoted, .stopped, .left, .deleted, .posted:
            nil
        }
    }
}

/// A space's Telegram connection: its bot, polling from where it read last, each chat a session
/// into the space.
public enum TelegramConnections {
    /// Runs `connection`, one of `space`'s, with `access`, until it's cancelled: why it stopped
    /// when it stops by itself.
    public static func run(
        _ connection: Connection, access: TelegramAccess, of space: SpaceID, on system: ClusterSystem,
        following run: ConnectionRun, serving: @escaping @Sendable (ConnectionRun.Serving?) async -> Void
    )
        async -> ConnectionStopped
    {
        let logger = system.log
        do {
            guard let runtime = system.installedTurgaiChannelRuntime else {
                return ConnectionStopped("This node runs no connections.")
            }
            let dependencies = try await runtime.dependencies()
            guard let token = try await dependencies.secrets.token(for: connection.id.rawValue) else {
                return ConnectionStopped("It has no bot token.")
            }
            let cursor = try await TelegramCursor.identified(by: connection.id, of: space, on: system)
            // Its chats that were talked in before, so what they do by themselves reaches them.
            let persisted = try await cursor.chats()
                .filter { Int64($0.externalAddress.rawValue).map(access.lets) ?? false }
            let running = ChannelBot(
                client: try TelegramAPIClient.live(token: token),
                allowedChatIDs: Set(access.chatIDs),
                initialOffset: try await cursor.offset().next,
                checkpointOffset: { try await cursor.advance(to: $0) },
                talkedIn: { try await cursor.talked(in: $0) },
                into: space,
                following: run,
                channel: connection.channel,
                actorSystem: system,
                linking: dependencies.linking,
                serving: serving,
                logger: logger,
                persistedConversationIDs: persisted
            )
            try await running.run()
            return ConnectionStopped("Its bot stopped.")
        } catch is CancellationError {
            return ConnectionStopped("It was stopped.")
        } catch {
            logger.warning("A Telegram connection stopped", metadata: ["error": "\(error)"])
            return ConnectionStopped(String(describing: error))
        }
    }
}

/// A connection's bot, joined to its space: its ``TelegramBot`` polls and makes one logical
/// Telegram connection per chat. What's done in a chat reaches its conversation through whoever
/// did it; what happens in the conversation, which the connection follows, is sent to the chat.
private actor ChannelBot {
    private let bot: TelegramBot
    private let client: TelegramAPIClient
    private let actorSystem: ClusterSystem
    /// The space its chats' conversations are in.
    private let space: SpaceID
    /// Its connection's run, wherever and whenever it runs: what follows its chats' conversations.
    private let run: ConnectionRun
    /// What goes out to each of its chats, while the chat runs.
    private var outputs: [ConversationID: ChatOutput] = [:]
    /// Its chats' conversations it follows since it started.
    private var joined: Set<ConversationID> = []
    /// Who's the same human as whom, which `/link` says.
    private let linking: PersonLinking
    /// The channel this bot's chats are in: its connection's.
    private let conversationChannel: ChannelID
    /// Tells its connection's run how its platform is reached, while it runs.
    private let serving: @Sendable (ConnectionRun.Serving?) async -> Void
    private let logger: Logger
    private let deliveryConfiguration: TelegramDeliveryConfiguration
    private let persistedConversationIDs: [ConversationID]
    /// Keeps that one of its chats was talked in.
    private let talkedIn: @Sendable (ConversationID) async throws -> Void

    init(
        client: TelegramAPIClient,
        allowedChatIDs: Set<Int64>,
        initialOffset: Int64?,
        checkpointOffset: @escaping @Sendable (Int64) async throws -> Void,
        talkedIn: @escaping @Sendable (ConversationID) async throws -> Void,
        into space: SpaceID,
        following run: ConnectionRun,
        channel conversationChannel: ChannelID,
        actorSystem: ClusterSystem,
        linking: PersonLinking,
        serving: @escaping @Sendable (ConnectionRun.Serving?) async -> Void,
        logger: Logger,
        delivery: TelegramDeliveryConfiguration = TelegramDeliveryConfiguration(),
        persistedConversationIDs: [ConversationID] = [],
        callbackHandler: @escaping TelegramBot.CallbackHandler = { _ in false }
    ) {
        self.bot = TelegramBot(
            client: client,
            into: space,
            conversationChannel: conversationChannel,
            allowedChatIDs: allowedChatIDs,
            initialOffset: initialOffset,
            checkpointOffset: checkpointOffset,
            configuration: TelegramBotConfiguration(delivery: delivery),
            logger: logger,
            callbackHandler: callbackHandler
        )
        self.client = client
        self.actorSystem = actorSystem
        self.space = space
        self.run = run
        self.linking = linking
        self.conversationChannel = conversationChannel
        self.serving = serving
        self.logger = logger
        self.deliveryConfiguration = delivery
        self.persistedConversationIDs = persistedConversationIDs
        self.talkedIn = talkedIn
    }

    public func run() async throws {
        // Its chats talked in before take what goes out to them from the start.
        for conversationID in persistedConversationIDs { _ = output(for: conversationID) }
        // Its chats' attachments are got through it while it runs, and what happens in their
        // conversations is shown in them.
        let client = client
        await serving(
            ConnectionRun.Serving(
                fetch: { attachment in
                    let file = try await client.downloadFile(attachment.rawValue)
                    return ToolData(body: file.body, contentType: file.contentType)
                },
                show: { event, conversationID in await self.show(event, in: conversationID) }))

        let telegramConnections = try await bot.connections()

        do {
            try await withTaskCancellationOrGracefulShutdownHandler(
                operation: {
                    try await withThrowingTaskGroup(of: Void.self) { group in
                        group.addTask {
                            try await self.bot.run()
                        }
                        group.addTask {
                            await self.consume(telegramConnections)
                        }
                        group.addTask {
                            await self.connectPersistedConversations()
                        }

                        defer { group.cancelAll() }
                        try await group.next()
                        try await group.waitForAll()
                    }
                },
                onCancelOrGracefulShutdown: {
                    Task {
                        await self.stop()
                    }
                }
            )
        } catch {
            await serving(nil)
            throw error
        }
        await serving(nil)
    }

    private func consume(
        _ telegramConnections: AsyncStream<TelegramConnection>
    ) async {
        await withDiscardingTaskGroup { group in
            for await connection in telegramConnections {
                group.addTask {
                    await self.bridge(connection)
                }
            }
            group.cancelAll()
        }
    }

    private func bridge(_ connection: TelegramConnection) async {
        let connectionID = connection.id
        // One of its chats from now on, which a restart connects again.
        do {
            try await talkedIn(connection.conversationID)
        } catch {
            logger.warning(
                "A chat wasn't kept among the connection's",
                metadata: ["conversation": "\(connection.conversationID.stableKey)", "error": "\(error)"])
        }
        let chat = output(for: connection.conversationID)
        // Its conversation shows in it: followed by the connection, from the chat's start.
        do {
            try await join(
                try await Space.identified(by: space, on: actorSystem).chat(connection.conversationID),
                for: connection.conversationID)
        } catch {
            logger.warning(
                "A chat's conversation isn't followed",
                metadata: ["conversation": "\(connection.conversationID.stableKey)", "error": "\(error)"])
        }
        // What's done in the chat, handled while the chat runs: what goes out to it ends as it does.
        async let ran: Void = handleInput(of: connection, ending: chat)
        let output = chat.stream

        let (deliveryStream, deliveryContinuation) =
            AsyncStream<TelegramDelivery.Input>.makeStream(
                bufferingPolicy: .bufferingNewest(1)
            )

        await withDiscardingTaskGroup { group in
            group.addTask { [connection, deliveryStream, logger, deliveryConfiguration] in
                await Self.consumeDeliveries(
                    from: deliveryStream,
                    connection: connection,
                    connectionID: connectionID,
                    logger: logger,
                    configuration: deliveryConfiguration
                )
            }

            for await delivery in output {
                guard !Task.isCancelled else {
                    await delivery.failed("The Telegram connection was cancelled.")
                    break
                }

                switch delivery.event {
                case .reply(.partial):
                    guard let turnID = TelegramDelivery.turnID(of: delivery.event) else {
                        await delivery.failed("The Telegram preview has no turn ID.")
                        continue
                    }
                    let input = TelegramDelivery.Input.preview(
                        TelegramDelivery.Preview(
                            event: delivery.event,
                            turnID: turnID
                        )
                    )
                    switch deliveryContinuation.yield(input) {
                    case .enqueued:
                        await delivery.delivered()
                    case .dropped(let replaced):
                        await delivery.delivered()
                        await Self.failIfReliable(
                            replaced,
                            message: "The Telegram delivery was superseded."
                        )
                    case .terminated:
                        await delivery.failed("The Telegram delivery stream was closed.")
                    @unknown default:
                        await delivery.failed("The Telegram delivery stream was closed.")
                    }

                case .reply(.finished), .reply(.completed), .reply(.failed):
                    await Self.enqueueReliable(
                        .terminal(delivery),
                        continuation: deliveryContinuation
                    )

                default:
                    await Self.enqueueReliable(
                        .required(delivery),
                        continuation: deliveryContinuation
                    )
                }
            }

            deliveryContinuation.finish()
            if Task.isCancelled {
                group.cancelAll()
            }
        }

        await ran
        outputs[connection.conversationID] = nil
        await bot.remove(connectionID: connectionID)
    }

    private static func consumeDeliveries(
        from stream: AsyncStream<TelegramDelivery.Input>,
        connection: TelegramConnection,
        connectionID: String,
        logger: Logger,
        configuration: TelegramDeliveryConfiguration
    ) async {
        let actions = AsyncChannel<TelegramDelivery.Action>()
        let clock = ContinuousClock()

        await withDiscardingTaskGroup { group in
            group.addTask {
                for await input in stream {
                    let now = clock.now
                    switch input {
                    case .preview(let preview):
                        await actions.send(.previewReceived(preview, at: now))

                    case .terminal(let delivery):
                        await actions.send(
                            .terminalReceived(
                                delivery,
                                turnID: TelegramDelivery.turnID(of: delivery.event),
                                at: now
                            )
                        )

                    case .required(let delivery):
                        await actions.send(.requiredReceived(delivery, at: now))
                    }
                }
                await actions.send(.inputFinished(at: clock.now))
            }

            var state = TelegramDelivery.State()

            for await action in actions {
                let effect = TelegramDelivery.reduce(
                    &state,
                    action,
                    configuration: configuration
                )
                switch effect {
                case .none:
                    break

                case .sendPreview, .sendReliable, .wait:
                    group.addTask {
                        await Self.interpret(
                            effect,
                            connection: connection,
                            connectionID: connectionID,
                            logger: logger,
                            configuration: configuration,
                            clock: clock,
                            actions: actions
                        )
                    }
                }

                if state.isFinished {
                    actions.finish()
                }
            }

            group.cancelAll()
        }
    }

    private static func interpret(
        _ effect: TelegramDelivery.Effect,
        connection: TelegramConnection,
        connectionID: String,
        logger: Logger,
        configuration: TelegramDeliveryConfiguration,
        clock: ContinuousClock,
        actions: AsyncChannel<TelegramDelivery.Action>
    ) async {
        do {
            switch effect {
            case .none:
                return

            case .sendPreview(let preview):
                try await connection.send(preview.event)
                await actions.send(.previewSent(at: clock.now))

            case .sendReliable(let delivery):
                try await connection.send(delivery.event)
                await delivery.delivered()
                await actions.send(.reliableSent(at: clock.now))

            case .wait(let until):
                try await clock.sleep(until: until)
                await actions.send(.waitFinished(at: clock.now))
            }
        } catch is CancellationError {
            switch effect {
            case .sendPreview:
                await actions.send(.previewFailed(at: clock.now))
            case .sendReliable(let delivery):
                await delivery.failed("The Telegram delivery was cancelled.")
                await actions.send(.reliableFailed(at: clock.now))
            case .wait, .none:
                break
            }
        } catch let error as TelegramAPIError {
            switch effect {
            case .sendPreview:
                if case .rateLimited(let retryAfter) = error {
                    let now = clock.now
                    let delay = retryAfter ?? configuration.fallbackRateLimitDelay
                    logger.warning(
                        "Telegram preview rate limited on connection \(connectionID); retrying in \(delay)"
                    )
                    await actions.send(
                        .previewRateLimited(
                            until: now.advanced(by: delay),
                            at: now
                        )
                    )
                } else {
                    await actions.send(.previewFailed(at: clock.now))
                    logger.warning(
                        "Telegram preview delivery failed on connection \(connectionID): \(error)"
                    )
                }

            case .sendReliable(let delivery):
                await delivery.failed(String(describing: error))
                await actions.send(.reliableFailed(at: clock.now))
                logger.warning(
                    "Telegram delivery failed on connection \(connectionID): \(error)"
                )

            case .wait, .none:
                break
            }
        } catch {
            switch effect {
            case .sendPreview:
                await actions.send(.previewFailed(at: clock.now))
                logger.warning(
                    "Telegram preview delivery failed on connection \(connectionID): \(error)"
                )

            case .sendReliable(let delivery):
                await delivery.failed(String(describing: error))
                await actions.send(.reliableFailed(at: clock.now))
                logger.warning(
                    "Telegram delivery failed on connection \(connectionID): \(error)"
                )

            case .wait, .none:
                break
            }
        }
    }

    private static func enqueueReliable(
        _ input: TelegramDelivery.Input,
        continuation: AsyncStream<TelegramDelivery.Input>.Continuation
    ) async {
        let delivery: OutboundDelivery
        switch input {
        case .preview:
            return
        case .terminal(let value), .required(let value):
            delivery = value
        }

        switch continuation.yield(input) {
        case .enqueued:
            try? await delivery.wait()
        case .dropped(let replaced):
            await failIfReliable(
                replaced,
                message: "The reliable Telegram delivery was superseded."
            )
            try? await delivery.wait()
        case .terminated:
            await delivery.failed("The Telegram delivery stream was closed.")
        @unknown default:
            await delivery.failed("The Telegram delivery stream was closed.")
        }
    }

    private static func failIfReliable(
        _ input: TelegramDelivery.Input,
        message: String
    ) async {
        switch input {
        case .preview:
            break
        case .terminal(let delivery), .required(let delivery):
            await delivery.failed(message)
        }
    }

    private func stop() async {
        await bot.stop()
    }

    private func connectPersistedConversations() async {
        guard !persistedConversationIDs.isEmpty else { return }

        logger.info(
            "Connecting persisted conversations",
            metadata: ["count": .string(String(persistedConversationIDs.count))]
        )

        for conversationID in persistedConversationIDs {
            let connected = await bot.connect(
                conversationID: conversationID
            )
            if !connected {
                logger.warning(
                    "Could not connect persisted conversation",
                    metadata: [
                        "conversationID": .string(conversationID.stableKey)
                    ]
                )
            }
        }
    }
}

/// What goes out to one of a connection's chats: its delivery pipeline reads it while the chat
/// runs, and what must arrive is waited for until it's sent.
private struct ChatOutput {
    let stream: AsyncStream<OutboundDelivery>
    let continuation: AsyncStream<OutboundDelivery>.Continuation
    let inFlight = OutboundDeliveryRegistry()
}

/// What's done in a chat with nothing to do with its conversation's turns: each asked by someone
/// writing in it, and answered to the chat alone.
private enum ChatCommand {
    case context
    case diagnose
    case reminders
    case tasks
    case pauseTask(String)
    case unpauseTask(String)
    case cancelTask(String)
    case cancelReminder(String)
    case objects
    case object(String)
}

extension ChannelBot {
    /// What goes out to its chat `conversationID`, made the first time it's needed.
    fileprivate func output(for conversationID: ConversationID) -> ChatOutput {
        if let output = outputs[conversationID] { return output }
        let (stream, continuation) = AsyncStream<OutboundDelivery>.makeStream()
        let output = ChatOutput(stream: stream, continuation: continuation)
        outputs[conversationID] = output
        return output
    }

    /// `event`, of its chat `conversationID`'s conversation, shown in the chat: taken once it's
    /// sent, when it must arrive, or once it's on its way. A chat it doesn't run isn't one of its.
    func show(_ event: OutboundEvent, in conversationID: ConversationID) async -> Told {
        guard let output = outputs[conversationID] else { return .unfollowed }
        let delivery = OutboundDelivery(event: event)
        guard event.mustArrive else {
            output.continuation.yield(delivery)
            return .taken
        }
        await output.inFlight.insert(delivery)
        defer { Task { await output.inFlight.remove(delivery) } }
        output.continuation.yield(delivery)
        do {
            try await delivery.wait()
            return .taken
        } catch {
            logger.info(
                "Not sent to its chat", metadata: ["conversation": "\(conversationID.stableKey)", "error": "\(error)"])
            return .missed
        }
    }

    /// `conversation`, its chat `conversationID`'s, followed from now on by its connection: once
    /// since it started.
    fileprivate func join(_ conversation: Conversation, for conversationID: ConversationID) async throws {
        guard !joined.contains(conversationID) else { return }
        try await conversation.receive(Following.join, from: run)
        joined.insert(conversationID)
    }

    /// What's done in `connection`'s chat, handled until the chat ends: then `chat`'s output ends,
    /// and what was still going out to it isn't sent.
    fileprivate func handleInput(of connection: TelegramConnection, ending chat: ChatOutput) async {
        for await delivery in connection.inbound {
            if Task.isCancelled {
                await delivery.receipt.cancel()
                break
            }
            if await handle(delivery.input) {
                await delivery.receipt.acknowledge()
            } else {
                await delivery.receipt.reject()
            }
        }
        chat.continuation.finish()
        await chat.inFlight.failAll()
    }

    /// `input`, done in one of its chats: whether it's taken. What goes wrong is shown in the chat.
    private func handle(_ input: ConversationInput) async -> Bool {
        switch input {
        case .connectChat:
            // Its conversation is followed as the chat starts.
            return true
        case .message(let message, let turnID):
            do {
                let space = try await Space.identified(by: space, on: actorSystem)
                let writer = try TurgaiPeople.UserID(message.person)
                let conversation = try await space.chat(message.conversationID, writtenBy: writer)
                try await join(conversation, for: message.conversationID)
                // Whoever the platform says it's said to is in it too.
                for case .person(let person) in message.to {
                    try await space.admitToChat(try TurgaiPeople.UserID(person), in: message.conversationID)
                }
                guard let through = run.id.virtualActorID else { throw ConversationActorError.notLasting }
                try await User.identified(by: writer, on: actorSystem).send(
                    .message(
                        Said(
                            id: message.id, channelMessageID: message.channelMessageID, author: message.author,
                            text: message.text, attachments: message.attachments, at: message.receivedAt,
                            to: message.to, through: through)),
                    to: conversation)
                return true
            } catch {
                logger.warning(
                    "A message didn't reach its conversation",
                    metadata: ["conversation": "\(message.conversationID.stableKey)", "error": "\(error)"])
                await failed(error, turnID: turnID, in: message.conversationID)
                return false
            }
        case .reset(let conversationID, let person):
            do {
                let space = try await Space.identified(by: space, on: actorSystem)
                try await join(try await space.chat(conversationID, writtenBy: person), for: conversationID)
                try await space.reset(conversationID, by: person)
                return true
            } catch {
                await failed(error, in: conversationID)
                return false
            }
        case .stop(let conversationID, let person):
            do {
                try await Space.identified(by: space, on: actorSystem).stop(conversationID, by: person)
                return true
            } catch {
                await failed(error, in: conversationID)
                return false
            }
        case .answer(_, let id, let answer, let person):
            // Its space decides whose answer counts.
            do {
                try await Space.identified(by: space, on: actorSystem).answer(id, answer, by: person)
                return true
            } catch {
                logger.info("An answer wasn't taken", metadata: ["request": "\(id.rawValue)", "error": "\(error)"])
                return false
            }
        case .memory(let conversationID, _, let person):
            return await memory(nil, of: person, shownIn: conversationID)
        case .forget(let conversationID, _, let person):
            return await memory(.forgetEverything, of: person, shownIn: conversationID)
        case .context(let conversationID, _, let person):
            return await command(.context, in: conversationID, by: person)
        case .diagnose(let conversationID, _, let person):
            return await command(.diagnose, in: conversationID, by: person)
        case .command(let command):
            switch command {
            case .link(let ask, let conversationID, _, let person):
                return await link(ask, by: person, in: conversationID)
            case .reminders(let conversationID, _, let person):
                return await self.command(.reminders, in: conversationID, by: person)
            case .tasks(let conversationID, _, let person):
                return await self.command(.tasks, in: conversationID, by: person)
            case .pauseTask(let id, let conversationID, _, let person):
                return await self.command(.pauseTask(id), in: conversationID, by: person)
            case .unpauseTask(let id, let conversationID, _, let person):
                return await self.command(.unpauseTask(id), in: conversationID, by: person)
            case .cancelTask(let id, let conversationID, _, let person):
                return await self.command(.cancelTask(id), in: conversationID, by: person)
            case .cancelReminder(let id, let conversationID, _, let person):
                return await self.command(.cancelReminder(id), in: conversationID, by: person)
            case .objects(let conversationID, _, let person):
                return await self.command(.objects, in: conversationID, by: person)
            case .object(let id, let conversationID, _, let person):
                return await self.command(.object(id), in: conversationID, by: person)
            case .forgetFact(let id, let conversationID, _, let person):
                guard let fact = UUID(uuidString: id) else {
                    await failed(NotAFact(written: id), in: conversationID)
                    return false
                }
                return await memory(.forget(MemoryFactID(rawValue: fact)), of: person, shownIn: conversationID)
            case .memoryOn(let conversationID, _, let person):
                return await memory(.remember(.on), of: person, shownIn: conversationID)
            case .memoryOff(let conversationID, _, let person):
                return await memory(.remember(.off), of: person, shownIn: conversationID)
            }
        }
    }

    /// `command`, asked in its chat `conversationID` by `person`, who's one of its people from then
    /// on: answered in the chat alone.
    private func command(_ command: ChatCommand, in conversationID: ConversationID, by person: TurgaiPeople.UserID)
        async -> Bool
    {
        do {
            let space = try await Space.identified(by: space, on: actorSystem)
            try await join(try await space.chat(conversationID, writtenBy: person), for: conversationID)
            let answer: CommandAnswer
            switch command {
            case .context:
                try await space.showContext(in: conversationID, for: person)
                return true
            case .diagnose:
                try await space.showDiagnostics(in: conversationID, for: person)
                return true
            case .reminders: answer = try await space.command(.reminders, in: conversationID, for: person)
            case .tasks: answer = try await space.command(.tasks, in: conversationID, for: person)
            case .pauseTask(let name):
                answer = try await space.command(.changeTask(.pause, name: name), in: conversationID, for: person)
            case .unpauseTask(let name):
                answer = try await space.command(.changeTask(.resume, name: name), in: conversationID, for: person)
            case .cancelTask(let name):
                answer = try await space.command(.changeTask(.cancel, name: name), in: conversationID, for: person)
            case .cancelReminder(let name):
                answer = try await space.command(.cancelReminder(name: name), in: conversationID, for: person)
            case .objects: answer = try await space.command(.objects, in: conversationID, for: person)
            case .object(let id): answer = try await space.command(.object(id), in: conversationID, for: person)
            }
            _ = await show(
                answer.actions.isEmpty
                    ? .notice(conversationID: conversationID, turnID: nil, text: answer.text)
                    : .noticeWithActions(
                        conversationID: conversationID, turnID: nil, text: answer.text, actions: answer.actions),
                in: conversationID)
            return true
        } catch {
            await failed(error, in: conversationID)
            return false
        }
    }

    /// `command`, given by `person`, done on what's remembered about them: then what's remembered,
    /// or what was forgotten, shown in the chat `conversationID` alone, where they asked. Without a
    /// command, what's remembered is only shown.
    private func memory(
        _ command: MemoryCommand?, of person: TurgaiPeople.UserID, shownIn conversationID: ConversationID
    ) async -> Bool {
        do {
            let user = try await User.identified(by: person, on: actorSystem)
            if let command, case .forgot(let facts) = try await user.handle(command), command == .forgetEverything {
                _ = await show(
                    .notice(
                        conversationID: conversationID, turnID: nil,
                        text: MemoryPresentation.forgotten(factCount: facts)),
                    in: conversationID)
                return true
            }
            let remembered = try await user.remembered()
            let remembering = try await user.currentRemembering()
            _ = await show(
                .noticeWithActions(
                    conversationID: conversationID, turnID: nil,
                    text: MemoryPresentation.text(remembered, remembering: remembering),
                    actions: MemoryPresentation.actions(for: remembered, remembering: remembering)),
                in: conversationID)
            return true
        } catch {
            await failed(error, in: conversationID)
            return false
        }
    }

    /// `/link`, asked in the chat `conversationID` by `person`: answered in the chat alone.
    private func link(_ ask: LinkAsk, by person: TurgaiPeople.UserID, in conversationID: ConversationID) async -> Bool {
        let reply: String
        do {
            switch ask {
            case .newCode:
                let code = try await linking.code(for: person)
                let minutes = Int(PersonLinking.codeLifetime / 60)
                reply = "Your link code: \(code). Enter it in Turgai on your Mac within \(minutes) minutes."
            case .code(let code):
                reply = "Linked: this is you, as \(Self.said(try await linking.link(person, using: code)))."
            case .notACode:
                reply = PersonLinkingError.codeDoesNotWork.description
            }
        } catch let error as PersonLinkingError {
            reply = error.description
        } catch {
            reply = "Couldn't link: \(error)"
        }
        _ = await show(.notice(conversationID: conversationID, turnID: nil, text: reply), in: conversationID)
        return true
    }

    /// A linked person, as a reply names them.
    private static func said(_ person: TurgaiPeople.UserID) -> String {
        switch person {
        case .account: "your Turgai account"
        case .telegram(let id): "Telegram user \(id)"
        case .guest: "a guest"
        }
    }

    /// `error`, which something done in the chat `conversationID` ran into, shown there.
    private func failed(
        _ error: any Error, turnID: TelegramRoundID? = nil, in conversationID: ConversationID
    )
        async
    {
        _ = await show(
            .reply(.failed(conversationID: conversationID, turnID: turnID.map(RoundID.init), message: String(describing: error))),
            in: conversationID)
    }
}
