import ComposableArchitecture
import Foundation
import SwiftUI
import Testing
import TurgaiDesign
import TurgaiModels

@testable import MacApp
@testable import TurgaiClient

/// Whoever signs in: in no space or conversation yet, and who they are, ada.
private func signedInWithNothingYet(_ dependencies: inout DependencyValues) {
    dependencies.server.me = { _ in Me(id: "account-ada", name: "ada") }
    dependencies.chat.events = { AsyncStream { _ in } }
    dependencies.chat.ask = { ask in
        switch ask {
        case .join(.spaces): .joined(LiveEvent(payload: .spaces(spaces: [])))
        case .join(.conversations): .joined(LiveEvent(payload: .conversations(conversations: [])))
        default: .ok
        }
    }
}

@MainActor
struct AppFeatureTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    @Test
    func signedInSessionEndsAtItsExpiry() async {
        let clock = TestClock()
        let session = Session(server: .onThisMac, token: "token", expiresAt: now.addingTimeInterval(60))
        let saved = LockIsolated<[Session]>([])
        let cleared = LockIsolated(0)
        let store = TestStore(
            initialState: AppFeature.State(
                server: .own(.onThisMac),
                account: .signedOut,
                login: AppFeature.LoginForm(username: "ada", password: "secret")
            )
        ) {
            AppFeature()
        } withDependencies: {
            $0.server.signIn = { _, _, _ in session }
            $0.sessions.save = { session in saved.withValue { $0.append(session) } }
            $0.sessions.clear = { cleared.withValue { $0 += 1 } }
            $0.chat.connect = { _ in AsyncThrowingStream { _ in } }
            $0.chat.disconnect = {}
            signedInWithNothingYet(&$0)
            $0.continuousClock = clock
            $0.date.now = now
        }

        await store.send(.view(.submitTapped)) {
            $0.login.progress = .submitting
        }
        await store.receive(\.submitFinished.success) {
            $0.account = .signedIn(session)
            $0.login = AppFeature.LoginForm()
        }
        #expect(saved.value == [session])
        await store.receive(\.chat.connect) { $0.chat.session = session }
        await store.receive(\.sidebar.signedIn) { $0.sidebar.session = session }
        await store.receive(\.profile.signedIn) { $0.profile.session = session }
        await store.receive(\.profile.meLoaded) { $0.profile.me = .loaded(Me(id: "account-ada", name: "ada")) }
        await store.receive(\.sidebar.loaded) {
            $0.sidebar.lists = .loaded(SidebarFeature.Lists(spaces: [], conversations: []))
        }
        await store.receive(\.profile.serverAnswers)

        await clock.advance(by: .seconds(60))
        await store.receive(\.sessionExpired) {
            $0.account = .signedOut
            $0.login = AppFeature.LoginForm(notice: .sessionEnded)
            $0.sidebar = SidebarFeature.State()
            $0.profile = ProfileFeature.State()
        }
        await store.receive(\.chat.disconnect) { $0.chat = ChatFeature.State() }
        await store.receive(\.sidebar.signedOut)
        #expect(cleared.value == 1)
    }

    /// A connection the server closes because it doesn't take the session, as when its account is
    /// gone: signed out, asked to sign in again, and not connected again.
    @Test
    func aSessionTheServerDoesntTakeAsksToSignInAgain() async {
        let clock = TestClock()
        let session = Session(server: .onThisMac, token: "token", expiresAt: now.addingTimeInterval(60))
        let (events, refusing) = AsyncThrowingStream.makeStream(of: LiveEvent.self)
        let connects = LockIsolated(0)
        let store = TestStore(
            initialState: AppFeature.State(
                server: .own(.onThisMac),
                account: .signedOut,
                login: AppFeature.LoginForm(username: "ada", password: "secret")
            )
        ) {
            AppFeature()
        } withDependencies: {
            $0.server.signIn = { _, _, _ in session }
            $0.sessions.save = { _ in }
            $0.sessions.clear = {}
            $0.chat.connect = { _ in
                connects.withValue { $0 += 1 }
                return events
            }
            $0.chat.disconnect = {}
            signedInWithNothingYet(&$0)
            $0.continuousClock = clock
            $0.date.now = now
        }

        await store.send(.view(.submitTapped)) {
            $0.login.progress = .submitting
        }
        await store.receive(\.submitFinished.success) {
            $0.account = .signedIn(session)
            $0.login = AppFeature.LoginForm()
        }
        await store.receive(\.chat.connect) { $0.chat.session = session }
        await store.receive(\.sidebar.signedIn) { $0.sidebar.session = session }
        await store.receive(\.profile.signedIn) { $0.profile.session = session }
        await store.receive(\.profile.meLoaded) { $0.profile.me = .loaded(Me(id: "account-ada", name: "ada")) }
        await store.receive(\.sidebar.loaded) {
            $0.sidebar.lists = .loaded(SidebarFeature.Lists(spaces: [], conversations: []))
        }
        await store.receive(\.profile.serverAnswers)

        refusing.finish(throwing: SessionRefused())
        await store.receive(\.chat.sessionRefused)
        await store.receive(\.sessionExpired) {
            $0.account = .signedOut
            $0.login = AppFeature.LoginForm(notice: .sessionEnded)
            $0.sidebar = SidebarFeature.State()
            $0.profile = ProfileFeature.State()
        }
        await store.receive(\.chat.disconnect) { $0.chat = ChatFeature.State() }
        await store.receive(\.sidebar.signedOut)
        await clock.advance(by: .seconds(60))
        #expect(connects.value == 1)
    }

    /// Signed in, the app's one connection opens; who's signed in is read for the account button;
    /// Sign Out on the profile forgets them and the session, closes the connection, and the expiry
    /// it was waiting for no longer signs anyone out.
    @Test
    func signingOutForgetsTheAccount() async {
        let clock = TestClock()
        let session = Session(server: .onThisMac, token: "token", expiresAt: now.addingTimeInterval(60))
        let cleared = LockIsolated(0)
        let store = TestStore(initialState: AppFeature.State(server: .own(.onThisMac), account: .signedOut)) {
            AppFeature()
        } withDependencies: {
            $0.sessions.clear = { cleared.withValue { $0 += 1 } }
            // Open until it's closed.
            $0.chat.connect = { _ in AsyncThrowingStream { _ in } }
            $0.chat.disconnect = {}
            signedInWithNothingYet(&$0)
            $0.continuousClock = clock
            $0.date.now = now
        }

        // Signed in, whatever window shows: who they are read, and their lists heard.
        await store.send(.sessionLoaded(session)) { $0.account = .signedIn(session) }
        await store.receive(\.chat.connect) { $0.chat.session = session }
        await store.receive(\.sidebar.signedIn) { $0.sidebar.session = session }
        await store.receive(\.profile.signedIn) { $0.profile.session = session }
        await store.receive(\.profile.meLoaded) { $0.profile.me = .loaded(Me(id: "account-ada", name: "ada")) }
        await store.receive(\.sidebar.loaded) {
            $0.sidebar.lists = .loaded(SidebarFeature.Lists(spaces: [], conversations: []))
        }
        // The server answers: who they are is known already, so nothing's read again.
        await store.receive(\.profile.serverAnswers)
        #expect(store.state.profile.initial == "A")
        await store.send(.profile(.view(.signOutTapped))) {
            $0.account = .signedOut
            $0.profile = ProfileFeature.State()
            $0.sidebar = SidebarFeature.State()
        }
        await store.receive(\.chat.disconnect) { $0.chat = ChatFeature.State() }
        // Signed out: nothing of theirs heard any more.
        await store.receive(\.sidebar.signedOut)
        await clock.advance(by: .seconds(60))
        #expect(cleared.value == 1)
    }

    @Test
    func expiredSavedSessionShowsLogin() async {
        let cleared = LockIsolated(0)
        let store = TestStore(initialState: AppFeature.State(server: .own(.onThisMac))) {
            AppFeature()
        } withDependencies: {
            $0.sessions.clear = { cleared.withValue { $0 += 1 } }
            $0.date.now = now
        }

        await store.send(
            .sessionLoaded(Session(server: .onThisMac, token: "old", expiresAt: now.addingTimeInterval(-1)))
        ) {
            $0.account = .signedOut
        }
        #expect(cleared.value == 1)
    }

    /// A sign-in that can't be kept for next time is said, until it's dismissed; a kept one that
    /// can't be read is let go of, and the login says why it's asked again; one that can't be let go
    /// of on signing out is said too, since it would sign them in again.
    @Test
    func aSessionThatIsntKeptIsSaid() async {
        struct Unwritable: Error, LocalizedError {
            var errorDescription: String? { "the disk is full" }
        }
        let session = Session(server: .onThisMac, token: "token", expiresAt: now.addingTimeInterval(60))
        let store = TestStore(
            initialState: AppFeature.State(
                server: .own(.onThisMac), account: .signedOut,
                login: AppFeature.LoginForm(username: "ada", password: "secret"))
        ) {
            AppFeature()
        } withDependencies: {
            $0.server.signIn = { _, _, _ in session }
            $0.sessions.save = { _ in throw Unwritable() }
            $0.sessions.clear = { throw Unwritable() }
            $0.chat.connect = { _ in AsyncThrowingStream { _ in } }
            $0.chat.disconnect = {}
            signedInWithNothingYet(&$0)
            $0.continuousClock = TestClock()
            $0.date.now = now
        }
        // Who's signed in, their lists and their connection are as the other tests show.
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.view(.submitTapped))
        await store.receive(\.sessionNotKept) { $0.sessionNotKept = "the disk is full" }
        await store.send(.view(.sessionNotKeptDismissed)) { $0.sessionNotKept = nil }
        await store.send(.profile(.view(.signOutTapped))) { $0.account = .signedOut }
        await store.receive(\.keptSessionNotRemoved) {
            $0.login.notice = .keptSessionNotRemoved("the disk is full")
        }

        let unreadable = TestStore(initialState: AppFeature.State(server: .own(.onThisMac))) {
            AppFeature()
        } withDependencies: {
            $0.sessions.load = { throw Unwritable() }
            $0.sessions.clear = {}
            $0.server.status = { _ in throw URLError(.cannotConnectToHost) }
            $0.continuousClock = TestClock()
        }
        unreadable.exhaustivity = .off(showSkippedAssertions: false)
        await unreadable.send(.view(.appeared))
        await unreadable.receive(\.keptSessionUnreadable) {
            $0.account = .signedOut
            $0.login = AppFeature.LoginForm(notice: .keptSessionUnreadable)
        }
    }

    @Test
    func rejectedSignInKeepsTheUsername() async {
        let store = TestStore(
            initialState: AppFeature.State(
                server: .own(.onThisMac),
                account: .signedOut,
                login: AppFeature.LoginForm(username: "ada", password: "wrong")
            )
        ) {
            AppFeature()
        } withDependencies: {
            $0.server.signIn = { _, _, _ in throw AccountError.rejected }
        }

        await store.send(.view(.submitTapped)) {
            $0.login.progress = .submitting
        }
        await store.receive(\.submitFinished.failure) {
            $0.login = AppFeature.LoginForm(username: "ada", notice: .invalidCredentials)
        }
    }
}

