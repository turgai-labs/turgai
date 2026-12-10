import ComposableArchitecture
import Foundation
import OSLog
import SwiftUI
import TurgaiDesign
import TurgaiModels

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// What the app does that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "app")

/// The app: its server, waited for until it answers and is set up; then signing in, and someone
/// signed in at work, until they sign out.
@Reducer
package struct AppFeature {
    package init() {}

    /// Who's signed in: not known until the kept session's read; no one, signing in; or someone, at work.
    @Reducer
    package enum Session {
        @ReducerCaseIgnored
        case restoring
        case signIn(SignIn)
        case signedIn(Workspace)
    }

    /// What the window shows: a card before the workspace, or the workspace.
    package enum Screen: Equatable {
        case card(Card)
        case workspace
    }

    /// What the card holds: the server, while it isn't ready; signing in, once it is.
    package enum Card: Equatable {
        case server
        case signIn
    }

    @ObservableState
    package struct State: Equatable {
        package var server: ServerFeature.State
        package var session = Session.State.restoring

        package var screen: Screen {
            guard server.ready != nil else { return .card(.server) }
            return switch session {
            case .restoring: .card(.server)
            case .signIn: .card(.signIn)
            case .signedIn: .workspace
            }
        }
    }

    package enum Action: ViewAction {
        case server(ServerFeature.Action)
        case session(Session.Action)
        /// The session kept from last time signed in with again, on the server it's on; none when
        /// none was kept, or it ran out.
        case restored(ServerAddress?)
        /// The kept session couldn't be read: they sign in again.
        case keptSessionUnreadable
        /// The kept session couldn't be removed, and why.
        case keptSessionNotRemoved(String)
        /// The session ended without them signing out: the server refused it, or it ran out.
        case sessionEnded
        /// This Mac's own Turgai listens now: it's asked.
        case serverListening
        case view(View)

        @CasePathable
        package enum View {
            /// The window appeared: read the saved session and start watching the server.
            case appeared
            /// The app is active, or isn't: active again, its server is asked again, as someone may
            /// have finished setting it up, or started it.
            case scenePhaseChanged(ScenePhase)
        }
    }

    @Dependency(\.auth) var auth

    package var body: some ReducerOf<Self> {
        Scope(\.server, action: \.server) { ServerFeature() }
        Scope(state: \.session, action: \.session) { Session.body }
        Reduce { state, action in
            switch action {
            case .view(.appeared):
                return .merge(
                    .run { send in
                        do {
                            await send(.restored(try await auth.restore()))
                        } catch {
                            log.error("The kept session couldn't be read: \(error, privacy: .public)")
                            await send(.keptSessionUnreadable)
                        }
                    },
                    // A session that ends without them signing out: they're asked to sign in again.
                    .run { send in
                        for await session in await auth.sessions() where session == nil {
                            await send(.sessionEnded)
                        }
                    },
                    .send(.server(.check)))

            case .view(.scenePhaseChanged(let phase)):
                guard phase == .active else { return .none }
                return .send(.server(.check))

            case .serverListening:
                return .send(.server(.check))

            case .restored(nil):
                state.session = .signIn(SignIn.State(address: state.server.server?.address))
                return clearSession()

            case .restored(let address?):
                return signedIn(&state, notKept: nil, on: address)

            case .keptSessionUnreadable:
                // Let go of, so it isn't read again: they sign in again.
                state.session = .signIn(SignIn.State(address: state.server.server?.address, notice: .keptSessionUnreadable))
                return clearSession()

            case .keptSessionNotRemoved(let reason):
                state.session.modify(\.signIn) { $0.notice = .keptSessionNotRemoved(reason) }
                return .none

            case .sessionEnded:
                guard case .signedIn = state.session else { return .none }
                return .send(.session(.signedIn(.sessionEnded)))

            // The server's chosen, or another's to be: sign-in goes to it.
            case .server(.delegate(.chosen(let address))):
                state.session.modify(\.signIn) { $0.address = address }
                return .none

            case .session(.signIn(.delegate(.signedIn(let account)))):
                guard let address = state.server.server?.address else { return .none }
                return signedIn(&state, notKept: account.notKept, on: address)

            case .session(.signedIn(.delegate(.signedOut(let notice)))):
                state.session = .signIn(SignIn.State(address: state.server.server?.address, notice: notice))
                return .merge(.send(.server(.held(.free))), clearSession())

            case .server, .session:
                return .none
            }
        }
    }

    /// Signed in on `address`, the sign-in not kept for `notKept` when it isn't: their workspace, and
    /// the server held while they are.
    private func signedIn(_ state: inout State, notKept: String?, on address: ServerAddress) -> Effect<Action> {
        state.session = .signedIn(Workspace.State(sessionNotKept: notKept))
        return .merge(
            .send(.server(.found(address))), .send(.server(.held(.signedIn))), .send(.session(.signedIn(.started))))
    }

    /// The session let go of, and no longer kept: one that can't be removed is said, as it's signed
    /// in with next launch.
    private func clearSession() -> Effect<Action> {
        .run { send in
            do {
                try await auth.signOut()
            } catch {
                log.error("The kept session wasn't let go of: \(error, privacy: .public)")
                await send(.keptSessionNotRemoved(error.localizedDescription))
            }
        }
    }
}

extension AppFeature.Session.State: Equatable {}

extension AppFeature.State {
    /// The app's first state, talking to `server`, or, with none, to the server it's told.
    package init(server: ServerFeature.Server?) {
        self.server = ServerFeature.State(server: server)
    }
}

extension AppFeature {
    /// The app's store, from its first state.
    @MainActor
    package static func store(server: ServerFeature.Server?) -> StoreOf<AppFeature> {
        Store(initialState: State(server: server)) {
            AppFeature()
        } withDependencies: {
            prepare(&$0)
        }
    }

    /// What the app needs from the system as it runs, beyond the dependencies' own live values.
    package static func prepare(_ dependencies: inout DependencyValues) {
        // SwiftUI's openURL opens nothing outside a view, so the system is asked itself.
        dependencies.openURL = OpenURLEffect { url in
            await MainActor.run {
                #if os(macOS)
                    NSWorkspace.shared.open(url)
                #else
                    UIApplication.shared.open(url)
                    return true
                #endif
            }
        }
    }
}
