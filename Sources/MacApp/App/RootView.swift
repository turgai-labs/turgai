import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiDesign

/// What the main window shows: before someone's at work, one card on Turgai's field, its content the
/// server or signing in; then their workspace.
@ViewAction(for: AppFeature.self)
struct RootView: View {
    let store: StoreOf<AppFeature>
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            ColorField()
            switch store.screen {
            case .workspace:
                if let workspace = store.scope(state: \.session.signedIn, action: \.session.signedIn) {
                    MainWindow(store: workspace)
                        .transition(.opacity)
                }
            case .card(let card):
                // One card whose content changes, so a new step reshapes the card instead of tearing
                // it down and building another.
                ScreenCentre {
                    GlassCard {
                        switch card {
                        case .server:
                            ServerCard(store: store.scope(\.server, action: \.server))
                                .transition(.blurReplace)
                        case .signIn:
                            if let signIn = store.scope(state: \.session.signIn, action: \.session.signIn) {
                                SignInForm(store: signIn)
                                    .transition(.blurReplace)
                            }
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.smooth, value: store.screen)
        .windowMinimum(.main)
        .task { send(.appeared) }
        // Whether it's active, as the system says: the app decides what that changes.
        .onChange(of: scenePhase) { _, phase in send(.scenePhaseChanged(phase)) }
    }
}