@MainActor
struct RegistrationTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    @Test
    func registeringSignsInToTheNewAccount() async {
        let clock = TestClock()
        let session = Session(server: .onThisMac, token: "new", expiresAt: now.addingTimeInterval(60))
        let registered = LockIsolated<[String]>([])
        let store = TestStore(
            initialState: AppFeature.State(
                server: .own(.onThisMac),
                account: .signedOut,
                login: AppFeature.LoginForm(
                    mode: .register, username: "ada", password: "correct horse battery",
                    passwordAgain: "correct horse battery")
            )
        ) {
            AppFeature()
        } withDependencies: {
            $0.server.register = { _, username, _, _ in
                registered.withValue { $0.append(username) }
                return session
            }
            $0.sessions.save = { _ in }
            $0.sessions.clear = {}
            $0.chat.connect = { _ in AsyncThrowingStream { _ in } }
            $0.chat.disconnect = {}
            signedInWithNothingYet(&$0)
            $0.continuousClock = clock
            $0.date.now = now
        }

        await store.send(.view(.submitTapped)) {
            $0.login.progress = .submitting
        }
        await store.receive(\.submitFinished.success) {
            $0.account = .signedIn(session)
            $0.login = AppFeature.LoginForm()
        }
        #expect(registered.value == ["ada"])
        await store.receive(\.chat.connect) { $0.chat.session = session }
        await store.receive(\.sidebar.signedIn) { $0.sidebar.session = session }
        await store.receive(\.profile.signedIn) { $0.profile.session = session }
        await store.receive(\.profile.meLoaded) { $0.profile.me = .loaded(Me(id: "account-ada", name: "ada")) }
        await store.receive(\.sidebar.loaded) {
            $0.sidebar.lists = .loaded(SidebarFeature.Lists(spaces: [], conversations: []))
        }
        await store.receive(\.profile.serverAnswers)
        await clock.advance(by: .seconds(60))
        await store.receive(\.sessionExpired) {
            $0.account = .signedOut
            $0.login = AppFeature.LoginForm(notice: .sessionEnded)
            $0.sidebar = SidebarFeature.State()
            $0.profile = ProfileFeature.State()
        }
        await store.receive(\.chat.disconnect) { $0.chat = ChatFeature.State() }
        await store.receive(\.sidebar.signedOut)
    }

    @Test
    func rulesAreCheckedBeforeSending() async {
        let store = TestStore(
            initialState: AppFeature.State(
                server: .own(.onThisMac),
                account: .signedOut,
                login: AppFeature.LoginForm(mode: .register, username: "ada", password: "short", passwordAgain: "short")
            )
        ) {
            AppFeature()
        }

        await store.send(.view(.submitTapped)) {
            $0.login.notice = .weakPassword
        }
        await store.send(.binding(.set(\.login.username, "ada lovelace"))) {
            $0.login.username = "ada lovelace"
        }
        await store.send(.view(.submitTapped)) {
            $0.login.notice = .invalidUsername
        }
    }

    /// A new password typed differently the second time is caught before anything's sent.
    @Test
    func differingPasswordsAreCaughtBeforeRegistering() async {
        let store = TestStore(
            initialState: AppFeature.State(
                server: .own(.onThisMac),
                account: .signedOut,
                login: AppFeature.LoginForm(
                    mode: .register, username: "ada", password: "correct horse battery",
                    passwordAgain: "correct horse battey")
            )
        ) {
            AppFeature()
        }

        await store.send(.view(.submitTapped)) {
            $0.login.notice = .passwordsDiffer
        }
    }

    @Test
    func refusedRegistrationSaysTheNameMayBeTaken() async {
        let store = TestStore(
            initialState: AppFeature.State(
                server: .own(.onThisMac),
                account: .signedOut,
                login: AppFeature.LoginForm(
                    mode: .register, username: "ada", password: "correct horse battery",
                    passwordAgain: "correct horse battery")
            )
        ) {
            AppFeature()
        } withDependencies: {
            $0.server.register = { _, _, _, _ in throw AccountError.rejected }
        }

        await store.send(.view(.submitTapped)) {
            $0.login.progress = .submitting
        }
        await store.receive(\.submitFinished.failure) {
            $0.login = AppFeature.LoginForm(mode: .register, username: "ada", notice: .usernameUnavailable)
        }
    }
}

