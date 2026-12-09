import TurgaiIntegrations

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
        case terminal(Reliable)
        case required(Reliable)
    }

    /// The answer so far: replaced by the next one before it's sent, when one comes.
    struct Preview: Sendable {
        let showing: Showing
        let answer: AnswerID
    }

    /// Something that must be sent, in its turn: named, so whoever waits for it is told.
    struct Reliable: Sendable, Identifiable {
        let id = UUID()
        let showing: Showing

        init(_ showing: Showing) {
            self.showing = showing
        }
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

            var answer: AnswerID? {
                switch self {
                case .idle:
                    nil
                case .sending(let preview), .waiting(let preview, _):
                    preview.answer
                }
            }
        }

        var pendingPreview: Preview? = nil
        var pendingReliable: [Reliable] = []
        var previewStatus: PreviewStatus = .idle
        var reliableInFlight: Reliable?
        var nextPreviewAt: ContinuousClock.Instant?
        var rateLimitRetries = 0
        var terminalizedTurns: Set<AnswerID> = []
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
            Reliable,
            answer: AnswerID?,
            at: ContinuousClock.Instant
        )
        case requiredReceived(Reliable, at: ContinuousClock.Instant)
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
        case sendReliable(Reliable)
        case wait(until: ContinuousClock.Instant)
    }

    static func reduce(
        _ state: inout State,
        _ action: Action,
        configuration: TelegramDeliveryConfiguration
    ) -> Effect {
        switch action {
        case .previewReceived(let preview, let at):
            guard !state.terminalizedTurns.contains(preview.answer) else {
                return .none
            }
            state.pendingPreview = preview
            return startNext(&state, now: at, configuration: configuration)

        case .terminalReceived(let delivery, let answer, let at):
            if let answer {
                if state.pendingPreview?.answer == answer {
                    state.pendingPreview = nil
                }
                if state.previewStatus.answer == answer {
                    state.terminalizedTurns.insert(answer)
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
            state.terminalizedTurns.remove(preview.answer)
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

            if state.terminalizedTurns.contains(preview.answer) {
                state.previewStatus = .idle
                state.terminalizedTurns.remove(preview.answer)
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
            state.terminalizedTurns.remove(preview.answer)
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
            if state.terminalizedTurns.remove(preview.answer) != nil {
                state.rateLimitRetries = 0
                if state.pendingPreview?.answer == preview.answer {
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

        guard !state.terminalizedTurns.contains(preview.answer) else {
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
}
