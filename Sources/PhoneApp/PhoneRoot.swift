#if os(iOS)
    import ComposableArchitecture
    import SwiftUI
    import TurgaiDesign
    import TurgaiClient

    /// What the app shows: before someone's signed in, Turgai's card on its field, as on a Mac; then
    /// their spaces.
    @ViewAction(for: AppFeature.self)
    struct PhoneRoot: View {
        @Bindable var store: StoreOf<AppFeature>
        @Environment(\.scenePhase) private var scenePhase

        var body: some View {
            ZStack {
                switch store.screen {
                case .card(let card):
                    ColorField()
                    ScrollView {
                        CardView(
                            address: $store.address, login: $store.login,
                            presentation: .init(
                                card: card, addressNotice: store.addressNotice, canConnect: store.canConnect),
                            actions: .init(
                                connect: { send(.addressSubmitted) }, openSetup: { send(.openSetupTapped) },
                                changeServer: { send(.changeServerTapped) }, submit: { send(.submitTapped) },
                                switchMode: { send(.modeChanged($0)) })
                        )
                        .standingAlone()
                    }
                    // Centred while it fits; scrolling once it doesn't, as with large text.
                    .defaultScrollAnchor(.center, for: .alignment)
                    .scrollBounceBehavior(.basedOnSize)
                    .transition(.opacity)
                case .chat:
                    SpacesScreen(store: store)
                        .transition(.opacity)
                }
            }
            .animation(.smooth, value: store.screen)
            .task { send(.appeared) }
            // Whether it's active, as the system says: the app decides what that changes.
            .onChange(of: scenePhase) { _, phase in send(.scenePhaseChanged(phase)) }
        }
    }
#endif
