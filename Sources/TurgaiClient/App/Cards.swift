import ComposableArchitecture
import SwiftUI
import TurgaiDesign

/// The server, as its card shows it: the address to write, while none's chosen; or waiting for it.
@ViewAction(for: ServerFeature.self)
package struct ServerCard: View {
    @Bindable package var store: StoreOf<ServerFeature>

    package init(store: StoreOf<ServerFeature>) {
        self.store = store
    }

    package var body: some View {
        switch store.card {
        case .address:
            AddressView(
                address: $store.address, notice: store.addressNotice, readiness: store.addressReadiness,
                connect: { send(.addressSubmitted) })
        case .waiting(let waiting):
            WaitingView(
                waiting: waiting, openSetup: { send(.openSetupTapped) }, changeServer: { send(.changeServerTapped) })
        }
    }
}

/// Which server to talk to, written once: the card's content, for an app with no server of its own.
/// What it is; the address, and why the last didn't work; connecting.
private struct AddressView: View {
    @Binding var address: String
    let notice: String?
    let readiness: Readiness
    let connect: () -> Void

    var body: some View {
        CardColumn {
            CardHead(title: "Your Turgai", line: "Where it answers: a Mac, a Pi, or a server of yours.")
            Column(.labelled) {
                if let notice { ProblemText(notice) }
                LabelledField("Address") {
                    TextField("Address", text: $address, prompt: Text("turgai.local:3333"))
                        .textContentType(.URL)
                        .typedVerbatim()
                        #if os(iOS)
                            .keyboardType(.URL)
                        #endif
                        .onSubmit(connect)
                }
            }
            Button("Connect", action: connect)
                .buttonStyle(PrimaryPill())
                .disabled(readiness == .notYet)
        }
    }
}

/// Signs in to the server, or creates a chat account there: the card's content. What it is; the
/// fields, and why the last try didn't work; signing in, or switching to the other.
@ViewAction(for: SignIn.self)
package struct SignInForm: View {
    @Bindable package var store: StoreOf<SignIn>

    package init(store: StoreOf<SignIn>) {
        self.store = store
    }

    package var body: some View {
        CardColumn {
            CardHead(title: store.title, line: nil)
            Column(.labelled) {
                if let notice = store.notice { ProblemText(notice.text) }
                LoginFields(
                    username: $store.username, password: $store.password, passwordAgain: $store.passwordAgain,
                    mode: store.mode, submit: { send(.submitTapped) })
            }
            LoginActions(
                title: store.title, switchPrompt: store.switchPrompt, progress: store.progress,
                readiness: store.readiness, submit: { send(.submitTapped) }, switchMode: { send(.modeSwitched) })
        }
        .animation(.smooth, value: store.mode)
    }
}

/// Shown until the chat is ready: a bold statement, and the next step; another server can be chosen
/// instead of one it was told the address of. The card's content.
private struct WaitingView: View {
    let waiting: ServerFeature.Waiting
    let openSetup: () -> Void
    let changeServer: () -> Void

    var body: some View {
        CardColumn {
            CardHead(title: waiting.title, line: waiting.message)
            // What can be done: the next step, and choosing another server instead.
            Column(.items) {
                Group {
                    switch waiting.connection {
                    case .checking, .unreachable:
                        ProgressView()
                            .controlSize(.small)
                    case .failed:
                        EmptyView()
                    case .setupPending, .ready:
                        Button("Open setup", action: openSetup)
                            .buttonStyle(PrimaryPill())
                    }
                }
                .transition(.blurReplace)
                if waiting.canChangeServer {
                    Button("Change server", action: changeServer)
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.signalBlue)
                }
            }
        }
    }
}

/// Turgai's geometry: a canvas with a large coral circle and a yellow bar, for
/// the glass to sit on.
package struct ColorField: View {
    package init() {}

    package var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                Color.turgaiCanvas
                Circle()
                    .fill(Color.signalCoral)
                    .frame(width: size.height * 0.9)
                    .position(x: size.width * 0.82, y: size.height * 0.18)
                Rectangle()
                    .fill(Color.signalYellow)
                    .frame(width: size.width * 0.55, height: size.height * 0.16)
                    .rotationEffect(.degrees(-8))
                    .position(x: size.width * 0.22, y: size.height * 0.86)
            }
        }
        .ignoresSafeArea()
    }
}

/// The username and password, and what a new one needs. Typing changes only this.
private struct LoginFields: View {
    @Binding var username: String
    @Binding var password: String
    @Binding var passwordAgain: String
    let mode: SignIn.Mode
    let submit: () -> Void

    var body: some View {
        Column(.items) {
            LabelledField("Username") {
                TextField("Username", text: $username, prompt: Text("")).textContentType(.username).typedVerbatim()
            }
            LabelledField("Password") {
                SecureField("Password", text: $password, prompt: Text(""))
                    .textContentType(mode == .register ? .newPassword : .password)
            }
            if mode == .register {
                LabelledField(
                    "Password again",
                    note: "Letters, numbers, dots, dashes, or underscores. A password of at least 12 characters."
                ) {
                    SecureField("Password again", text: $passwordAgain, prompt: Text("")).textContentType(.newPassword)
                }
            }
        }
        .onSubmit(submit)
    }
}

/// Signing in or creating the account, and switching between the two.
private struct LoginActions: View {
    let title: String
    let switchPrompt: String
    let progress: SignIn.Progress
    /// Whether both a username and a password are typed.
    let readiness: Readiness
    let submit: () -> Void
    let switchMode: () -> Void

    var body: some View {
        // The card's main action across it, never squeezed; the switch to the other, under it.
        Column(.items, alignment: .center) {
            Button(action: submit) {
                if progress == .submitting {
                    ProgressView().controlSize(.small)
                } else {
                    Text(title)
                }
            }
            .buttonStyle(PrimaryPill())
            .disabled(progress == .submitting || readiness == .notYet)
            Button(switchPrompt, action: switchMode)
                .buttonStyle(.plain)
                .foregroundStyle(Color.signalBlue)
                .disabled(progress == .submitting)
        }
    }
}
