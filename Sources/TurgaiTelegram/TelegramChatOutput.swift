import Logging
import TurgaiIntegrations

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What goes out to one Telegram chat, while its provider runs: previews as fast as Telegram takes
/// them, the newest only; what must be sent, in order, each waited for until it's sent or it
/// failed. Once it ends, nothing waits any more: what wasn't sent is missed.
///
/// It decides what's sent next as each thing happens, by the delivery rules; the sending itself is
/// its run's work, so it stops with it.
actor TelegramChatOutput {
    private let chat: Int64
    private let shower: TelegramShower
    private let configuration: TelegramDeliveryConfiguration
    private let logger: Logger
    private let clock = ContinuousClock()
    private var state = TelegramDelivery.State()
    /// Who waits for each thing that must be sent.
    private var waiting: [UUID: CheckedContinuation<Shown, Never>] = [:]
    /// What its run sends, as it's decided: none once the run has ended.
    private var sending: AsyncStream<TelegramDelivery.Effect>.Continuation?
    private let sends: AsyncStream<TelegramDelivery.Effect>

    init(chat: Int64, shower: TelegramShower, configuration: TelegramDeliveryConfiguration, logger: Logger) {
        self.chat = chat
        self.shower = shower
        self.configuration = configuration
        self.logger = logger
        (sends, sending) = AsyncStream.makeStream()
    }

    /// `showing`, on its way to the chat: a preview is shown when its turn comes, or replaced
    /// first; anything else is waited for until it's sent.
    func show(_ showing: Showing) async -> Shown {
        guard sending != nil else { return .missed }
        if case .preview(let answer, _) = showing {
            happened(.previewReceived(.init(showing: showing, answer: answer), at: clock.now))
            return .shown
        }
        let reliable = TelegramDelivery.Reliable(showing)
        return await withCheckedContinuation { continuation in
            waiting[reliable.id] = continuation
            switch showing {
            case .finished, .ended, .failed:
                happened(.terminalReceived(reliable, answer: showing.answer, at: clock.now))
            default:
                happened(.requiredReceived(reliable, at: clock.now))
            }
        }
    }

    /// Sends what's decided, each as work of its own, until it's cancelled: then whoever still
    /// waits is told it didn't get there.
    func run() async {
        await withDiscardingTaskGroup { group in
            for await effect in sends { group.addTask { await self.carryOut(effect) } }
            group.cancelAll()
        }
        sending = nil
        for waiter in waiting.values { waiter.resume(returning: .missed) }
        waiting = [:]
    }

    /// Something happened: what the delivery rules make of it is sent by its run.
    private func happened(_ action: TelegramDelivery.Action) {
        let effect = TelegramDelivery.reduce(&state, action, configuration: configuration)
        if case .none = effect { return }
        sending?.yield(effect)
    }

    private func settle(_ reliable: TelegramDelivery.Reliable, _ shown: Shown) {
        waiting.removeValue(forKey: reliable.id)?.resume(returning: shown)
    }

    private func carryOut(_ effect: TelegramDelivery.Effect) async {
        switch effect {
        case .none:
            return
        case .wait(let until):
            do {
                try await clock.sleep(until: until)
            } catch {
                return
            }
            happened(.waitFinished(at: clock.now))
        case .sendPreview(let preview):
            do {
                try await shower.show(preview.showing, in: chat)
                happened(.previewSent(at: clock.now))
            } catch TelegramAPIError.rateLimited(let retryAfter) {
                let now = clock.now
                happened(
                    .previewRateLimited(
                        until: now.advanced(by: retryAfter ?? configuration.fallbackRateLimitDelay), at: now))
            } catch {
                happened(.previewFailed(at: clock.now))
                logger.warning("A Telegram preview wasn't sent", metadata: ["chat": "\(chat)", "error": "\(error)"])
            }
        case .sendReliable(let reliable):
            do {
                try await shower.show(reliable.showing, in: chat)
                settle(reliable, .shown)
                happened(.reliableSent(at: clock.now))
            } catch {
                settle(reliable, .missed)
                happened(.reliableFailed(at: clock.now))
                logger.warning("Not sent to its Telegram chat", metadata: ["chat": "\(chat)", "error": "\(error)"])
            }
        }
    }
}