@MainActor
struct ChatFeatureTests {
    /// A bubble leans as the web's does for the same message: between −2.4° and 2.4°.
    @Test
    func aBubbleLeansAsOnTheWeb() {
        #expect(MessageID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!).lean.degrees == 1.6)
        #expect(MessageID(rawValue: UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!).lean.degrees == 1.9)
        #expect((0..<200).map { _ in MessageID().lean.degrees }.allSatisfy { (-2.4...2.4).contains($0) })
    }

    /// Shift-Return starts a new line where the cursor is, instead of what's selected, and puts the
    /// cursor after it; with no cursor yet, at the end.
    @Test
    func shiftReturnStartsANewLineAtTheCursor() async {
        /// What a new line typed into `draft`, its cursor or selection where `selection` puts it, leaves.
        func typing(into draft: String, at selection: (String) -> TextSelection?) async -> (String, TextSelection?) {
            var state = ChatFeature.State()
            state.draft = draft
            state.draftSelection = selection(draft)
            let store = TestStore(initialState: state) { ChatFeature() }
            store.exhaustivity = .off
            await store.send(.view(.newLineTyped))
            return (store.state.draft, store.state.draftSelection)
        }

        let (atCursor, cursor) = await typing(into: "ab") {
            TextSelection(insertionPoint: $0.index(after: $0.startIndex))
        }
        #expect(atCursor == "a\nb")
        #expect(cursor == TextSelection(insertionPoint: atCursor.index(atCursor.startIndex, offsetBy: 2)))

        let (overSelection, _) = await typing(into: "ab") { TextSelection(range: $0.range(of: "b")!) }
        #expect(overSelection == "a\n")

        let (atEnd, end) = await typing(into: "ab") { _ in nil }
        #expect(atEnd == "ab\n")
        #expect(end == TextSelection(insertionPoint: atEnd.endIndex))
    }

