import ComposableArchitecture
import TurgaiModels

/// What the connection says in a test, told to each of its listeners, as the app's connection
/// tells each its own stream.
final class Saying: Sendable {
    private let listeners = LockIsolated<[AsyncStream<LiveEvent>.Continuation]>([])

    /// What the connection gives each listener: a stream of its own, told what's said from now on.
    var events: @Sendable () async -> AsyncStream<LiveEvent> {
        { [listeners] in
            let (events, telling) = AsyncStream.makeStream(of: LiveEvent.self)
            listeners.withValue { $0.append(telling) }
            return events
        }
    }

    /// `payload` said to every listener.
    func say(_ payload: LiveEvent.Payload) {
        for listener in listeners.value { listener.yield(LiveEvent(payload: payload)) }
    }
}
