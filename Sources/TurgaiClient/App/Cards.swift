import SwiftUI

/// The glass card for the screens before the chat: which server, waiting for it, and signing in.
package struct CardView: View {
    package struct Presentation: Equatable {
        let card: AppFeature.Card
        /// Why the address written isn't one, when it isn't.
        let addressNotice: String?

        package init(card: AppFeature.Card, addressNotice: String?) {
            self.card = card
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
        Group {
            switch presentation.card {
            case .address:
                AddressView(address: $address, notice: presentation.addressNotice, connect: actions.connect)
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
        .padding(Spacing.page)
        .glassEffect(.regular, in: .rect(cornerRadius: Corner.card))
    }
}

/// Which server to talk to, written once: the card's content, for an app with no server of its own.
private struct AddressView: View {
    @ScaledMetric(relativeTo: .largeTitle) private var avatar = Size.avatar
    @ScaledMetric(relativeTo: .body) private var width = Size.card
    @Binding var address: String
    /// Why what was written isn't an address.
    let notice: String?
    let connect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Image.skylark
                .resizable()
                .scaledToFit()
                .frame(width: avatar, height: avatar)
                .foregroundStyle(Color.turgaiAccent)
            Text("Your Turgai")
                .font(.largeTitle.weight(.heavy))
                .foregroundStyle(Color.turgaiInk)
            Text("Where it answers: a Mac, a Pi, or a server of yours.")
                .font(.title3)
                .foregroundStyle(Color.turgaiMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let notice {
                Text(notice)
                    .font(.callout)
                    .foregroundStyle(Color.turgaiAccent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("turgai.local:3333", text: $address)
                .textContentType(.URL)
                .typedVerbatim()
                #if os(iOS)
                    .keyboardType(.URL)
                #endif
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .onSubmit(connect)
            Button("Connect", action: connect)
                .buttonStyle(.glassProminent)
                .tint(.turgaiAccent)
                .controlSize(.large)
                .disabled(address.isEmpty)
        }
        .frame(maxWidth: width, alignment: .leading)
    }
}

/// Signs in to the server, or creates a chat account there: the card's content.
private struct LoginView: View {
    @ScaledMetric(relativeTo: .largeTitle) private var avatar = Size.avatar
    @ScaledMetric(relativeTo: .body) private var width = Size.card
    @Binding var form: AppFeature.LoginForm
    let submit: () -> Void
    let switchMode: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Image.skylark
                .resizable()
                .scaledToFit()
                .frame(width: avatar, height: avatar)
                .foregroundStyle(Color.turgaiAccent)
            Text(form.title)
                .font(.largeTitle.weight(.heavy))
                .foregroundStyle(Color.turgaiInk)
                .contentTransition(.opacity)
            if let notice = form.notice {
                Text(notice.text)
                    .font(.callout)
                    .foregroundStyle(Color.turgaiAccent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LoginFields(
                username: $form.username, password: $form.password, passwordAgain: $form.passwordAgain,
                mode: form.mode, submit: submit)
            LoginActions(
                title: form.title, switchPrompt: form.switchPrompt, isSubmitting: form.isSubmitting,
                isFilled: form.isFilled, submit: submit, switchMode: switchMode)
        }
        .frame(maxWidth: width, alignment: .leading)
        .animation(.smooth, value: form.mode)
    }
}

/// Shown until the chat is ready: a bold statement, and the next step; another server can be chosen
/// instead of one it was told the address of. The card's content.
private struct WaitingView: View {
    @ScaledMetric(relativeTo: .largeTitle) private var avatar = Size.avatar
    @ScaledMetric(relativeTo: .body) private var width = Size.card
    let waiting: AppFeature.Waiting
    let openSetup: () -> Void
    let changeServer: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Image.skylark
                .resizable()
                .scaledToFit()
                .frame(width: avatar, height: avatar)
                .foregroundStyle(Color.turgaiAccent)
            Text(waiting.title)
                .font(.largeTitle.weight(.heavy))
                .foregroundStyle(Color.turgaiInk)
                .contentTransition(.opacity)
            Text(waiting.message)
                .font(.title3)
                .foregroundStyle(Color.turgaiMuted)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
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
        .frame(maxWidth: width, alignment: .leading)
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
        VStack(alignment: .leading, spacing: Spacing.medium) {
            TextField("Username", text: $username)
                .textContentType(.username)
                .typedVerbatim()
            SecureField("Password", text: $password)
                .textContentType(mode == .register ? .newPassword : .password)
            if mode == .register {
                SecureField("Password again", text: $passwordAgain)
                    .textContentType(.newPassword)
                Text("Letters, numbers, dots, dashes, or underscores. A password of at least 12 characters.")
                    .font(.caption)
                    .foregroundStyle(Color.turgaiMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .textFieldStyle(.roundedBorder)
        .controlSize(.large)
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
        HStack(spacing: Spacing.large) {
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