    /// A short stamp takes its whole lean; a long one leans less, so its ends lift 6 points apart
    /// at most.
    @Test
    func aLongStampLeansLess() {
        #expect(Lean(degrees: -2).angle(across: 60) == .degrees(-2))
        let long = Lean(degrees: 2).angle(across: 600)
        #expect(abs(600 * sin(long.radians) - 6) < 0.001)
    }

    /// A message taken while the connection was away is said once history has it: it's sending no
    /// more.
    @Test
    func historyEndsSendingWhatItHas() async {
        let request = SendMessageRequest(id: MessageID(rawValue: UUID(0)), text: "hi")
        let taken = Message(id: request.id, role: .user, text: "hi", at: Date(timeIntervalSince1970: 1))
        let store = TestStore(
            initialState: ChatFeature.State(
                connection: .connected(botID: BotID(rawValue: "turgai")),
                open: .told(ConversationID(rawValue: "c"), pending: [request]))
        ) {
            ChatFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 2))
        }

        await store.send(
            .received(LiveEvent(payload: .history(conversationID: ConversationID(rawValue: "c"), messages: [taken])))
        ) {
            $0.open?.history = .loaded(ChatFeature.History(messages: [taken], today: Date(timeIntervalSince1970: 2)))
            $0.open?.pending = []
        }
    }

    @Test
    func sentMessageIsPendingUntilAccepted() async {
        let sent = LockIsolated<[LiveCommand]>([])
        let store = TestStore(
            initialState: ChatFeature.State(
                connection: .connected(botID: BotID(rawValue: "turgai")), open: .told(ConversationID(rawValue: "c")),
                draft: " hi ")
        ) {
            ChatFeature()
        } withDependencies: {
            $0.chat.send = { request in sent.withValue { $0.append(request) } }
            $0.uuid = .incrementing
            $0.date = .constant(Date(timeIntervalSince1970: 2))
        }

        let request = SendMessageRequest(id: MessageID(rawValue: UUID(0)), text: "hi")
        await store.send(.view(.sendTapped)) {
            $0.draft = ""
            $0.open?.pending = [request]
        }
        #expect(sent.value == [.message(request)])

        let accepted = Message(id: request.id, role: .user, text: "hi", at: Date(timeIntervalSince1970: 1))
        await store.send(
            .received(
                LiveEvent(
                    payload: .messageAccepted(
                        conversationID: ConversationID(rawValue: "c"), turnID: nil, message: accepted))
            )
        ) {
            $0.open?.pending = []
            $0.open?.history = .loaded(ChatFeature.History(messages: [accepted], today: Date(timeIntervalSince1970: 2)))
        }
    }

    /// What waits for an answer is followed in each of the person's spaces, asked oldest first,
    /// whichever space it's in; an answer goes to its space, and one that isn't taken is asked again
    /// with why. A space they've left is followed no more.
    @Test
    func requestsAreAskedFromTheirSpaces() async {
        let family = SpaceSummary(
            id: SpaceID(rawValue: "family"), name: "Family",
            permissions: SpacePermissions(
                people: .see, bots: .use, requests: nil, tasks: nil, connections: false, deleteConversations: false,
                configureSpace: false),
            status: .active)
        let forecast = AccessRequest(
            id: UUID(1), request: "GET https://api.open-meteo.com/v1/forecast?latitude=48",
            fromNowOn: "GET https://api.open-meteo.com/v1/forecast, with any query")
        let asked = LockIsolated<[LiveAsk]>([])
        let brought = LockIsolated(0)
        let store = TestStore(initialState: RequestsFeature.State()) {
            RequestsFeature()
        } withDependencies: {
            $0.appActivation.bringForward = { brought.withValue { $0 += 1 } }
            $0.chat.events = { AsyncStream { _ in } }
            $0.chat.ask = { ask in
                asked.withValue { $0.append(ask) }
                if case .join(.requests(let space)) = ask {
                    return .joined(LiveEvent(payload: .requests(space: space, requests: [forecast])))
                }
                return .ok
            }
        }

        let waiting = RequestsFeature.Waiting(space: family, request: forecast)
        await store.send(.spacesChanged([family])) { $0.spaces = [family] }
        // Asked as it's told, the app brought forward.
        await store.receive(\.told) {
            $0.waiting[family.id] = [forecast]
            $0.dialog = .request(waiting, problem: nil)
            $0.showing = forecast.id
        }
        #expect(brought.value == 1)

        await store.send(.dialog(.presented(.answer(waiting, .always)))) {
            $0.waiting[family.id] = []
            $0.dialog = nil
            $0.showing = nil
        }
        await store.receive(\.ask)
        #expect(asked.value.contains(.answerRequest(space: family.id, id: forecast.id, answer: .always)))
        #expect(store.state.asked == nil)

        await store.send(.spacesChanged([])) {
            $0.spaces = []
            $0.waiting = [:]
        }
    }

    private let chatDinner = ConversationID(rawValue: "dinner")

    /// A reply typed word by word is the typing row alone, as seamless-llms keeps its last message
    /// apart: what was said stays as it was for every word. Said, it's said once, and nothing is
    /// typed any more.
    @Test
    func aReplyTypedIsItsOwnRowUntilItsSaid() async {
        let at = Date(timeIntervalSince1970: 1_000_000)
        let asked = Message(id: MessageID(), role: .user, text: "Dinner?", at: at)
        var state = ChatFeature.State()
        state.open = .init(id: chatDinner)
        let store = TestStore(initialState: state) {
            ChatFeature()
        } withDependencies: {
            $0.date.now = at
        }
        // What's said and typed is what's checked; the rest the chat keeps for itself.
        store.exhaustivity = .off

        await store.send(.received(LiveEvent(payload: .history(conversationID: chatDinner, messages: [asked]))))
        let turn = TurnID(rawValue: UUID())
        let reply = MessageID()
        await store.send(.received(LiveEvent(payload: .turnStarted(conversationID: chatDinner, turnID: turn))))
        let said = store.state.said
        for words in ["Pasta", "Pasta at", "Pasta at eight"] {
            await store.send(
                .received(
                    LiveEvent(
                        payload: .turnPartial(
                            conversationID: chatDinner, turnID: turn, reply: ReplySoFar(id: reply, text: words)))))
            #expect(store.state.said == said)
            #expect(store.state.typing?.text == words)
        }
        let replied = Message(id: reply, role: .assistant, text: "Pasta at eight", at: at)
        await store.send(
            .received(LiveEvent(payload: .turnCompleted(conversationID: chatDinner, turnID: turn, message: replied))))
        #expect(store.state.said.map(\.id) == [asked.id, reply])
        #expect(store.state.typing == nil)
    }
}

