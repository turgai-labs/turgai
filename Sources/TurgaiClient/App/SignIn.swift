import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiDesign

/// Signing in to the server, or creating a chat account there and signing in to it: what's typed,
/// sending it, and why it didn't work.
@Reducer
package struct SignIn {
    package init() {}

    @ObservableState
    package struct State: Equatable {
        /// The server signed in to: none until one's chosen.
        package var address: ServerAddress?
        package var mode = Mode.signIn
        package var username = ""
        package var password = ""
        /// A new password typed again, when creating an account.
        package var passwordAgain = ""
        package var progress = Progress.editing
        package var notice: Notice?

        package init(address: ServerAddress?, notice: Notice? = nil) {
            self.address = address
            self.notice = notice
        }

        /// What the form is called, and what its button says.
        package var title: String {
            switch mode {
            case .signIn: "Sign in"
            case .register: "Create account"
            }
        }

        /// The mode the form switches to.
        package var otherMode: Mode {
            switch mode {
            case .signIn: .register
            case .register: .signIn
            }
        }

        /// What the button that switches the mode says.
        package var switchPrompt: String {
            switch mode {
            case .signIn: "Create an account"
            case .register: "I have an account"
            }
        }

        /// Whether a username and a password are typed, and a new password typed again.
        package var readiness: Readiness {
            let typed =
                switch mode {
                case .signIn: !username.isEmpty && !password.isEmpty
                case .register: !username.isEmpty && !password.isEmpty && !passwordAgain.isEmpty
                }
            return typed ? .ready : .notYet
        }

        /// What the server would refuse in a registration, checked first so the message is precise.
        /// Mirrors `TurgaiAuth`'s rules; keep them in step.
        package var registrationProblem: Notice? {
            let allowed = CharacterSet(
                charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.")
            if !(3...64).contains(username.count)
                || !username.unicodeScalars.allSatisfy(allowed.contains)
            {
                return .invalidUsername
            }
            if password.count < 12 { return .weakPassword }
            if password != passwordAgain { return .passwordsDiffer }
            return nil
        }
    }

    package enum Mode: Equatable, Sendable {
        case signIn
        /// Create a chat account, then sign in to it.
        case register
    }

    package enum Progress: Equatable, Sendable {
        case editing
        case submitting
    }

    /// Why the form is shown, or what went wrong.
    package enum Notice: Equatable, Sendable {
        case sessionEnded
        /// The sign-in kept on this device couldn't be read.
        case keptSessionUnreadable
        /// Signed out here, but the sign-in kept on this device couldn't be removed, and why.
        case keptSessionNotRemoved(String)
        case invalidCredentials
        case invalidUsername
        case weakPassword
        /// The new password typed twice, differently.
        case passwordsDiffer
        /// The server refused a registration that passed the rules below.
        case usernameUnavailable
        case unavailable(String)

        package var text: String {
            switch self {
            case .sessionEnded: "Your session ended. Sign in again."
            case .keptSessionUnreadable: "Your saved sign-in couldn't be read. Sign in again."
            case .keptSessionNotRemoved(let reason):
                "Your saved sign-in couldn't be removed from this device (\(reason)), so it may sign you in again next time."
            case .invalidCredentials: "That username and password didn't match."
            case .invalidUsername: "Choose a username of 3 to 64 letters, numbers, dots, dashes, or underscores."
            case .weakPassword: "Choose a password with at least 12 characters."
            case .passwordsDiffer: "The two passwords differ. Type the same password in both."
            case .usernameUnavailable: "Turgai couldn't create that account. The username may be taken."
            case .unavailable(let reason): "Turgai didn't answer (\(reason)). Try again in a moment."
            }
        }
    }

    package enum Action: BindableAction, ViewAction {
        case binding(BindingAction<State>)
        case submitFinished(Result<SignedIn, AccountError>)
        case view(View)
        case delegate(Delegate)

        @CasePathable
        package enum View {
            case modeSwitched
            case submitTapped
        }

        @CasePathable
        package enum Delegate {
            /// Signed in, as `SignedIn` says.
            case signedIn(SignedIn)
        }
    }

    @Dependency(\.auth) var auth

    package var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .view(.modeSwitched):
                state.mode = state.otherMode
                state.notice = nil
                return .none

            case .view(.submitTapped):
                guard let address = state.address, state.progress == .editing, state.readiness == .ready
                else { return .none }
                if state.mode == .register, let problem = state.registrationProblem {
                    state.notice = problem
                    return .none
                }
                state.progress = .submitting
                state.notice = nil
                return .run {
                    [mode = state.mode, username = state.username, password = state.password,
                    passwordAgain = state.passwordAgain] send in
                    do {
                        let signedIn =
                            switch mode {
                            case .signIn: try await auth.signIn(address, username, password)
                            case .register: try await auth.register(address, username, password, passwordAgain)
                            }
                        await send(.submitFinished(.success(signedIn)))
                    } catch let error as AccountError {
                        await send(.submitFinished(.failure(error)))
                    } catch {
                        await send(.submitFinished(.failure(.unavailable(error.localizedDescription))))
                    }
                }

            case .submitFinished(.success(let signedIn)):
                return .send(.delegate(.signedIn(signedIn)))

            case .submitFinished(.failure(let error)):
                state.progress = .editing
                state.password = ""
                state.passwordAgain = ""
                state.notice =
                    switch (error, state.mode) {
                    case (.rejected, .signIn): .invalidCredentials
                    case (.rejected, .register): .usernameUnavailable
                    case (.unavailable(let reason), _): .unavailable(reason)
                    }
                return .none

            case .binding, .delegate:
                return .none
            }
        }
    }
}
