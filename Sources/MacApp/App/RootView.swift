import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiDesign

@ViewAction(for: AppFeature.self)
struct RootView: View {
    @Bindable var store: StoreOf<AppFeature>
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // One background, and one card on it whose content changes, so a new screen reshapes
        // the card instead of tearing it down and building another.
        ZStack {
            ColorField()
            switch store.screen {
            case .chat(let session):
                MainWindow(session: session, store: store)
                    .transition(.opacity)
            case .card(let card):
                ScreenCentre {
                    CardView(
                        address: $store.address, login: $store.login,
                        presentation: .init(
                            card: card, addressNotice: store.addressNotice, canConnect: store.canConnect),
                        actions: .init(
                            connect: { send(.addressSubmitted) }, openSetup: { send(.openSetupTapped) },
                            changeServer: { send(.changeServerTapped) }, submit: { send(.submitTapped) },
                            switchMode: { send(.modeChanged($0)) })
                    )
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