@MainActor
struct ShownMessageTests {
    /// 9 November 2026 at `hour`:`minute`, or `days` before.
    private func on(hour: Int, minute: Int = 0, daysBefore days: Int = 0) -> Date {
        let day = Calendar.current.date(
            from: DateComponents(year: 2026, month: 11, day: 9, hour: hour, minute: minute))!
        return Calendar.current.date(byAdding: .day, value: -days, to: day)!
    }

    /// With more than one person in it, each message says who said it, you as You, and when; an
    /// agent's reply has the turn that made it, shown beside it once its ⓘ is tapped.
    @Test
    func eachMessageSaysWhoSaidItAndWhen() {
        let ann = ParticipantSummary(kind: .person, id: "account-ann", name: "ann")
        let bob = ParticipantSummary(kind: .person, id: "account-bob", name: "bob")
        let turgai = ParticipantSummary(kind: .agent, id: "turgai", name: "Turgai")
        let reply = MessageID(rawValue: UUID(2))
        let at = on(hour: 14, minute: 3)
        var state = ChatFeature.State(
            open: .told(
                ConversationID(rawValue: "dinner"),
                [
                    Message(id: MessageID(rawValue: UUID(0)), role: .user, text: "pasta?", author: ann, at: at),
                    Message(id: MessageID(rawValue: UUID(1)), role: .user, text: "yes", author: bob, at: at),
                    Message(id: reply, role: .assistant, text: "Here's one.", author: turgai, at: at),
                ], participants: [ann, bob, turgai], you: "account-ann", today: on(hour: 18)))

        let time = at.formatted(date: .omitted, time: .shortened)
        #expect(state.said.map(\.whose) == [.yours, .someoneElse, .agent])
        #expect(state.said.map(\.caption) == ["You · \(time)", "bob · \(time)", "Turgai · \(time)"])
        #expect(state.said.map(\.hasTurn) == [false, false, true])
        #expect(state.said.map(\.showsTurn) == [false, false, false])
        state.turnDetails = TurnDetails.State(
            session: Session(server: .onThisMac, token: "token", expiresAt: Date(timeIntervalSince1970: 2_000_000)),
            space: SpaceID(rawValue: "family"), conversation: ConversationID(rawValue: "dinner"), reply: reply)
        #expect(state.said.map(\.showsTurn) == [false, false, true])

        // Only you and the agent: no one's named.
        state.open?.participants = [ann, turgai]
        state.open?.told.remove(at: 1)
        #expect(state.said.map(\.caption) == [time, time])
    }

