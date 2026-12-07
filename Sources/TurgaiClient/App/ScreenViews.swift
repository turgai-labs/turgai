import SwiftUI
import TurgaiDesign

/// Why this sign-in isn't kept for next time, over what's open, with ✕ to dismiss it.
package struct SessionNotKeptNote: View {
    package let reason: String
    package let dismiss: () -> Void

    package init(reason: String, dismiss: @escaping () -> Void) {
        self.reason = reason
        self.dismiss = dismiss
    }

    package var body: some View {
        TopBanner("Your sign-in couldn't be saved on this device (\(reason)). You'll sign in again next time.") {
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
    }
}
