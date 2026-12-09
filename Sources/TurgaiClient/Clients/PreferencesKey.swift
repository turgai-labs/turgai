import ComposableArchitecture
import OSLog
import TurgaiModels

/// What following and setting the person's preferences does that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "preferences")

extension SharedKey where Self == PreferencesKey.Default {
    /// The signed-in person's preferences, the same on each of their devices: what the server says
    /// they are, and each change it tells; set, they're sent to it. Nothing while signed out.
    package static var preferences: Self {
        Self[PreferencesKey(), default: Preferences()]
    }
}

/// The signed-in person's preferences, followed and set on the app's one connection: followed
/// again for whoever ``AuthClient`` says signs in next, and forgotten as they sign out.
package struct PreferencesKey: SharedKey {
    package struct ID: Hashable {}

    package var id: ID { ID() }

    private let chat: LiveClient
    private let auth: AuthClient
    /// What the server last said they are, and who's told what it says.
    private let heard = LockIsolated(Heard())

    private struct Heard {
        var preferences = Preferences()
        var subscriber: SharedSubscriber<Preferences>?
    }

    init() {
        @Dependency(\.chat) var chat
        @Dependency(\.auth) var auth
        self.chat = chat
        self.auth = auth
    }

    /// What they are comes as they're followed.
    package func load(context: LoadContext<Preferences>, continuation: LoadContinuation<Preferences>) {
        continuation.resumeReturningInitialValue()
    }

    /// What the server says they are, followed while someone's signed in: from the start again for
    /// each session, and back to nothing as they sign out.
    package func subscribe(
        context: LoadContext<Preferences>, subscriber: SharedSubscriber<Preferences>
    ) -> SharedSubscription {
        heard.withValue { $0.subscriber = subscriber }
        let task = Task { [chat, auth, heard] in
            var following: Task<Void, Never>?
            for await session in await auth.sessions() {
                following?.cancel()
                guard session != nil else {
                    heard.withValue { $0.preferences = Preferences() }
                    subscriber.yield(Preferences())
                    continue
                }
                following = Task {
                    do throws(ScreenFailure) {
                        try await chat.following(.preferences) { told in
                            for await event in told {
                                guard case .preferences(let preferences) = event.payload else { continue }
                                heard.withValue { $0.preferences = preferences }
                                subscriber.yield(preferences)
                            }
                        }
                    } catch {
                        log.error("Not followed: \(error, privacy: .public)")
                        subscriber.yield(throwing: error)
                    }
                }
            }
            following?.cancel()
        }
        return SharedSubscription { task.cancel() }
    }

    /// What `value` sets that the server doesn't say yet, sent: not kept, they're what the server
    /// says again.
    package func save(_ value: Preferences, context: SaveContext, continuation: SaveContinuation) {
        let was = heard.withValue { $0.preferences }
        let orders = value.pageOrder?.filter { was.pageOrder?[$0.key] != $0.value } ?? [:]
        let change = Preferences(
            pageOrder: orders.isEmpty ? nil : orders,
            speakingOver: value.speakingOver == was.speakingOver ? nil : value.speakingOver)
        guard change != Preferences() else { return continuation.resume() }
        Task { [chat, heard] in
            do {
                try await chat.perform(.setPreferences(change))
                continuation.resume()
            } catch {
                log.error("Not kept: \(error, privacy: .public)")
                let (said, subscriber) = heard.withValue { ($0.preferences, $0.subscriber) }
                subscriber?.yield(said)
                continuation.resume(throwing: error)
            }
        }
    }
}
