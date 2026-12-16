import ComposableArchitecture
import Foundation
import Mosaic
import OSLog
import TurgaiModels

/// What an open page hears, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "page")

/// One page, open: what it shows, as the server tells it now and each time it changes, and its
/// buttons' presses sent to it.
@Reducer
package struct PageFeature {
    package init() {}

    @ObservableState
    package struct State: Equatable {
        /// What it is now, as it says: what it shows; why it can't show anything now; or that its
        /// object was removed, so wherever it's open, it closes.
        package enum Content: Equatable {
            case shown(PageShown)
            case notShown(String)
            case removed
        }

        package let address: PageAddress
        package var content: LoadingState<Content> = .loading
        /// Why the last press wasn't taken, when it wasn't.
        package var pressRefused: String?

        package init(address: PageAddress) {
            self.address = address
        }
    }

    package enum Action: ViewAction {
        case shown(PageShown)
        /// It can't show anything now, as it says, and why.
        case notShown(String)
        /// It can't be followed, and why.
        case failed(ScreenFailure)
        /// Its object was removed: it's followed no more, and closes.
        case removed
        /// The press wasn't taken, and why.
        case pressFailed(Failure)
        case view(View)

        @CasePathable
        package enum View {
            /// It's open: what it shows is followed until it's closed, as its state is let go of, or as
            /// what follows it is cancelled.
            case follow
            /// Something was done to the piece at this path: a button pressed, a field typed in, a
            /// toggle switched, an option or a date chosen.
            case acted(PiecePath, PieceEvent)
            /// ✕, where it's presented over what it was opened from.
            case closeTapped
        }
    }

    @Dependency(\.webSocketClient) package var webSocketClient
    @Dependency(\.dismiss) var dismiss

    private enum CancelID { case following }

    package var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .view(.closeTapped):
                return .run { _ in await dismiss() }
            case .view(.follow):
                let address = state.address
                return .run { send in
                    do throws(ScreenFailure) {
                        try await following(address, send)
                    } catch {
                        await send(.failed(error))
                    }
                }
                .cancellable(id: CancelID.following, cancelInFlight: true)

            case .shown(let shown):
                state.content = .loaded(.shown(shown))
                return .none

            case .notShown(let reason):
                state.content = .loaded(.notShown(reason))
                return .none

            case .failed(let failure):
                state.content = .failed(failure)
                return .none

            case .removed:
                state.content = .loaded(.removed)
                return .cancel(id: CancelID.following)

            case .view(.acted(let path, let event)):
                guard case .loaded(.shown(let shown)) = state.content else { return .none }
                let address = state.address
                state.pressRefused = nil
                // Taken or not, what it shows then is told: a press on a layout since replaced
                // finds the one that replaced it.
                return .run { send in
                    do {
                        try await webSocketClient.perform(
                            .actOnPage(
                                space: address.space, page: address.page, path: path, version: shown.version,
                                event: event))
                    } catch {
                        await send(.pressFailed(Failure(error)))
                    }
                }

            case .pressFailed(.screen(let failure)):
                state.pressRefused = failure.words
                return .none

            case .pressFailed(.disconnected):
                state.pressRefused = "It wasn't pressed: the connection dropped. Press again once it's back."
                return .none
            }
        }
    }

    /// The page at `address` followed: what it shows now and each time it changes, or why it can't
    /// show anything now.
    private func following(_ address: PageAddress, _ send: Send<Action>) async throws(ScreenFailure) {
        try await webSocketClient.following(.page(space: address.space, page: address.page)) { heard in
            for await event in heard {
                switch event.payload {
                case .page(address.space, address.page, let shown):
                    log.info(
                        "Shown \(address.page.rawValue, privacy: .public), version \(shown.version, privacy: .public)"
                    )
                    await send(.shown(shown))
                case .pageFailed(address.space, address.page, let reason):
                    log.info(
                        "Failed \(address.page.rawValue, privacy: .public): \(reason, privacy: .public)")
                    await send(.notShown(reason))
                case .pageRemoved(address.space, address.page):
                    log.info("Removed \(address.page.rawValue, privacy: .public)")
                    await send(.removed)
                default: break
                }
            }
        }
    }
}
