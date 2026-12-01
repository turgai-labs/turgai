import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiModels

/// Turgai on a phone: the app, arranged as on a Mac: the spaces and the shown one's conversations
/// or pages, and beside them what's open. Where the two don't fit side by side, what's open comes
/// over the spaces once something's opened. Only that is kept here: what's open, the app keeps.
@Reducer
struct PhoneFeature {
    @ObservableState
    struct State: Equatable {
        var app: AppFeature.State
        /// The column on top where the two don't fit side by side: what's open, once something is.
        var compactColumn = NavigationSplitViewColumn.sidebar
        /// Whether the account is shown, over everything.
        var accountShown = false
    }

    enum Action: ViewAction {
        case app(AppFeature.Action)
        case view(View)

        @CasePathable
        enum View {
            case conversationTapped(ConversationID)
            case pageTapped(PageAddress)
            /// Which of the split view's columns is on top where only one fits: back to the sidebar
            /// closes what's open.
            case compactColumnChanged(NavigationSplitViewColumn)
            /// The account sheet shown, or closed.
            case accountShown(Bool)
        }
    }

    var body: some ReducerOf<Self> {
        Scope(\.app, action: \.app) {
            AppFeature()
        }
        Reduce { state, action in
            switch action {
            case .view(.conversationTapped(let id)):
                state.compactColumn = .detail
                return .send(.app(.sidebar(.view(.selected(id)))))

            case .view(.pageTapped(let address)):
                state.compactColumn = .detail
                return .send(.app(.view(.pageOpened(address))))

            case .view(.compactColumnChanged(.sidebar)):
                // Back to the spaces: an open page is closed; the conversation stays the one open.
                state.compactColumn = .sidebar
                return state.app.openPage == nil ? .none : .send(.app(.pageClosed))

            case .view(.compactColumnChanged(let column)):
                state.compactColumn = column
                return .none
            case .view(.accountShown(let shown)):
                state.accountShown = shown
                return .send(.app(.profile(shown ? .shown : .hidden)))

            // A conversation just started opens.
            case .app(.sidebar(.started)):
                state.compactColumn = .detail
                return .none

            // The open page's object was removed: back to the spaces.
            case .app(.openPage(.removed)):
                state.compactColumn = .sidebar
                return .none

            // Another space: its spaces' side first.
            case .app(.sidebar(.view(.spaceSwitched))):
                state.compactColumn = .sidebar
                return .none

            // Signed out: the phone's as it was.
            case .app(.profile(.view(.signOutTapped))), .app(.sessionExpired):
                state.compactColumn = .sidebar
                state.accountShown = false
                return .none

            case .app:
                return .none
            }
        }
    }
}

extension PhoneFeature {
    /// The phone's store, from its first state: the server chosen before, when one was, read before
    /// anything's shown; none until one's chosen.
    @MainActor
    static func store() -> StoreOf<PhoneFeature> {
        let chosen = ServerChoice.liveValue.load().map(AppFeature.Server.elsewhere)
        return Store(initialState: State(app: AppFeature.State(server: chosen))) {
            PhoneFeature()
        } withDependencies: {
            AppFeature.prepare(&$0)
        }
    }
}
