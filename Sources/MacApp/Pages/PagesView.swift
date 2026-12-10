import ComposableArchitecture
import Mosaic
import MosaicSwiftUI
import SwiftUI
import TurgaiClient
import TurgaiDesign
import TurgaiModels

/// One page, in a window of its own, drawn as its widget says.
@ViewAction(for: PageFeature.self)
struct PageWindow: View {
    @State var store: StoreOf<PageFeature>
    @Environment(\.dismiss) private var dismiss

    init(address: PageAddress) {
        _store = State(
            initialValue: Store(initialState: PageFeature.State(address: address)) {
                PageFeature()
            })
    }

    var body: some View {
        PageContentView(content: store.content, pressRefused: store.pressRefused) { send(.acted($0, $1)) }
            .navigationTitle(store.address.page.rawValue)
            .task { await send(.follow).finish() }
            // Its object was removed: the window closes.
            .onChange(of: store.content) { _, content in
                if content == .loaded(.removed) { dismiss() }
            }
    }
}
