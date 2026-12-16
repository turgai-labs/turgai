import ComposableArchitecture
import Foundation
import OSLog
import TurgaiModels

/// What following and setting the person's preferences does that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "preferences")

extension SharedKey where Self == PreferencesKey.Default {
    /// The person's preferences: those kept with their account, as the server says they are and each
    /// change it tells, sent to it as they're set, and none while signed out; and those kept on this
    /// device, kept here.
    package static var preferences: Self {
        Self[PreferencesKey(), default: Preferences()]
    }
}

/// The person's preferences: those kept with their account followed and set on the app's one
/// connection, followed again for whoever ``AuthClient`` says signs in next and forgotten as they
/// sign out; those kept on this device, in its storage.
package struct PreferencesKey: SharedKey {
    package struct ID: Hashable {}

    package var id: ID { ID() }

    private let webSocketClient: WebSocketClient
    private let auth: AuthClient
    /// The device's storage: safe across threads, as Apple documents it, though not marked so.
    private let storage: UncheckedSendable<UserDefaults>
    /// What the server last said those kept with their account are, and who's told what they are.
    private let heard = LockIsolated(Heard())

    private struct Heard {
        var account = TurgaiModels.Preferences()
        var subscriber: SharedSubscriber<Preferences>?
    }

    /// Where the main language is kept on this device.
    private static let mainLanguageKey = "mainLanguage"
    /// Where the last space shown is kept on this device.
    private static let lastSpaceKey = "lastSpace"

    init() {
        @Dependency(\.webSocketClient) var webSocketClient
        @Dependency(\.auth) var auth
        @Dependency(\.defaultAppStorage) var storage
        self.webSocketClient = webSocketClient
        self.auth = auth
        self.storage = UncheckedSendable(storage)
    }

    /// The main language, as this device keeps it now.
    private var mainLanguage: String? { storage.value.string(forKey: Self.mainLanguageKey) }

    /// The last space shown, as this device keeps it now.
    private var lastSpace: SpaceID? { storage.value.string(forKey: Self.lastSpaceKey).map(SpaceID.init(rawValue:)) }

    /// What's kept on this device at once; what's kept with their account as it's followed.
    package func load(context: LoadContext<Preferences>, continuation: LoadContinuation<Preferences>) {
        continuation.resume(returning: Preferences(mainLanguage: mainLanguage, lastSpace: lastSpace))
    }

    /// What the server says they are, followed while someone's signed in: from the start again for
    /// each session, and back to nothing as they sign out.
    package func subscribe(
        context: LoadContext<Preferences>, subscriber: SharedSubscriber<Preferences>
    ) -> SharedSubscription {
        heard.withValue { $0.subscriber = subscriber }
        let task = Task { [webSocketClient, auth, heard, self] in
            var following: Task<Void, Never>?
            for await session in await auth.sessions() {
                following?.cancel()
                guard session != nil else {
                    heard.withValue { $0.account = TurgaiModels.Preferences() }
                    subscriber.yield(Preferences(mainLanguage: mainLanguage, lastSpace: lastSpace))
                    continue
                }
                following = Task {
                    do throws(ScreenFailure) {
                        try await webSocketClient.following(.preferences) { told in
                            for await event in told {
                                guard case .preferences(let account) = event.payload else { continue }
                                heard.withValue { $0.account = account }
                                subscriber.yield(Preferences(account: account, mainLanguage: mainLanguage, lastSpace: lastSpace))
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

    /// What `value` sets: those kept on this device, kept here; those kept with their account that
    /// the server doesn't say yet, sent, and not kept, they're what the server says again.
    package func save(_ value: Preferences, context: SaveContext, continuation: SaveContinuation) {
        storage.value.set(value.mainLanguage, forKey: Self.mainLanguageKey)
        storage.value.set(value.lastSpace?.rawValue, forKey: Self.lastSpaceKey)
        let change = value.accountChange(from: heard.withValue { $0.account })
        guard change != TurgaiModels.Preferences() else { return continuation.resume() }
        Task { [webSocketClient, heard, self] in
            do {
                try await webSocketClient.perform(.setPreferences(change))
                continuation.resume()
            } catch {
                log.error("Not kept: \(error, privacy: .public)")
                let (said, subscriber) = heard.withValue { ($0.account, $0.subscriber) }
                subscriber?.yield(Preferences(account: said, mainLanguage: mainLanguage, lastSpace: lastSpace))
                continuation.resume(throwing: error)
            }
        }
    }
}
