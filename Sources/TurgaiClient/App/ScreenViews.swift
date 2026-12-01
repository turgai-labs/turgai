import SwiftUI

/// A screen that has nothing to show, and why: what the server said instead, or what it answered
/// that the app can't read.
package struct ScreenFailureView: View {
    package let failure: ScreenFailure
    /// What it is that isn't shown, as its heading says.
    package let what: String

    package init(_ failure: ScreenFailure, what: String) {
        self.failure = failure
        self.what = what
    }

    package var body: some View {
        ContentUnavailableView(what, systemImage: "exclamationmark.bubble", description: Text(verbatim: failure.words))
    }
}

/// Why this sign-in isn't kept for next time, over what's open, with ✕ to dismiss it.
package struct SessionNotKeptNote: View {
    package let reason: String
    package let dismiss: () -> Void

    package init(reason: String, dismiss: @escaping () -> Void) {
        self.reason = reason
        self.dismiss = dismiss
    }

    package var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text("Your sign-in couldn't be saved on this device (\(reason)). You'll sign in again next time.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, Spacing.medium)
        .padding(.vertical, Spacing.small)
        .glassEffect(in: .rect(cornerRadius: Corner.panel))
        .padding(.horizontal, Spacing.large)
        .padding(.top, Spacing.small)
    }
}
