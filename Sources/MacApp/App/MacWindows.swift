import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiDesign
import TurgaiModels

/// Every space, in a window of its own: found by its name, picked to show it in the main window,
/// which this window then closes for.
@ViewAction(for: SpacesFeature.self)
struct SpacesWindow: View {
    let store: StoreOf<SpacesFeature>
    /// What's written to find one: this window's own.
    @State private var choosing = Store(initialState: SpacesFeature.ChoosingSpace.State()) {
        SpacesFeature.ChoosingSpace()
    }
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        SpacesChooser(
            store: choosing, sections: store.state.spaceSections(matching: choosing.search),
            pick: { picked($0) },
            submit: { submitted() },
            add: { send(.addSpaceTapped) })
    }

    private func picked(_ space: SpaceID) {
        send(.spaceSwitched(space))
        dismissWindow(id: WindowID.spaces)
    }

    private func submitted() {
        send(.spaceSearchSubmitted(choosing.search))
        dismissWindow(id: WindowID.spaces)
    }
}

/// A space's settings, in a window of its own, kept by the sidebar while it's open.
@ViewAction(for: SpacesFeature.self)
struct SpaceSettingsWindow: View {
    let store: StoreOf<SpacesFeature>
    let id: SpaceID

    var body: some View {
        Group {
            if let settings = store.scope(\.settingsWindows[id: id], action: \.settingsWindows[id: id]) {
                // A window closes itself.
                SpaceSettingsView(store: settings) { ToolbarItemGroup { EmptyView() } }
            }
        }
        .onAppear { send(.settingsWindowOpened(id)) }
        .onDisappear { send(.settingsWindowClosed(id)) }
    }
}
