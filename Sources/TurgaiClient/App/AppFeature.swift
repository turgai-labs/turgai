import ComposableArchitecture
import Foundation
import OSLog
import SwiftUI
import TurgaiDesign
import TurgaiModels

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// Waits for the local server to be running and set up, signs in, then runs the chat.
/// What the app does that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "app")

@Reducer
package struct AppFeature {
    package init() {}

    package enum Connection: Equatable, Sendable {
        case checking
        /// Nothing answers yet: the server is still starting, or it stopped.
        case unreachable
        /// The server runs, but onboarding hasn't finished.
        case setupPending
        case ready
        /// It answered something this app can't read, as a server newer than the app might.
        case failed(ScreenFailure)
    }

    /// The server the app talks to: one it runs itself, or one it's told the address of.
    package enum Server: Equatable, Sendable {
        case own(ServerAddress)
        case elsewhere(ServerAddress)

        package var address: ServerAddress {
            switch self {
            case .own(let address), .elsewhere(let address): address
            }
        }
    }

    /// Waiting for the server: whose it is, and how it answers so far.
    package struct Waiting: Equatable, Sendable {
        package let connection: Connection
        package let server: Server

        /// What the waiting card says first.
        package var title: String {
            switch (connection, server) {
            case (.checking, _): "Looking for Turgai"
            case (.unreachable, .own): "Turgai is starting"
            case (.unreachable, .elsewhere): "Turgai doesn't answer"
            case (.setupPending, _), (.ready, _): "Almost there"
            case (.failed, _): "Turgai answers something this app can't read"
            }
        }

        /// What the waiting card says next.
        package var message: String {
            switch (connection, server) {
            case (.checking, .own): "One moment."
            case (.checking, .elsewhere(let address)): "At \(address.shown)."
            case (.unreachable, .own):
                "I'll open the chat as soon as it answers. If it stopped, the menu bar says why."
            case (.unreachable, .elsewhere(let address)):
                "Nothing answers at \(address.shown) yet. I'll ask again when you're back here, or choose another server."
            case (.setupPending, .own), (.ready, .own):
                "Finish setting up in your browser: an account, a model, and storage. I'll open the chat when you're done."
            case (.setupPending, .elsewhere(let address)), (.ready, .elsewhere(let address)):
                "Finish setting up Turgai in a browser at \(address.shown): an account, a model, and storage. I'll open the chat when you're done."
            case (.failed(let failure), _):
                "\(failure.words) Updating this app, or the server, may help."
            }
        }

        /// Whether another server can be chosen instead: one only it was told the address of.
        package var canChangeServer: Bool {
            if case .elsewhere = server { true } else { false }
        }
    }

    package enum Account: Equatable, Sendable {
        /// The keychain hasn't been read yet.
        case unknown
        case signedOut
        case signedIn
    }

    package struct LoginForm: Equatable, Sendable {
        package enum Mode: Equatable, Sendable {
            case signIn
            /// Create a chat account, then sign in to it.
            case register
        }

        package enum Progress: Equatable, Sendable {
            case editing
            case submitting
        }

        /// Why the form is shown, or what went wrong.
        package enum Notice: Equatable, Sendable {
            case sessionEnded
            /// The sign-in kept on this device couldn't be read.
            case keptSessionUnreadable
            /// Signed out here, but the sign-in kept on this device couldn't be removed, and why.
            case keptSessionNotRemoved(String)
            case invalidCredentials
            case invalidUsername
            case weakPassword
            /// The new password typed twice, differently.
            case passwordsDiffer
            /// The server refused a registration that passed the rules below.
            case usernameUnavailable
            case unavailable(String)

            package var text: String {
                switch self {
                case .sessionEnded: "Your session ended. Sign in again."
                case .keptSessionUnreadable: "Your saved sign-in couldn't be read. Sign in again."
                case .keptSessionNotRemoved(let reason):
                    "Your saved sign-in couldn't be removed from this device (\(reason)), so it may sign you in again next time."
                case .invalidCredentials: "That username and password didn't match."
                case .invalidUsername: "Choose a username of 3 to 64 letters, numbers, dots, dashes, or underscores."
                case .weakPassword: "Choose a password with at least 12 characters."
                case .passwordsDiffer: "The two passwords differ. Type the same password in both."
                case .usernameUnavailable: "Turgai couldn't create that account. The username may be taken."
                case .unavailable(let reason): "Turgai didn't answer (\(reason)). Try again in a moment."
                }
            }
        }

        package var mode = Mode.signIn
        package var username = ""
        package var password = ""
        /// A new password typed again, when creating an account.
        package var passwordAgain = ""
        package var progress = Progress.editing
        package var notice: Notice?

        /// What the form is called, and what its button says.
        package var title: String {
            switch mode {
            case .signIn: "Sign in"
            case .register: "Create account"
            }
        }

        /// The mode the form switches to.
        package var otherMode: Mode {
            switch mode {
            case .signIn: .register
            case .register: .signIn
            }
        }

        /// What the button that switches the mode says.
        package var switchPrompt: String {
            switch mode {
            case .signIn: "Create an account"
            case .register: "I have an account"
            }
        }

        package var isSubmitting: Bool { progress == .submitting }

        /// A username and a password are typed, and a new password typed again.
        package var isFilled: Bool {
            switch mode {
            case .signIn: !username.isEmpty && !password.isEmpty
            case .register: !username.isEmpty && !password.isEmpty && !passwordAgain.isEmpty
            }
        }

        /// What the server would refuse in a registration, checked first so the message is precise.
        /// Mirrors `TurgaiAuth`'s rules; keep them in step.
        package var registrationProblem: Notice? {
            let allowed = CharacterSet(
                charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.")
            if !(3...64).contains(username.count)
                || !username.unicodeScalars.allSatisfy(allowed.contains)
            {
                return .invalidUsername
            }
            if password.count < 12 { return .weakPassword }
            if password != passwordAgain { return .passwordsDiffer }
            return nil
        }
    }

    /// What the window shows: the chat, or a card before it.
    package enum Screen: Equatable {
        case card(Card)
        case chat
    }

    package enum Card: Equatable {
        /// Which server to talk to, before any is chosen.
        case address
        case waiting(Waiting)
        case login
    }

    @ObservableState
    package struct State: Equatable {
        /// The server it talks to: none until it's chosen, unless the app comes with its own.
        package var server: Server?
        /// The server's address as it's being written, before one is chosen.
        package var address = ""
        /// Whether something's written to connect to.
        package var canConnect: Bool { !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        /// Why what was written isn't an address.
        package var addressNotice: String?
        package var connection = Connection.checking
        package var account = Account.unknown
        package var login = LoginForm()
        package var sidebar: SidebarFeature.State = .init()
        package var chat: ChatFeature.State = .init()
        /// The call held in the open conversation, if one is.
        package var call = CallFeature.State()
        package var objects = ObjectsFeature.State()
        /// The space's pages.
        package var pages = PagesFeature.State()
        /// The page open: beside the spaces in place of the conversation on a Mac, over them on a
        /// phone; none while it's the conversation that's open.
        @Presents package var openPage: PageFeature.State?
        /// Who's signed in, and what's remembered about them.
        package var profile = ProfileFeature.State()
        /// What waits for their answer in their spaces.
        package var requests = RequestsFeature.State()
        /// The window's panel of spaces and their conversations.
        package var showsSidebar = true
        /// Which side is on top where the spaces and the conversation don't fit side by side: the
        /// conversation, once one's open.
        package var compactColumn = NavigationSplitViewColumn.sidebar
        /// The conversation key, where the spaces and the conversation don't fit side by side.
        package var key = ConversationKeyFeature.State()
        /// How the call stands: its line and the bot's voice, and whether the bot's answering in the
        /// open conversation.
        package var callState: CallState {
            CallState(line: call.line, voice: call.voice, reply: chat.open?.turn == nil ? .none : .running)
        }
        /// Whether the account is up, over everything, where it's shown as a sheet.
        package var accountShown = false
        /// Why this sign-in isn't kept for next time, until it's dismissed: none while it is.
        package var sessionNotKept: String?

        /// What the View menu's item for the conversations panel says.
        package var sidebarCommand: String { showsSidebar ? "Hide Conversations" : "Show Conversations" }
        /// What the View menu's item for the objects panel says.

        package var screen: Screen {
            guard let server else { return .card(.address) }
            return switch (connection, account) {
            case (.ready, .signedIn): .chat
            case (.ready, .signedOut): .card(.login)
            case (.ready, .unknown): .card(.waiting(Waiting(connection: .checking, server: server)))
            case (let connection, _): .card(.waiting(Waiting(connection: connection, server: server)))
            }
        }
    }

    package enum Action: BindableAction, ViewAction {
        case binding(BindingAction<State>)
        case checked(Connection)
        /// This Mac's own Turgai listens now: it's asked.
        case serverListening
        /// The session kept from last time signed in with again, on the server it's on; none when
        /// none was kept, or it ran out.
        case restored(ServerAddress?)
        /// The kept session couldn't be read: they sign in again.
        case keptSessionUnreadable
        /// The kept session couldn't be removed, and why.
        case keptSessionNotRemoved(String)
        case submitFinished(Result<SignedIn, AccountError>)
        /// The session ended without them signing out: the server refused it, or it ran out.
        case sessionEnded
        case sidebar(SidebarFeature.Action)
        case chat(ChatFeature.Action)
        case call(CallFeature.Action)
        case key(ConversationKeyFeature.Action)
        case objects(ObjectsFeature.Action)
        case pages(PagesFeature.Action)
        /// The open page closed: what it shows is no longer followed.
        case pageClosed
        case openPage(PresentationAction<PageFeature.Action>)
        case profile(ProfileFeature.Action)
        case requests(RequestsFeature.Action)
        case view(View)

        @CasePathable
        package enum View {
            /// The window appeared: read the saved session and start watching the server.
            case appeared
            /// The app is active, or isn't: active again, its server is asked again, as someone may
            /// have finished setting it up, or started it.
            case scenePhaseChanged(ScenePhase)
            /// The note that it isn't kept, dismissed.
            case sessionNotKeptDismissed
            /// The written address submitted, to talk to the server there.
            case addressSubmitted
            /// Another server to be chosen, in place of the one it was told the address of.
            case changeServerTapped
            case openSetupTapped
            case modeChanged(LoginForm.Mode)
            case submitTapped
            /// The page at `address` opened from its tile.
            case pageOpened(PageAddress)
            case sidebarToggled
            /// A conversation picked in the sidebar: it opens, on top where only one side fits.
            case conversationTapped(ConversationID)
            /// Which side is on top where only one fits, as the split view says.
            case compactColumnChanged(NavigationSplitViewColumn)
            /// The account shown as a sheet, or closed.
            case accountShown(Bool)
        }
    }

    private enum CancelID { case checking }

    @Dependency(\.auth) package var auth
    @Dependency(\.server) package var server
    @Dependency(\.serverChoice) package var serverChoice
    @Dependency(\.openURL) package var openURL

    package var body: some ReducerOf<Self> {
        CombineReducers {
            BindingReducer()
            features
            Reduce(relay)
                .ifLet(\.$openPage, action: \.openPage) {
                    PageFeature()
                }
            Reduce(connection)
            Reduce(account)
        }
        // Whoever's signed in: their spaces and conversations heard until they sign out, whatever
        // window shows.
        .onChange(of: \.account) { before, state in Self.accountChanged(from: before, to: state.account) }
        // The key told how the call stands, and whether a conversation's open to talk in.
        .onChange(of: \.call.line.isHeld) { _, state in Self.keyTold(callIn: state) }
        .onChange(of: \.chat.talkingIn) { _, state in Self.keyTold(conversationIn: state) }
        .onChange(of: \.compactColumn) { _, state in Self.keyTold(spacesIn: state) }
    }

    /// The key told whether the spaces are on top, in `state`.
    private static func keyTold(spacesIn state: State) -> Effect<Action> {
        .send(.key(.spacesAre(state.compactColumn == .sidebar ? .onTop : .behind)))
    }

    /// The key told how the call stands in `state`.
    private static func keyTold(callIn state: State) -> Effect<Action> {
        .send(.key(.callIs(state.call.line.isHeld ? .held : .none)))
    }

    /// The key told whether a conversation's open to talk in, in `state`.
    private static func keyTold(conversationIn state: State) -> Effect<Action> {
        .send(.key(.conversationIs(state.chat.talkingIn == nil ? .none : .open)))
    }

    /// What someone signing in or out tells the sidebar.
    private static func accountChanged(from before: Account, to after: Account) -> Effect<Action> {
        switch (before, after) {
        case (_, .signedIn):
            .send(.sidebar(.signedIn))
        case (.signedIn, _):
            .send(.sidebar(.signedOut))
        case (_, .signedOut), (_, .unknown):
            .none
        }
    }

    /// The app's own features, each on its part of the state.
    private var features: some ReducerOf<Self> {
        CombineReducers {
            Scope(\.sidebar, action: \.sidebar) { SidebarFeature() }
            Scope(\.chat, action: \.chat) { ChatFeature() }
            Scope(\.call, action: \.call) { CallFeature() }
            Scope(\.key, action: \.key) { ConversationKeyFeature() }
            Scope(\.objects, action: \.objects) { ObjectsFeature() }
            Scope(\.pages, action: \.pages) { PagesFeature() }
            Scope(\.profile, action: \.profile) { ProfileFeature() }
            Scope(\.requests, action: \.requests) { RequestsFeature() }
        }
    }

    /// What `action` does to the app beyond its features' own: what one says to another.
    private func relay(_ state: inout State, _ action: Action) -> Effect<Action> {
        switch action {
        // The sidebar says what the chat shows; the chat's connection being open again, what the
        // profile reads again.
        case .sidebar(.delegate(.open(let id, let space))):
            // Opened in place of a page; a call is held in one conversation, so it ends as another opens.
            state.openPage = nil
            let ending = id == state.chat.open?.id ? .none : endingCall(state)
            return .merge(ending, .send(.chat(.open(id, in: space))))
        case .sidebar(.delegate(.close(let space))):
            return .merge(endingCall(state), .send(.chat(.close(in: space))))
        // The space the sidebar shows: its objects and pages followed; none while it shows none.
        case .sidebar(.delegate(.shownSpaceChanged(let space))):
            return .merge(.send(.objects(.spaceChanged(space))), .send(.pages(.spaceChanged(space))))
        // What waits for an answer is followed in each of their spaces, as their spaces are now.
        case .sidebar(.delegate(.spacesChanged(let spaces))):
            return .send(.requests(.spacesChanged(spaces)))
        case .sidebar(.delegate(.spaceChanged(let space))):
            // Another space: its conversation is what's open, not the last one's page.
            state.openPage = nil
            return .send(.chat(.spaceChanged(space)))

        case .view(.conversationTapped), .view(.compactColumnChanged), .view(.accountShown),
            .sidebar(.delegate(.chosen)), .sidebar(.delegate(.switchedSpace)):
            return arrange(&state, action)

        case .view(.pageOpened(let address)):
            // The page that's open already stays as it is.
            guard state.openPage?.address != address else { return .none }
            state.openPage = PageFeature.State(address: address)
            return .send(.openPage(.presented(.view(.follow))))
        case .pageClosed:
            state.openPage = nil
            return .none
        case .profile(.delegate(.signOut)):
            guard case .signedIn = state.account else { return .none }
            return signOut(&state, notice: nil)

        // ＋ in the chat: the sidebar starts a conversation in the shown space, and opens it.
        case .chat(.delegate(.newConversation)):
            return .send(.sidebar(.startConversation))
        // The chat's call button: a call in the open conversation starts, or the one held ends.
        case .chat(.delegate(.callTapped)):
            return calling(state)
        // What the key asks for.
        case .key(.delegate(let asked)):
            switch asked {
            case .openLatest: return .send(.sidebar(.openLatest))
            case .startCall: return startingCall(state)
            case .endCall: return endingCall(state)
            case .bringUp: return .send(.chat(.broughtUp(.keySheet)))
            case .putAway: return .send(.chat(.putAway))
            }

        // The open page's object was removed: it closes, and the conversation is what's open.
        case .openPage(.presented(.removed)):
            state.openPage = nil
            return .none

        default:
            return .none
        }
    }

    /// What `action` does to the server: its address, whether it answers, and the window around it.
    private func connection(_ state: inout State, _ action: Action) -> Effect<Action> {
        switch action {
        case .view(.sidebarToggled):
            state.showsSidebar.toggle()
            return .none

        case .view(.appeared):
            return .merge(
                .run { send in
                    do {
                        await send(.restored(try await auth.restore()))
                    } catch {
                        log.error("The kept session couldn't be read: \(error, privacy: .public)")
                        await send(.keptSessionUnreadable)
                    }
                },
                // A session that ends without them signing out: they're asked to sign in again.
                .run { send in
                    for await session in await auth.sessions() where session == nil {
                        await send(.sessionEnded)
                    }
                },
                state.server.map { check($0.address) } ?? .none
            )

        case .view(.addressSubmitted):
            guard let address = ServerAddress(written: state.address) else {
                state.addressNotice = "That isn't an address. Write it as a server answers at, like turgai.local:3333."
                return .none
            }
            state.server = .elsewhere(address)
            state.addressNotice = nil
            return .merge(.run { _ in serverChoice.save(address) }, check(address))

        case .view(.changeServerTapped):
            // Before signing in: a server signed in to is left by signing out.
            guard case .elsewhere(let address) = state.server else { return .none }
            if case .signedIn = state.account { return .none }
            state.server = nil
            state.address = address.shown
            state.connection = .checking
            return .merge(.cancel(id: CancelID.checking), .run { _ in serverChoice.clear() })

        case .checked(let connection):
            state.connection = connection
            return .none

        case .view(.scenePhaseChanged(let phase)):
            guard phase == .active, let server = state.server else { return .none }
            return check(server.address)

        case .serverListening:
            guard let server = state.server else { return .none }
            return check(server.address)

        default:
            return .none
        }
    }

    /// What `action` does to the account: the kept session, signing in and out.
    private func account(_ state: inout State, _ action: Action) -> Effect<Action> {
        switch action {
        case .restored(let server):
            guard let server else {
                state.account = .signedOut
                return clearSession()
            }
            state.account = .signedIn
            // A session says which server it's on, when none was chosen yet.
            var watching = Effect<Action>.none
            if state.server == nil {
                state.server = .elsewhere(server)
                watching = .merge(check(server), .run { _ in serverChoice.save(server) })
            }
            // The app's one connection, open while they're signed in, whatever window shows.
            return .merge(watching, .send(.chat(.connect)))

        case .keptSessionUnreadable:
            // Let go of, so it isn't read again: they sign in again.
            state.account = .signedOut
            state.login = LoginForm(notice: .keptSessionUnreadable)
            return clearSession()

        case .view(.sessionNotKeptDismissed):
            state.sessionNotKept = nil
            return .none

        case .keptSessionNotRemoved(let reason):
            guard state.account == .signedOut else { return .none }
            state.login.notice = .keptSessionNotRemoved(reason)
            return .none

        case .view(.openSetupTapped):
            guard let address = state.server?.address else { return .none }
            return .run { _ in await openURL(address.url) }

        case .view(.modeChanged(let mode)):
            state.login.mode = mode
            state.login.notice = nil
            return .none

        case .view(.submitTapped):
            guard let address = state.server?.address, state.account == .signedOut, state.login.progress == .editing,
                state.login.isFilled
            else { return .none }
            if state.login.mode == .register, let problem = state.login.registrationProblem {
                state.login.notice = problem
                return .none
            }
            state.login.progress = .submitting
            state.login.notice = nil
            return .run {
                [
                    mode = state.login.mode, username = state.login.username,
                    password = state.login.password, passwordAgain = state.login.passwordAgain
                ] send in
                do {
                    let signedIn =
                        switch mode {
                        case .signIn: try await auth.signIn(address, username, password)
                        case .register: try await auth.register(address, username, password, passwordAgain)
                        }
                    await send(.submitFinished(.success(signedIn)))
                } catch let error as AccountError {
                    await send(.submitFinished(.failure(error)))
                } catch {
                    await send(.submitFinished(.failure(.unavailable(error.localizedDescription))))
                }
            }

        case .submitFinished(.success(let signedIn)):
            state.account = .signedIn
            state.login = LoginForm()
            // Not kept, they sign in again next launch, and are told so.
            state.sessionNotKept = signedIn.notKept
            return .send(.chat(.connect))

        case .submitFinished(.failure(let error)):
            state.login.progress = .editing
            state.login.password = ""
            state.login.passwordAgain = ""
            state.login.notice =
                switch (error, state.login.mode) {
                case (.rejected, .signIn): .invalidCredentials
                case (.rejected, .register): .usernameUnavailable
                case (.unavailable(let reason), _): .unavailable(reason)
                }
            return .none

        case .sessionEnded:
            guard state.account == .signedIn else { return .none }
            return signOut(&state, notice: .sessionEnded)

        default:
            return .none
        }
    }

    /// The call held ends: nothing while none is.
    private func endingCall(_ state: State) -> Effect<Action> {
        state.call.line.isHeld ? .send(.call(.end)) : .none
    }

    /// A call in the open conversation starts, while one can be said in it and none's held.
    private func startingCall(_ state: State) -> Effect<Action> {
        guard !state.call.line.isHeld, let conversation = state.chat.talkingIn else { return .none }
        return .send(.call(.start(conversation)))
    }

    /// A call in the open conversation starts, while one can be said in it; or the one held ends.
    private func calling(_ state: State) -> Effect<Action> {
        if state.call.line.isHeld { return .send(.call(.end)) }
        guard let conversation = state.chat.talkingIn else { return .none }
        return .send(.call(.start(conversation)))
    }

    /// Which side is on top, where only one fits, and what's over them, as `action` moves them.
    private func arrange(_ state: inout State, _ action: Action) -> Effect<Action> {
        switch action {
        case .view(.conversationTapped(let id)):
            return .send(.sidebar(.open(id)))
        case .view(.compactColumnChanged(let column)):
            state.compactColumn = column
            // Back at the spaces' side, the conversation's out of sight.
            return column == .sidebar ? .send(.chat(.putAway)) : .none
        case .view(.accountShown(let shown)):
            state.accountShown = shown
            return .send(.profile(shown ? .shown : .hidden))
        // A conversation they asked for, or started, is open: it's on top.
        case .sidebar(.delegate(.chosen)):
            state.compactColumn = .detail
            return .send(.chat(.broughtUp(.column)))
        // Another space: its spaces' side first.
        case .sidebar(.delegate(.switchedSpace)):
            state.compactColumn = .sidebar
            return .merge(.send(.chat(.putAway)), .send(.key(.reset)))
        default:
            return .none
        }
    }

    /// Signed out: the login form again, saying `notice`, and nothing of the person's kept.
    private func signOut(_ state: inout State, notice: LoginForm.Notice?) -> Effect<Action> {
        state.account = .signedOut
        state.login = LoginForm(notice: notice)
        state.profile = ProfileFeature.State()
        state.openPage = nil
        state.sessionNotKept = nil
        state.compactColumn = .sidebar
        state.accountShown = false
        state.key = ConversationKeyFeature.State()
        return .merge(endingCall(state), .send(.chat(.disconnect)), clearSession())
    }

    /// The session let go of, and no longer kept: one that can't be removed is said, as it's signed
    /// in with next launch.
    private func clearSession() -> Effect<Action> {
        .run { send in
            do {
                try await auth.signOut()
            } catch {
                log.error("The kept session wasn't let go of: \(error, privacy: .public)")
                await send(.keptSessionNotRemoved(error.localizedDescription))
            }
        }
    }

    /// `address`'s server asked, once, whether it answers and is set up: asked again as something
    /// happens that may change it, never on a timer.
    private func check(_ address: ServerAddress) -> Effect<Action> {
        .run { send in
            let connection: Connection
            do {
                connection =
                    switch try await server.status(address).setup {
                    case .complete: .ready
                    case .pending: .setupPending
                    }
            } catch {
                connection =
                    switch Failure(error) {
                    case .disconnected: .unreachable
                    case .screen(let failure): .failed(failure)
                    }
            }
            await send(.checked(connection))
        }
        .cancellable(id: CancelID.checking, cancelInFlight: true)
    }
}

extension AppFeature.State {
    /// The app's first state, talking to `server`, or, with none, to the server it's told.
    package init(server: AppFeature.Server?) {
        self.server = server
    }
}

extension AppFeature {
    /// The app's store, from its first state.
    @MainActor
    package static func store(server: Server?) -> StoreOf<AppFeature> {
        Store(initialState: State(server: server)) {
            AppFeature()
        } withDependencies: {
            prepare(&$0)
        }
    }

    /// What the app needs from the system as it runs, beyond the dependencies' own live values.
    package static func prepare(_ dependencies: inout DependencyValues) {
        // SwiftUI's openURL opens nothing outside a view, so the system is asked itself.
        dependencies.openURL = OpenURLEffect { url in
            await MainActor.run {
                #if os(macOS)
                    NSWorkspace.shared.open(url)
                #else
                    UIApplication.shared.open(url)
                    return true
                #endif
            }
        }
    }
}
