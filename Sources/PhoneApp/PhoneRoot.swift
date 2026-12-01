#if os(iOS)
    import ComposableArchitecture
    import SwiftUI
    import TurgaiClient

    /// What the app shows: before someone's signed in, Turgai's card on its field, as on a Mac; then
    /// their spaces.
    struct PhoneRoot: View {
        @Bindable var store: StoreOf<PhoneFeature>
        @Environment(\.scenePhase) private var scenePhase

        var body: some View {
            ZStack {
                switch store.app.screen {
                case .card(let card):
                    ColorField()
                    ScrollView {
                        let app = Bindable(store.scope(state: \.app, action: \.app))
                        CardView(
                            address: app.address, login: app.login,
                            presentation: .init(card: card, addressNotice: store.app.addressNotice),
                            actions: .init(
                                connect: { store.send(.app(.view(.addressSubmitted))) },
                                openSetup: { store.send(.app(.view(.openSetupTapped))) },
                                changeServer: { store.send(.app(.view(.changeServerTapped))) },
                                submit: { store.send(.app(.view(.submitTapped))) },
                                switchMode: { store.send(.app(.view(.modeChanged($0)))) })
                        )
                        .padding(Spacing.large)
                        .frame(maxWidth: .infinity)
                    }
                    // Centred while it fits; scrolling once it doesn't, as with large text.
                    .defaultScrollAnchor(.center, for: .alignment)
                    .scrollBounceBehavior(.basedOnSize)
                    .transition(.opacity)
                case .chat(let session):
                    PhoneHome(session: session, store: store)
                        .transition(.opacity)
                }
            }
            .animation(.smooth, value: store.app.screen)
            .task { store.send(.app(.view(.appeared))) }
            // Whether it's active, as the system says: the app decides what that changes.
            .onChange(of: scenePhase) { _, phase in store.send(.app(.view(.scenePhaseChanged(phase)))) }
        }
    }
#endif
