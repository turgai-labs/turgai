import SwiftUI
import TurgaiDesign

/// The glass card for the screens before the chat: which server, waiting for it, and signing in.
package struct CardView: View {
    package struct Presentation: Equatable {
        let card: AppFeature.Card
        /// Why the address written isn't one, when it isn't.
        let addressNotice: String?
        /// Whether something's written to connect to.
        let canConnect: Bool

        package init(card: AppFeature.Card, addressNotice: String?, canConnect: Bool) {
            self.card = card
            self.canConnect = canConnect
            self.addressNotice = addressNotice
        }
    }

    package struct Actions {
        let connect: () -> Void
        let openSetup: () -> Void
        let changeServer: () -> Void
        let submit: () -> Void
        let switchMode: (AppFeature.LoginForm.Mode) -> Void

        package init(
            connect: @escaping () -> Void, openSetup: @escaping () -> Void, changeServer: @escaping () -> Void,
            submit: @escaping () -> Void, switchMode: @escaping (AppFeature.LoginForm.Mode) -> Void
        ) {
            self.connect = connect
            self.openSetup = openSetup
            self.changeServer = changeServer
            self.submit = submit
            self.switchMode = switchMode
        }
    }

    /// The server's address as it's being written.
    @Binding var address: String
    @Binding var login: AppFeature.LoginForm
    let presentation: Presentation
    let actions: Actions

    package init(
        address: Binding<String>, login: Binding<AppFeature.LoginForm>, presentation: Presentation, actions: Actions
    ) {
        self._address = address
        self._login = login
        self.presentation = presentation
        self.actions = actions
    }

    package var body: some View {
        GlassCard {
            switch presentation.card {
            case .address:
                AddressView(
                    address: $address, notice: presentation.addressNotice, canConnect: presentation.canConnect,
                    connect: actions.connect
                )
                .transition(.blurReplace)
            case .waiting(let waiting):
                WaitingView(waiting: waiting, openSetup: actions.openSetup, changeServer: actions.changeServer)
                    .transition(.blurReplace)
            case .login:
                LoginView(
                    form: $login, submit: actions.submit, switchMode: { actions.switchMode(login.otherMode) }
                )
                .transition(.blurReplace)
            }
        }
    }
}

/// Which server to talk to, written once: the card's content, for an app with no server of its own.
/// What it is; the address, and why the last didn't work; connecting.
private struct AddressView: View {
    @Binding var address: String
    let notice: String?
    let canConnect: Bool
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
                .buttonStyle(.glassProminent)
                .tint(.turgaiAccent)
                .controlSize(.large)
                .disabled(!canConnect)
        }
    }
}

/// Signs in to the server, or creates a chat account there: the card's content. What it is; the
/// fields, and why the last try didn't work; signing in, or switching to the other.
private struct LoginView: View {
    @Binding var form: AppFeature.LoginForm
    let submit: () -> Void
    let switchMode: () -> Void

    var body: some View {
        CardColumn {
            CardHead(title: form.title, line: nil)
            Column(.labelled) {
                if let notice = form.notice { ProblemText(notice.text) }
                LoginFields(
                    username: $form.username, password: $form.password, passwordAgain: $form.passwordAgain,
                    mode: form.mode, submit: submit)
            }
            LoginActions(
                title: form.title, switchPrompt: form.switchPrompt, isSubmitting: form.isSubmitting,
                isFilled: form.isFilled, submit: submit, switchMode: switchMode)
        }
        .animation(.smooth, value: form.mode)
    }
}

/// Shown until the chat is ready: a bold statement, and the next step; another server can be chosen
/// instead of one it was told the address of. The card's content.
private struct WaitingView: View {
    let waiting: AppFeature.Waiting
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
                            .buttonStyle(.glassProminent)
                            .tint(.turgaiAccent)
                            .controlSize(.large)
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
    let mode: AppFeature.LoginForm.Mode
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
    let isSubmitting: Bool
    /// Whether both a username and a password are typed.
    let isFilled: Bool
    let submit: () -> Void
    let switchMode: () -> Void

    var body: some View {
        Inline(.items) {
            Button(action: submit) {
                if isSubmitting {
                    ProgressView().controlSize(.small)
                } else {
                    Text(title)
                }
            }
            .buttonStyle(.glassProminent)
            .tint(.turgaiAccent)
            .controlSize(.large)
            .disabled(isSubmitting || !isFilled)
            Button(switchPrompt, action: switchMode)
                .buttonStyle(.plain)
                .foregroundStyle(Color.signalBlue)
                .disabled(isSubmitting)
        }
    }
}
