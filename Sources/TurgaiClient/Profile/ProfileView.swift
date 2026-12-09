import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The signed-in person's profile: their initial on a stamp of their messages' yellow and their
/// name; what's remembered about them, and Forget Everything…, which asks again; Sign Out. As they
/// sign out, it closes: the sheet or the window it's in. While it's open, what's remembered stays
/// current.
@ViewAction(for: ProfileFeature.self)
package struct ProfileView: View {
    @Bindable package var store: StoreOf<ProfileFeature>
    @Environment(\.dismiss) private var dismiss

    package init(store: StoreOf<ProfileFeature>) {
        self.store = store
    }

    package var body: some View {
        ScreenColumn {
            // Who they are.
            ProfileHeading(initial: store.initial, name: store.name)
            // What's remembered: whether it's remembered, what is, and forgetting it all.
            SectionTitle("Remembered About You")
            Row(
                "Remember what I say", detail: "Off, nothing new is remembered. What is stays until you forget it."
            ) {
                Toggle("Remember what I say", isOn: $store.remembers.sending(\.view.rememberingToggled))
                    .labelsHidden()
                    .disabled(!store.canSwitchRemembering)
            }
            Column(.groups) {
                if let problem = store.problem { ProblemText(problem) }
                MemoryContent(shown: store.memoryShown)
                Inline(.items) {
                    Button("Forget Everything…", role: .destructive) { send(.forgetTapped) }
                        .buttonStyle(.glass).foregroundStyle(.red)
                        .disabled(!store.canForget)
                }
            }
            // Talking with a bot: what speaking over it does.
            SectionTitle("Talking")
            SpeakingOverRow(speakingOver: $store.speakingOver.sending(\.view.speakingOverPicked))
            // Signing out, apart at the end.
            SectionTitle("Account")
            Inline(.items) { Button("Sign Out") { send(.signOutTapped) }.buttonStyle(.glass) }
        }
        .navigationTitle("Profile")
        .alert($store.scope(\.$alert, action: \.alert))
        .onChange(of: store.isSignedIn) { _, isSignedIn in
            if !isSignedIn { dismiss() }
        }
    }
}

/// Who they are: their initial on a stamp, and their name as the window's headline.
/// What speaking over a bot does while they talk with it, to choose.
private struct SpeakingOverRow: View {
    @Binding var speakingOver: SpeakingOver

    private var detail: String {
        switch speakingOver {
        case .interrupts: "It stops, and hears what you say at once."
        case .waits: "It finishes what it's saying, then hears what you said."
        }
    }

    var body: some View {
        Row("When I speak while it's answering", detail: detail) {
            Picker("When I speak while it's answering", selection: $speakingOver) {
                Text("It stops").tag(SpeakingOver.interrupts)
                Text("It finishes").tag(SpeakingOver.waits)
            }
            .labelsHidden()
        }
    }
}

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

/// What's remembered about them, each thing said under the names down to it; or why there's
/// nothing to show.
private struct MemoryContent: View {
    let shown: ProfileFeature.MemoryShown

    var body: some View {
        switch shown {
        case .reading:
            ProgressView()
        case .lines(let lines):
            FactList(lines.map { Fact($0.label, $0.said) })
        case .note(let note):
            Text(note).font(.support).foregroundStyle(.secondary)
        }
    }
}