    /// Messages one after another from the same sender, said within a few minutes of each other,
    /// are one run, captioned once at its start; someone else, or a while later, starts a new run.
    @Test
    func messagesFromTheSameSenderRunTogether() {
        let ann = ParticipantSummary(kind: .person, id: "account-ann", name: "ann")
        let bob = ParticipantSummary(kind: .person, id: "account-bob", name: "bob")
        let said = { (id: Int, author: ParticipantSummary, minute: Int) in
            Message(
                id: MessageID(rawValue: UUID(id)), role: .user, text: "\(id)", author: author,
                at: self.on(hour: 14, minute: minute))
        }
        let state = ChatFeature.State(
            open: .told(
                ConversationID(rawValue: "dinner"),
                [
                    said(0, ann, 0), said(1, ann, 1), said(2, ann, 3),
                    said(3, bob, 4),
                    said(4, bob, 20),
                ], participants: [ann, bob], you: "account-ann", today: on(hour: 18)))

        #expect(state.listed.map(\.startsRun) == [true, false, false, true, true])
    }

    /// ⓘ beside a reply shows its turn, which reads its steps over HTTP, by the reply's own id; one
    /// that can't be read says so; ✕ dismisses it.
    @Test
    func aRepliesTurnIsReadAsItsOpened() async {
        let session = Session(server: .onThisMac, token: "token", expiresAt: Date(timeIntervalSince1970: 2_000_000))
        let space = SpaceSummary(
            id: SpaceID(rawValue: "family"), name: "Family",
            permissions: SpacePermissions(
                people: .see, bots: .use, requests: nil, tasks: nil, connections: false, deleteConversations: false,
                configureSpace: false),
            status: .active)
        let conversation = ConversationID(rawValue: "dinner")
        let reply = MessageID(rawValue: UUID(2))
        let turn = TurnRecord(id: TurnID(rawValue: reply.rawValue), message: "pasta?", startedAt: on(hour: 14))
        let asked = LockIsolated<[TurnID]>([])
        var state = ChatFeature.State()
        state.session = session
        state.space = space
        state.open = .told(conversation)
        let store = TestStore(initialState: state) {
            ChatFeature()
        } withDependencies: {
            $0.server.turn = { _, _, _, id in
                asked.withValue { $0.append(id) }
                guard id == turn.id else { throw URLError(.badServerResponse) }
                return turn
            }
        }

        func shown(_ id: MessageID) -> TurnDetails.State {
            TurnDetails.State(session: session, space: space.id, conversation: conversation, reply: id)
        }
        await store.send(.view(.turnTapped(reply))) { $0.turnDetails = shown(reply) }
        await store.receive(\.turnDetails.presented.load)
        await store.receive(\.turnDetails.presented.read) { $0.turnDetails?.steps = .read(turn) }
        await store.send(.turnDetails(.presented(.view(.closeTapped))))
        await store.receive(\.turnDetails.dismiss) { $0.turnDetails = nil }

        let other = MessageID(rawValue: UUID(3))
        await store.send(.view(.turnTapped(other))) { $0.turnDetails = shown(other) }
        await store.receive(\.turnDetails.presented.load)
        await store.receive(\.turnDetails.presented.read) {
            $0.turnDetails?.steps = .failed("Couldn't read what the agent did.")
        }
        #expect(asked.value == [turn.id, TurnID(rawValue: other.rawValue)])
    }

