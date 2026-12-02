import ComposableArchitecture
import SwiftUI
import TurgaiDesign

/// Asks about the oldest request waiting for the person's answer in their spaces, wherever they
/// are in the app. Only an answer by whoever may give it counts, as its space decides.
package struct RequestDialog: ViewModifier {
    @Bindable var store: StoreOf<RequestsFeature>

    package init(store: StoreOf<RequestsFeature>) {
        self.store = store
    }

    package func body(content: Content) -> some View {
        content.confirmationDialog($store.scope(\.dialog, action: \.dialog))
    }
}
