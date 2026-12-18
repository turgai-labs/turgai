import ComposableArchitecture
import SwiftUI

/// `content`, the whole screen, asking what waits for the person's answer as a dialog over whatever
/// is on top: SwiftUI presents a dialog from the view that shows, so a sheet over the screen asks it
/// itself, and the screen under it doesn't.
package struct AskingRequests<Content: View>: View {
    @Bindable var store: StoreOf<RequestsFeature>
    /// The sheets up that ask it.
    @State private var sheets = 0
    let content: Content

    package init(store: StoreOf<RequestsFeature>, @ViewBuilder content: () -> Content) {
        self.store = store
        self.content = content()
    }

    package var body: some View {
        content
            .environment(\.requestsAsked, RequestsAsked(store: store) { up in sheets += up ? 1 : -1 })
            .confirmationDialog(sheets == 0 ? dialog : .constant(nil))
    }

    private var dialog: Binding<Store<ConfirmationDialogState<RequestsFeature.Dialog>, RequestsFeature.Dialog>?> {
        $store.scope(\.dialog, action: \.dialog)
    }
}

/// What waits, as a sheet asks it: the requests, and the sheet saying whether it's up.
struct RequestsAsked {
    let store: StoreOf<RequestsFeature>
    let sheetIs: @MainActor (_ up: Bool) -> Void
}

extension EnvironmentValues {
    /// What waits for the person's answer, for a sheet to ask: none where nothing asks.
    @Entry var requestsAsked: RequestsAsked?
}

/// `content`, a sheet's, asking what waits for the person's answer while it's up.
package struct SheetAskingRequests<Content: View>: View {
    @Environment(\.requestsAsked) private var asked
    let content: Content

    package init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    package var body: some View {
        if let asked {
            Asking(store: asked.store, content: content)
                .onAppear { asked.sheetIs(true) }
                .onDisappear { asked.sheetIs(false) }
        } else {
            content
        }
    }

    private struct Asking: View {
        @Bindable var store: StoreOf<RequestsFeature>
        let content: Content

        var body: some View {
            content.confirmationDialog($store.scope(\.dialog, action: \.dialog))
        }
    }
}