    /// A message you send is shown at once, faded and sending, and stays the same row once it's
    /// said, then saying when.
    @Test
    func aMessageYouSendIsTheRowItBecomes() {
        let request = SendMessageRequest(id: MessageID(rawValue: UUID(0)), text: "hi")
        var state = ChatFeature.State(
            open: .told(ConversationID(rawValue: "dinner"), pending: [request], today: on(hour: 18)))
        #expect(state.sending.map(\.id) == [request.id])
        #expect(state.sending.map(\.delivery) == [.sending])
        #expect(state.sending.map(\.caption) == ["sending…"])

        let said = on(hour: 14)
        state.open?.told = [Message(id: request.id, role: .user, text: "hi", at: said)]
        #expect(state.sending.isEmpty)
        #expect(state.said.map(\.id) == [request.id])
        #expect(state.said.map(\.delivery) == [.said])
        #expect(state.said.map(\.caption) == [said.formatted(date: .omitted, time: .shortened)])
    }

    /// A time today says only the time; in the six days before, its weekday too; before that, its
    /// date.
    @Test
    func aTimeSaysAsMuchOfItsDayAsItNeeds() {
        let today = on(hour: 18)
        let earlier = on(hour: 9)
        let monday = on(hour: 9, daysBefore: 3)
        let lastWeek = on(hour: 9, daysBefore: 10)

        #expect(ChatFeature.State.when(earlier, today: today) == earlier.formatted(date: .omitted, time: .shortened))
        #expect(
            ChatFeature.State.when(monday, today: today)
                == monday.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
        #expect(
            ChatFeature.State.when(lastWeek, today: today)
                == lastWeek.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
    }

    /// The reply being typed is its own row, under the id it's said with, typing until it's said:
    /// then it's a said row with that id, there once, saying when. Before it's typed, what the
    /// agent does shows instead.
    @Test
    func theReplyBeingTypedIsTheMessageItBecomes() {
        let asked = on(hour: 14)
        let question = Message(id: MessageID(rawValue: UUID(0)), role: .user, text: "pasta?", at: asked)
        let reply = MessageID(rawValue: UUID(1))
        var state = ChatFeature.State(
            open: .told(ConversationID(rawValue: "dinner"), [question], turn: ChatFeature.Turn(), today: on(hour: 18)))
        #expect(state.working == "Thinking…")
        state.open?.turn = ChatFeature.Turn(activity: "Using search…")
        #expect(state.working == "Using search…")

        state.open?.turn = ChatFeature.Turn(phase: .typing, partial: ReplySoFar(id: reply, text: "Here"))
        #expect(state.said.map(\.id) == [question.id])
        #expect(state.typing?.id == reply)
        #expect(state.typing?.text == "Here")
        #expect(state.typing?.caption == "typing…")
        #expect(state.working == nil)

        let said = on(hour: 14, minute: 1)
        state.open?.told.append(Message(id: reply, role: .assistant, text: "Here's one.", at: said))
        #expect(state.said.map(\.id) == [question.id, reply])
        #expect(state.typing == nil)
        #expect(state.said.last?.text == "Here's one.")
        #expect(state.said.last?.caption == said.formatted(date: .omitted, time: .shortened))
    }

