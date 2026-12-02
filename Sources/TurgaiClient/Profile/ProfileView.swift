import ComposableArchitecture
import SwiftUI
import TurgaiDesign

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
    package let initial: String
    package let name: String

    package var body: some View {
        // As a space heads its settings: the stamp, and the name beside it.
        Inline(.items) {
            PersonMark(initial: initial, scale: .heading)
            Text(name)
                .font(.heading)
                .lineLimit(1)
                .foregroundStyle(.primary)
        }
    }
}

/// What's remembered about them, a line for each name, under the names it's under; or why there's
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
            Text(note).font(.support).foregroundStyle(.secondary)
        }
    }
}

/// A remembered name, set in by how far under the person it is: what was said for it after it,
/// or the name alone when it only groups the ones under it.
private struct MemoryLineView: View {
    package let line: ProfileFeature.MemoryLine

    package var body: some View {
        // A name that groups others leads them; a name with what was said for it is its key, quiet,
        // before what was said.
        Inline(.labelled, alignment: .firstTextBaseline) {
            if let said = line.said {
                Text(line.name)
                    .font(.text)
                    .foregroundStyle(.secondary)
                Text(said)
                    .font(.text)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
            } else {
                Text(line.name)
                    .font(.strong)
                    .foregroundStyle(.primary)
            }
        }
        .outlined(depth: line.depth)
    }
}
