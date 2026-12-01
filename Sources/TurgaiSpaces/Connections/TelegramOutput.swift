import TurgaiConversations

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

private enum OutboundDeliveryResult: Sendable {
    case delivered
    case failed(String)
    case cancelled
}

private struct OutboundDeliveryError: Error, Sendable, Equatable {
    let message: String
}

private actor OutboundDeliveryReceipt {
    private var result: OutboundDeliveryResult?
    private var waiters: [UUID: CheckedContinuation<OutboundDeliveryResult, Never>] = [:]
    private var cancelledWaiters: Set<UUID> = []

    public func wait() async throws {
        let waiterID = UUID()
        let result = await withTaskCancellationHandler {
            await register(waiterID)
        } onCancel: {
            Task {
                await self.cancel(waiterID)
            }
        }

        switch result {
        case .delivered:
            return
        case .failed(let message):
            throw OutboundDeliveryError(message: message)
        case .cancelled:
            throw CancellationError()
        }
    }

    func delivered() {
        resolve(.delivered)
    }

    func failed(_ message: String) {
        resolve(.failed(message))
    }

    private func register(
        _ waiterID: UUID
    ) async -> OutboundDeliveryResult {
        if let result {
            return result
        }
        if cancelledWaiters.remove(waiterID) != nil {
            return .cancelled
        }
        return await withCheckedContinuation { continuation in
            waiters[waiterID] = continuation
        }
    }

    private func cancel(_ waiterID: UUID) {
        guard result == nil else { return }
        guard let waiter = waiters.removeValue(forKey: waiterID) else {
            cancelledWaiters.insert(waiterID)
            return
        }
        waiter.resume(returning: .cancelled)
    }

    private func resolve(_ result: OutboundDeliveryResult) {
        guard self.result == nil else { return }
        self.result = result
        cancelledWaiters.removeAll()
        let waiters = Array(self.waiters.values)
        self.waiters.removeAll()
        for waiter in waiters {
            waiter.resume(returning: result)
        }
    }
}

public struct OutboundDelivery: Sendable {
    public let id = UUID()
    public let event: OutboundEvent
    private let receipt = OutboundDeliveryReceipt()

    public init(event: OutboundEvent) {
        self.event = event
    }

    public func wait() async throws {
        try await receipt.wait()
    }

    public func delivered() async {
        await receipt.delivered()
    }

    public func failed(_ message: String) async {
        await receipt.failed(message)
    }
}

/// What's going out to a Telegram chat now, each until it's sent: failed together as the chat's
/// output ends, so nothing waits for what no one sends any more.
actor OutboundDeliveryRegistry {
    private var pending: [UUID: OutboundDelivery] = [:]

    func insert(_ delivery: OutboundDelivery) {
        pending[delivery.id] = delivery
    }

    func remove(_ delivery: OutboundDelivery) {
        pending[delivery.id] = nil
    }

    func failAll() async {
        let deliveries = Array(pending.values)
        pending.removeAll()
        for delivery in deliveries {
            await delivery.failed("The outbound connection closed.")
        }
    }
}

extension OutboundEvent {
    /// Whether it must reach whoever's on the other side, not only be shown while it's live: a
    /// reply its conversation keeps until it's taken, or a notice whose workflow tries again.
    var mustArrive: Bool {
        switch self {
        case .reply(.finished), .notice, .noticeWithActions, .posted: true
        case .said, .reply, .reset, .asked, .answered, .noted, .unnoted, .stopped, .left, .deleted: false
        }
    }
}