    /// The objects window lists the space the sidebar shows from the first it shows, not only once
    /// a space changes.
    @Test
    func theObjectsWindowListsTheSpaceShownFirst() async {
        let family = SpaceSummary(
            id: SpaceID(rawValue: "family"), name: "Family",
            permissions: SpacePermissions(
                people: .see, bots: .use, requests: nil, tasks: nil, connections: false,
                deleteConversations: false, configureSpace: false),
            status: .active)
        let mac = ObjectRow(
            id: "mac", title: "Mac", made: nil, summary: nil, actions: [], events: [], node: "127.0.0.1:52034")
        let store = TestStore(initialState: AppFeature.State(server: .own(.onThisMac))) {
            AppFeature()
        } withDependencies: {
            $0.chat.events = {
                AsyncStream { continuation in
                    continuation.yield(
                        LiveEvent(
                            payload: .objects(
                                space: family.id,
                                objects: [
                                    ObjectListing(
                                        id: "mac", title: "Mac", summary: nil, actions: [], events: [],
                                        node: "127.0.0.1:52034", made: nil)
                                ])))
                }
            }
            $0.chat.ask = { _ in .ok }
        }
        // The pages window follows the same space, as its own tests show.
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.sidebar(.loaded([family], []))) { $0.sidebar.lists.spaces = [family] }
        await store.receive(\.objects.spaceChanged) { $0.objects.space = family.id }
        await store.receive(\.objects.changed) { $0.objects.listing = .loaded([mac]) }
        await store.skipInFlightEffects()
    }
}

struct ScreenTests {
    /// The chat once the server is ready and someone is signed in; a card before.
    @Test
    func theWindowShowsTheChatOnlyWhenReadyAndSignedIn() {
        let session = Session(server: .onThisMac, token: "t", expiresAt: Date(timeIntervalSince1970: 0))
        var state = AppFeature.State(server: .own(.onThisMac), connection: .setupPending, account: .signedIn(session))
        #expect(
            state.screen == .card(.waiting(AppFeature.Waiting(connection: .setupPending, server: .own(.onThisMac)))))
        state.connection = .ready
        #expect(state.screen == .chat(session))
        state.account = .unknown
        #expect(state.screen == .card(.waiting(AppFeature.Waiting(connection: .checking, server: .own(.onThisMac)))))
        state.account = .signedOut
        #expect(state.screen == .card(.login))
    }

    /// An app with no server of its own asks for one's address first, and talks to the server
    /// there once it's written: what isn't an address is said so.
    @MainActor
    @Test
    func aServerIsChosenByItsAddress() async {
        let asked = LockIsolated<[ServerAddress]>([])
        // What's kept of the choice between launches.
        let saved = LockIsolated<[ServerAddress]>([])
        let store = TestStore(initialState: AppFeature.State(server: nil)) {
            AppFeature()
        } withDependencies: {
            $0.server.status = { address in
                asked.withValue { $0.append(address) }
                throw URLError(.cannotConnectToHost)
            }
            $0.continuousClock = TestClock()
            $0.serverChoice.save = { address in saved.withValue { $0.append(address) } }
            $0.serverChoice.clear = { saved.withValue { $0.removeAll() } }
        }
        #expect(store.state.screen == .card(.address))

        await store.send(.binding(.set(\.address, "not an address"))) { $0.address = "not an address" }
        await store.send(.view(.addressSubmitted)) {
            $0.addressNotice = "That isn't an address. Write it as a server answers at, like turgai.local:3333."
        }

        await store.send(.binding(.set(\.address, "turgai.local:3333"))) { $0.address = "turgai.local:3333" }
        let chosen = ServerAddress(url: URL(string: "http://turgai.local:3333")!)
        await store.send(.view(.addressSubmitted)) {
            $0.server = .elsewhere(chosen)
            $0.addressNotice = nil
        }
        await store.receive(\.checked) { $0.connection = .unreachable }
        #expect(asked.value == [chosen])
        #expect(saved.value == [chosen])
        #expect(
            store.state.screen
                == .card(.waiting(AppFeature.Waiting(connection: .unreachable, server: .elsewhere(chosen)))))
        #expect(
            AppFeature.Waiting(connection: .unreachable, server: .elsewhere(chosen)).message
                == "Nothing answers at turgai.local:3333 yet. I'll ask again when you're back here, or choose another server."
        )

        // Asked again only as something happens: the app active again, not on a timer.
        await store.send(.view(.scenePhaseChanged(.inactive)))
        await store.send(.view(.scenePhaseChanged(.active)))
        await store.receive(\.checked)
        #expect(asked.value == [chosen, chosen])

        // Another server can be chosen instead, starting from the address written.
        await store.send(.view(.changeServerTapped)) {
            $0.server = nil
            $0.connection = .checking
        }
        #expect(store.state.screen == .card(.address))
        #expect(saved.value.isEmpty)
    }

    /// This Mac's own Turgai is asked again once it listens, instead of until it does.
    @Test @MainActor
    func theMacsOwnTurgaiIsAskedOnceItListens() async {
        let asked = LockIsolated(0)
        let store = TestStore(initialState: AppFeature.State(server: .own(.onThisMac))) {
            AppFeature()
        } withDependencies: {
            $0.server.status = { _ in
                asked.withValue { $0 += 1 }
                return TurgaiServerStatus(setup: .complete)
            }
        }
        await store.send(.serverListening)
        await store.receive(\.checked) { $0.connection = .ready }
        #expect(asked.value == 1)
    }
}
