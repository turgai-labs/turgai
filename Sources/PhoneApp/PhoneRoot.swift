#if os(iOS)
    import ComposableArchitecture
    import SwiftUI
    import TurgaiDesign
    import TurgaiClient

    /// What the app shows: before someone's at work, one card on Turgai's field, as on a Mac, its
    /// content the server or signing in; then their workspace.
    @ViewAction(for: AppFeature.self)
    struct PhoneRoot: View {
        let store: StoreOf<AppFeature>
        @Environment(\.scenePhase) private var scenePhase

        var body: some View {
            ZStack {
                switch store.screen {
                case .card(let card):
                    ColorField()
                    // One card whose content changes, so a new step reshapes the card instead of
                    // tearing it down and building another.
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
                case .workspace:
                    if let workspace = store.scope(state: \.session.signedIn, action: \.session.signedIn) {
                        SpacesScreen(store: workspace)
                            .transition(.opacity)
                    }
                }
            }
            .animation(.smooth, value: store.screen)
            .task { send(.appeared) }
            // Whether it's active, as the system says: the app decides what that changes.
            .onChange(of: scenePhase) { _, phase in send(.scenePhaseChanged(phase)) }
        }
    }
#endif
