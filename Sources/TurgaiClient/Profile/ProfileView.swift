import ComposableArchitecture
import SwiftUI

/// The signed-in person's profile: their initial on a stamp of their messages' yellow and their
/// name; what's remembered about them, and Forget Everything…, which asks again; Sign Out. Whatever
/// shows it closes it as they sign out, by `signedOut`. While it's open, what's remembered stays
/// current.
@ViewAction(for: ProfileFeature.self)
package struct ProfileView: View {
    @Bindable package var store: StoreOf<ProfileFeature>
    /// They signed out: what shows it closes it.
    let signedOut: () -> Void

    package init(store: StoreOf<ProfileFeature>, signedOut: @escaping () -> Void) {
        self.store = store
        self.signedOut = signedOut
    }

    package var body: some View {
        Form {
            Section {
                ProfileHeading(initial: store.initial, name: store.name)
                Button("Sign Out") { send(.signOutTapped) }
            }
            Section {
                Toggle("Remember what I say", isOn: $store.remembers.sending(\.view.rememberingToggled))
                    .disabled(!store.canSwitchRemembering)
                if let problem = store.problem { ErrorMessage(problem) }
                MemoryContent(shown: store.memoryShown)
                Button("Forget Everything…", role: .destructive) { send(.forgetTapped) }
                    .disabled(!store.canForget)
            } header: {
                Text("Remembered About You")
            } footer: {
                Text("Off, nothing new is remembered. What is stays until you forget it.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Profile")
        .alert($store.scope(\.$alert, action: \.alert))
        .onChange(of: store.isSignedIn) { _, isSignedIn in
            if !isSignedIn { signedOut() }
        }
    }
}

/// Who they are: their initial on a stamp, and their name as the window's headline.
private struct ProfileHeading: View {
    @ScaledMetric(relativeTo: .largeTitle) private var avatar = Size.avatar
    package let initial: String
    package let name: String

    package var body: some View {
        HStack(spacing: Spacing.large) {
            Text(initial)
                .font(.largeTitle.weight(.heavy))
                .foregroundStyle(Color.inkOnSignal)
                .frame(width: avatar, height: avatar)
                .background(StampBackground(color: .bubbleYours, lean: Lean(degrees: 4)))
            Text(name)
                .font(.title2.weight(.heavy).width(.condensed))
                .tracking(-0.3)
                .lineLimit(1)
                .foregroundStyle(.primary)
        }
    }
}

/// What's remembered about them, a line for each name, under the names it's under; or why there's
/// nothing to show. Above it, the switch that has what they say remembered or not; Forget
/// What's remembered about them, a row for each name, under the names it's under; or why there's
/// nothing to show.
private struct MemoryContent: View {
    let shown: ProfileFeature.MemoryShown

    var body: some View {
        switch shown {
        case .reading:
            ProgressView()
        case .lines(let lines):
            ForEach(lines) { (line: ProfileFeature.MemoryLine) in
                MemoryLineView(line: line).transition(.opacity)
            }
        case .note(let note):
            Text(note).foregroundStyle(.secondary)
        }
    }
}

/// A remembered name, set in by how far under the person it is: what was said for it after it,
/// or the name alone when it only groups the ones under it.
private struct MemoryLineView: View {
    package let line: ProfileFeature.MemoryLine

    package var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text(line.name)
                .font(.body.weight(.semibold))
                .foregroundStyle(line.said == nil ? Color.primary : Color.secondary)
            if let said = line.said {
                Text(said)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
            }
        }
        .padding(.leading, CGFloat(line.depth) * Spacing.large)
    }
}
