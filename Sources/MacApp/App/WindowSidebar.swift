import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiDesign
import TurgaiModels

/// The main window's sidebar: the spaces on a rail, and the shown space's menu heading `column`.
/// Every space, and a space's settings, each open in a window of their own.
@ViewAction(for: SpacesFeature.self)
struct WindowSidebar<Column: View>: View {
    let store: StoreOf<SpacesFeature>
    /// Where what the spaces open zooms out of.
    let zoom: Namespace.ID
    let column: Column
    @Environment(\.openWindow) private var openWindow

    init(store: StoreOf<SpacesFeature>, zoom: Namespace.ID, @ViewBuilder column: () -> Column) {
        self.store = store
        self.zoom = zoom
        self.column = column()
    }

    var body: some View {
        SpacesPanel(
            choices: store.spaceChoices, heading: store.heading,
            actions: .init(
                switchTo: { send(.spaceSwitched($0)) }, add: { send(.addSpaceTapped) },
                all: { openWindow(id: WindowID.spaces) }, pick: { picked($0) })
        ) {
            SpacesSheets(store: store, zoom: zoom) { column }
        }
    }

    /// The space's menu: its settings in a window of their own; the rest as the spaces do them.
    private func picked(_ item: SpacesFeature.SpaceMenuItem) {
        switch item {
        case .settings:
            if let space = store.shownSpaceID { openWindow(id: WindowID.spaceSettings, value: space) }
        case .invite, .bots, .integrations, .rename, .archive, .unarchive:
            send(.spaceMenuPicked(item))
        }
    }
}
