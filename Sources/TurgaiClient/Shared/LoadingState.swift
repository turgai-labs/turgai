import Foundation
import TurgaiModels

/// How far something asked for is loaded: being loaded; loaded, with what it has; loaded, with
/// nothing in it; or failed, and why. One at a time: what failed shows no old data, and what's loaded
/// shows no failure.
package enum LoadingState<Loaded> {
    case loading
    case loaded(Loaded)
    case empty
    case failed(ScreenFailure)

    /// What it has, once it's loaded.
    package var loaded: Loaded? {
        if case .loaded(let loaded) = self { loaded } else { nil }
    }
}

extension LoadingState: Equatable where Loaded: Equatable {}
extension LoadingState: Sendable where Loaded: Sendable {}

/// Why a screen has nothing to show: what the server said instead, or what it answered that the app
/// couldn't read, as from a server newer than the app.
package enum ScreenFailure: Error, Equatable, Sendable {
    case refused(ChatError)
    case unreadable(String)

    /// In words, as a screen shows it.
    package var words: String {
        switch self {
        case .refused(let error): error.message
        case .unreadable(let what): "The server answered something this app can't read: \(what)"
        }
    }
}

/// What went wrong with something the app asked for: the connection dropped, which the app shows
/// as reconnecting and comes back from by itself; or the screen that asked has a failure of its own.
package enum Failure: Error, Equatable, Sendable {
    case disconnected
    case screen(ScreenFailure)

    /// What `error` is, as the app shows it.
    package init(_ error: any Error) {
        switch error {
        case let error as Failure:
            self = error
        case let error as LiveSocketError:
            switch error {
            case .closed, .noResponse: self = .disconnected
            case .failed(let refused): self = .screen(.refused(refused))
            case .refused: self = .screen(.unreadable("a reply other than the one asked for"))
            case .unreadable: self = .screen(.unreadable("a reply"))
            }
        case let refusal as ServerRefusal:
            self = .screen(.refused(refusal.error))
        case ServerAnswer.unreadable(let status):
            self = .screen(.unreadable(status.map { "status \($0)" } ?? "an answer that isn't HTTP"))
        case is NotSignedIn:
            self = .screen(.refused(ChatError(code: "not_signed_in", message: "No one is signed in.")))
        case is URLError:
            self = .disconnected
        default:
            self = .screen(.unreadable(String(describing: error)))
        }
    }
}
