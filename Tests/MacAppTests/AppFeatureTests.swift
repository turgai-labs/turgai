import ComposableArchitecture
import Foundation
import SwiftUI
import Testing
import TurgaiDesign
import TurgaiModels

@testable import MacApp
@testable import TurgaiClient

/// Whoever signs in: in no space or conversation yet.
private func signedInWithNothingYet(_ dependencies: inout DependencyValues) {
    dependencies.webSocketClient.events = { AsyncStream { _ in } }
    dependencies.webSocketClient.request = { ask in
        switch ask {
        case .join(.spaces): .joined(LiveEvent(payload: .spaces([])))
        case .join(.conversations): .joined(LiveEvent(payload: .conversations([])))
        default: .ok
        }
    }
}

/// The app as it starts: talking to this Mac's own Turgai, signing in on it.
private func signingIn(username: String = "ada", password: String = "secret") -> AppFeature.State {
    var state = AppFeature.State(server: .own(.onThisMac))
    var form = SignIn.State(address: .onThisMac)
    form.username = username
    form.password = password
    state.session = .signIn(form)
    return state
}

@MainActor
struct AppFeatureTests {
    /// Signed in, the app's one connection opens and their lists are heard; a session that ends
    /// without them signing out, refused or run out, signs them out: their workspace is gone, the
    /// connection closed, and signing in says why it's asked again.
    @Test
    func aSessionThatEndsAsksToSignInAgain() async {
        let signedOut = LockIsolated(0)
        let store = TestStore(initialState: signingIn()) {
            AppFeature()
        } withDependencies: {
            $0.auth.signIn = { _, _, _ in SignedIn(notKept: nil) }
            $0.auth.signOut = { signedOut.withValue { $0 += 1 } }
            signedInWithNothingYet(&$0)
            // The connection, closed as they sign out, would be opened again after a pause.
            $0.continuousClock = TestClock()
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.session(.signIn(.view(.submitTapped))))
        await store.receive(\.session.signIn.delegate.signedIn)
        #expect(store.state.session.signedIn != nil)
        await store.receive(\.session.signedIn.spaces.signedIn)

        await store.send(.sessionEnded)
        await store.receive(\.session.signedIn.delegate.signedOut)
        #expect(store.state.session.signIn?.notice == .sessionEnded)
        await store.receive(\.server.held) { $0.server.hold = .free }
        await store.finish()
        #expect(signedOut.value == 1)
        // Signed out already: one that ends again asks nothing.
        await store.send(.sessionEnded)
    }

    /// The window hears each session that ends from the moment it appears.
    @Test
    func theWindowHearsASessionEnd() async {
        let store = TestStore(initialState: AppFeature.State(server: .own(.onThisMac))) {
            AppFeature()
        } withDependencies: {
            $0.auth.restore = { nil }
            // Ended as soon as it's heard.
            $0.auth.sessions = {
                AsyncStream {
                    $0.yield(nil)
                    $0.finish()
                }
            }
            $0.auth.signOut = {}
            $0.httpClient.status = { _ in throw URLError(.cannotConnectToHost) }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.view(.appeared))
        await store.receive(\.sessionEnded)
    }

    /// The chat hears how the connection stands: connecting, then closed, and why, until it's open
    /// again. It opens nothing itself.
    @Test
    func theChatHearsHowTheConnectionStands() async {
        let (statuses, standing) = AsyncStream.makeStream(of: LiveStatus.self)
        var state = ChatFeature.State()
        state.connection = .connected
        let store = TestStore(initialState: state) {
            ChatFeature()
        } withDependencies: {
            $0.webSocketClient.status = { statuses }
            $0.webSocketClient.events = { AsyncStream { _ in } }
            $0.webSocketClient.request = { _ in .ok }
        }
        store.exhaustivity = .off

        let listening = await store.send(.start)
        standing.yield(.closed(why: "The server closed the connection."))
        await store.receive(\.connectionIs)
        await store.receive(\.closed) { $0.connection = .disconnected(why: "The server closed the connection.") }
        standing.yield(.connecting)
        await store.receive(\.connectionIs) { $0.connection = .connecting }
        await listening.cancel()
    }

    /// Signed in from a kept session, the app's one connection opens and the server's held; Sign
    /// Out on the profile closes the connection, forgets the session, and their workspace is gone.
    @Test
    func signingOutForgetsTheAccount() async {
        let signedOut = LockIsolated(0)
        let store = TestStore(initialState: AppFeature.State(server: .own(.onThisMac))) {
            AppFeature()
        } withDependencies: {
            $0.auth.signOut = { signedOut.withValue { $0 += 1 } }
            // Open until it's closed.
            signedInWithNothingYet(&$0)
            // The connection, closed as they sign out, would be opened again after a pause.
            $0.continuousClock = TestClock()
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.restored(.onThisMac))
        #expect(store.state.session.signedIn != nil)
        await store.receive(\.server.held) { $0.server.hold = .signedIn }
        await store.receive(\.session.signedIn.spaces.signedIn)

        await store.send(.session(.signedIn(.profile(.view(.signOutTapped)))))
        await store.receive(\.session.signedIn.delegate.signedOut)
        #expect(store.state.session.signIn != nil)
        await store.finish()
        #expect(signedOut.value == 1)
    }

    /// No session kept, or one that ran out: they sign in, and nothing's kept any more.
    @Test
    func noSessionToRestoreShowsLogin() async {
        let signedOut = LockIsolated(0)
        let store = TestStore(initialState: AppFeature.State(server: .own(.onThisMac))) {
            AppFeature()
        } withDependencies: {
            $0.auth.signOut = { signedOut.withValue { $0 += 1 } }
        }

        await store.send(.restored(nil)) {
            $0.session = .signIn(SignIn.State(address: .onThisMac))
        }
        await store.finish()
        #expect(signedOut.value == 1)
    }

    /// A sign-in that can't be kept for next time is said, until it's dismissed; a kept one that
    /// can't be read is let go of, and signing in says why it's asked again; one that can't be let go
    /// of on signing out is said too, since it would sign them in again.
    @Test
    func aSessionThatIsntKeptIsSaid() async {
        struct Unwritable: Error, LocalizedError {
            var errorDescription: String? { "the disk is full" }
        }
        let store = TestStore(initialState: signingIn()) {
            AppFeature()
        } withDependencies: {
            $0.auth.signIn = { _, _, _ in SignedIn(notKept: "the disk is full") }
            $0.auth.signOut = { throw Unwritable() }
            signedInWithNothingYet(&$0)
            // The connection, closed as they sign out, would be opened again after a pause.
            $0.continuousClock = TestClock()
        }
        // Their lists and their connection are as the other tests show.
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.session(.signIn(.view(.submitTapped))))
        await store.receive(\.session.signIn.delegate.signedIn)
        #expect(store.state.session.signedIn?.sessionNotKept == "the disk is full")
        await store.send(.session(.signedIn(.view(.sessionNotKeptDismissed))))
        #expect(store.state.session.signedIn?.sessionNotKept == nil)
        await store.send(.session(.signedIn(.profile(.view(.signOutTapped)))))
        await store.receive(\.session.signedIn.delegate.signedOut)
        await store.receive(\.keptSessionNotRemoved)
        #expect(store.state.session.signIn?.notice == .keptSessionNotRemoved("the disk is full"))

        let unreadable = TestStore(initialState: AppFeature.State(server: .own(.onThisMac))) {
            AppFeature()
        } withDependencies: {
            $0.auth.restore = { throw Unwritable() }
            $0.auth.signOut = {}
            $0.httpClient.status = { _ in throw URLError(.cannotConnectToHost) }
        }
        unreadable.exhaustivity = .off(showSkippedAssertions: false)
        await unreadable.send(.view(.appeared))
        await unreadable.receive(\.keptSessionUnreadable) {
            $0.session = .signIn(SignIn.State(address: .onThisMac, notice: .keptSessionUnreadable))
        }
    }
}

/// Signing in, on its own: what's typed is sent, or what's wrong with it said first.
@MainActor
struct SignInTests {
    private func form(
        _ mode: SignIn.Mode = .signIn, username: String = "ada", password: String, again: String = ""
    ) -> SignIn.State {
        var form = SignIn.State(address: .onThisMac)
        form.mode = mode
        form.username = username
        form.password = password
        form.passwordAgain = again
        return form
    }

    @Test
    func rejectedSignInKeepsTheUsername() async {
        let store = TestStore(initialState: form(password: "wrong")) {
            SignIn()
        } withDependencies: {
            $0.auth.signIn = { _, _, _ in throw AccountError.rejected }
        }

        await store.send(.view(.submitTapped)) {
            $0.progress = .submitting
        }
        await store.receive(\.submitFinished.failure) {
            $0.progress = .editing
            $0.password = ""
            $0.notice = .invalidCredentials
        }
    }

    @Test
    func registeringSignsInToTheNewAccount() async {
        let registered = LockIsolated<[String]>([])
        let store = TestStore(
            initialState: form(.register, password: "correct horse battery", again: "correct horse battery")
        ) {
            SignIn()
        } withDependencies: {
            $0.auth.register = { _, username, _, _ in
                registered.withValue { $0.append(username) }
                return SignedIn(notKept: nil)
            }
        }

        await store.send(.view(.submitTapped)) {
            $0.progress = .submitting
        }
        await store.receive(\.submitFinished.success)
        await store.receive(\.delegate.signedIn)
        #expect(registered.value == ["ada"])
    }

    @Test
    func rulesAreCheckedBeforeSending() async {
        let store = TestStore(initialState: form(.register, password: "short", again: "short")) {
            SignIn()
        }

        await store.send(.view(.submitTapped)) {
            $0.notice = .weakPassword
        }
        await store.send(.binding(.set(\.username, "ada lovelace"))) {
            $0.username = "ada lovelace"
        }
        await store.send(.view(.submitTapped)) {
            $0.notice = .invalidUsername
        }
    }

    /// A new password typed differently the second time is caught before anything's sent.
    @Test
    func differingPasswordsAreCaughtBeforeRegistering() async {
        let store = TestStore(
            initialState: form(.register, password: "correct horse battery", again: "correct horse battey")
        ) {
            SignIn()
        }

        await store.send(.view(.submitTapped)) {
            $0.notice = .passwordsDiffer
        }
    }

    @Test
    func refusedRegistrationSaysTheNameMayBeTaken() async {
        let store = TestStore(
            initialState: form(.register, password: "correct horse battery", again: "correct horse battery")
        ) {
            SignIn()
        } withDependencies: {
            $0.auth.register = { _, _, _, _ in throw AccountError.rejected }
        }

        await store.send(.view(.submitTapped)) {
            $0.progress = .submitting
        }
        await store.receive(\.submitFinished.failure) {
            $0.progress = .editing
            $0.password = ""
            $0.passwordAgain = ""
            $0.notice = .usernameUnavailable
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
        let taken = Message(id: request.id, text: "hi", author: .you, at: Date(timeIntervalSince1970: 1))
        let store = TestStore(
            initialState: ChatFeature.State(
                connection: .connected,
                open: .told(ConversationID(rawValue: "c"), pending: [request]))
        ) {
            ChatFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 2))
        }

        await store.send(
            .received(
                LiveEvent(
                    payload: .conversation(
                        ConversationShown(conversationID: ConversationID(rawValue: "c"), participants: [], messages: MessagePage(messages: [taken], hasEarlier: false))
                    )))
        ) {
            $0.open.history = .loaded(ChatFeature.History(messages: [taken], today: Date(timeIntervalSince1970: 2)))
            $0.open.pending = []
        }
    }

    /// A conversation opens on its last messages. Their top coming into view reads the page before
    /// the first one it has, and puts it in front, until nothing was said before.
    @Test
    func earlierMessagesAreReadAPageAtATime() async {
        let chat = ConversationID(rawValue: "c")
        let said = (0..<3).map { number in
            Message(
                id: MessageID(rawValue: UUID(number)), text: "\(number)", author: .you,
                at: Date(timeIntervalSince1970: Double(number)))
        }
        let asked = LockIsolated<[LiveRequest]>([])
        let store = TestStore(initialState: ChatFeature.State(connection: .connected, open: .told(chat))) {
            ChatFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 9))
            $0.webSocketClient.request = { ask in
                asked.withValue { $0.append(ask) }
                return .messages(MessagePage(messages: [said[0], said[1]], hasEarlier: false))
            }
        }
        let today = Date(timeIntervalSince1970: 9)

        await store.send(
            .received(
                LiveEvent(
                    payload: .conversation(
                        ConversationShown(
                            conversationID: chat, participants: [],
                            messages: MessagePage(messages: [said[2]], hasEarlier: true)))))
        ) {
            $0.open.history = .loaded(ChatFeature.History(messages: [said[2]], today: today, earlier: .unread))
        }
        #expect(store.state.earlier == .unread)

        await store.send(.view(.earlierReached)) {
            $0.open.history = .loaded(ChatFeature.History(messages: [said[2]], today: today, earlier: .reading))
        }
        await store.receive(\.earlierRead) {
            $0.open.history = .loaded(ChatFeature.History(messages: said, today: today, earlier: .none))
        }
        #expect(asked.value == [.messages(in: chat, of: store.state.space.id, before: said[2].id)])

        // Opened again once the connection is back, what was read back stays in front.
        await store.send(
            .received(
                LiveEvent(
                    payload: .conversation(
                        ConversationShown(
                            conversationID: chat, participants: [],
                            messages: MessagePage(messages: [said[2]], hasEarlier: true)))))
        )
        #expect(store.state.open.messages == said)
        #expect(store.state.earlier == .none)
    }

    @Test
    func sentMessageIsPendingUntilAccepted() async {
        let sent = LockIsolated<[LiveCommand]>([])
        let store = TestStore(
            initialState: ChatFeature.State(
                connection: .connected, open: .told(ConversationID(rawValue: "c")),
                draft: " hi ")
        ) {
            ChatFeature()
        } withDependencies: {
            $0.webSocketClient.send = { request in sent.withValue { $0.append(request) } }
            $0.uuid = .incrementing
            $0.date = .constant(Date(timeIntervalSince1970: 2))
        }

        let request = SendMessageRequest(id: MessageID(rawValue: UUID(0)), text: "hi")
        await store.send(.view(.sendTapped)) {
            $0.draft = ""
            $0.open.pending = [request]
        }
        #expect(sent.value == [.message(request, in: store.state.open.id)])

        let accepted = Message(id: request.id, text: "hi", author: .you, at: Date(timeIntervalSince1970: 1))
        await store.send(
            .received(
                LiveEvent(
                    payload: .message(conversationID: ConversationID(rawValue: "c"), message: accepted))
            )
        ) {
            $0.open.pending = []
            $0.open.history = .loaded(ChatFeature.History(messages: [accepted], today: Date(timeIntervalSince1970: 2)))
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
                people: .see, bots: .use, requests: nil, tasks: nil, integrations: false, deleteConversations: false,
                configureSpace: false),
            status: .active)
        let forecast = AccessRequest(
            id: UUID(1), request: "GET https://api.open-meteo.com/v1/forecast?latitude=48",
            fromNowOn: "GET https://api.open-meteo.com/v1/forecast, with any query")
        let asked = LockIsolated<[LiveRequest]>([])
        let brought = LockIsolated(0)
        let store = TestStore(initialState: RequestsFeature.State()) {
            RequestsFeature()
        } withDependencies: {
            $0.appActivation.bringForward = { brought.withValue { $0 += 1 } }
            $0.webSocketClient.events = { AsyncStream { _ in } }
            $0.webSocketClient.request = { ask in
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
        let asked = Message(id: MessageID(), text: "Dinner?", author: .you, at: at)
        var state = ChatFeature.State()
        state.open = .init(id: chatDinner)
        let store = TestStore(initialState: state) {
            ChatFeature()
        } withDependencies: {
            $0.date.now = at
        }
        // What's said and typed is what's checked; the rest the chat keeps for itself.
        store.exhaustivity = .off

        await store.send(
            .received(
                LiveEvent(
                    payload: .conversation(ConversationShown(conversationID: chatDinner, participants: [], messages: MessagePage(messages: [asked], hasEarlier: false))))))
        let reply = MessageID()
        let said = store.state.said
        // Its text starts, saying what the message is, once; then comes whole each time.
        await store.send(
            .received(
                LiveEvent(payload: .frame(conversationID: chatDinner, .start(Header(Header.text, about: About())), of: reply, part: 0))))
        #expect(store.state.typing == nil)
        for words in ["Pasta", "Pasta at", "Pasta at eight"] {
            await store.send(
                .received(
                    LiveEvent(
                        payload: .frame(conversationID: chatDinner, .chunk(Data(words.utf8)), of: reply, part: 0))))
            #expect(store.state.said == said)
            #expect(store.state.typing?.text == words)
        }
        let replied = Message(id: reply, text: "Pasta at eight", at: at)
        await store.send(
            .received(LiveEvent(payload: .message(conversationID: chatDinner, message: replied))))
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
                    Message(id: MessageID(rawValue: UUID(0)), text: "pasta?", author: ann, at: at),
                    Message(id: MessageID(rawValue: UUID(1)), text: "yes", author: bob, at: at),
                    Message(id: reply, text: "Here's one.", author: turgai, at: at),
                ], participants: [ann, bob, turgai], you: "account-ann", today: on(hour: 18)))

        let time = at.formatted(date: .omitted, time: .shortened)
        #expect(state.said.map(\.whose) == [.yours, .someoneElse, .agent])
        #expect(state.said.map(\.caption) == ["You · \(time)", "bob · \(time)", "Turgai · \(time)"])
        #expect(state.said.map(\.turn) == [.none, .none, .closed])
        state.turnDetails = TurnDetails.State(
            space: SpaceID(rawValue: "family"), conversation: ConversationID(rawValue: "dinner"), reply: reply)
        #expect(state.said.map(\.turn) == [.none, .none, .shown])

        // Only you and the agent: no one's named.
        state.open.participants = [ann, turgai]
        state.open.told.remove(at: 1)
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
                id: MessageID(rawValue: UUID(id)), text: "\(id)", author: author,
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

        #expect(state.listed.map(\.position) == [.starts, .continues, .continues, .starts, .starts])
    }

    /// ⓘ beside a reply shows its turn, which reads its steps over HTTP, by the reply's own id; one
    /// that can't be read says so; ✕ dismisses it.
    @Test
    func aRepliesTurnIsReadAsItsOpened() async {
        let space = SpaceSummary(
            id: SpaceID(rawValue: "family"), name: "Family",
            permissions: SpacePermissions(
                people: .see, bots: .use, requests: nil, tasks: nil, integrations: false, deleteConversations: false,
                configureSpace: false),
            status: .active)
        let conversation = ConversationID(rawValue: "dinner")
        let reply = MessageID(rawValue: UUID(2))
        let turn = TurnRecord(id: TurnID(rawValue: reply.rawValue), message: "pasta?", startedAt: on(hour: 14))
        let asked = LockIsolated<[TurnID]>([])
        var state = ChatFeature.State()
        state.space = space
        state.open = .told(conversation)
        let store = TestStore(initialState: state) {
            ChatFeature()
        } withDependencies: {
            $0.httpClient.turn = { _, _, id in
                asked.withValue { $0.append(id) }
                guard id == turn.id else { throw URLError(.badServerResponse) }
                return turn
            }
        }

        func shown(_ id: MessageID) -> TurnDetails.State {
            TurnDetails.State(space: space.id, conversation: conversation, reply: id)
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
            // Not reached: as a dropped connection is said.
            $0.turnDetails?.steps = .failed("The connection dropped. Open it again once it's back.")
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
        state.open.told = [Message(id: request.id, text: "hi", author: .you, at: said)]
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
    /// What a bot is doing is shown as the bot says it, and is its own: another bot's doesn't end
    /// it, and nothing said or written in the conversation does. Idle, it's shown no more.
    @Test
    func aBotsStatusIsItsOwn() async {
        let chat = ConversationID(rawValue: "c")
        let (inkling, turgai) = (ParticipantRef(kind: .agent, id: "inkling"), ParticipantRef(kind: .agent, id: "turgai"))
        let store = TestStore(initialState: ChatFeature.State(connection: .connected, open: .told(chat))) {
            ChatFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 9))
        }
        store.exhaustivity = .off
        func status(_ status: ParticipantStatus, by bot: ParticipantRef) -> ChatFeature.Action {
            .received(LiveEvent(payload: .status(conversationID: chat, by: bot, status: status)))
        }

        await store.send(status(.thinking, by: inkling))
        #expect(store.state.working == "Thinking…")
        // The other bot has nothing to do: that's its own.
        await store.send(status(.idle, by: turgai))
        #expect(store.state.working == "Thinking…")
        await store.send(status(.working("Using recall…"), by: inkling))
        #expect(store.state.working == "Using recall…")
        await store.send(status(.typing, by: inkling))
        #expect(store.state.working == "Typing…")
        // What it says doesn't change what it's doing: it says so itself.
        await store.send(
            .received(
                LiveEvent(
                    payload: .message(
                        conversationID: chat,
                        message: Message(
                            id: MessageID(), text: "Fine, thanks.",
                            author: ParticipantSummary(kind: .agent, id: "inkling", name: "Inkling"),
                            at: Date(timeIntervalSince1970: 9))))))
        #expect(store.state.working == "Typing…")
        await store.send(status(.idle, by: inkling))
        #expect(store.state.working == nil)
    }

    @Test
    func theReplyBeingTypedIsTheMessageItBecomes() {
        let asked = on(hour: 14)
        let question = Message(id: MessageID(rawValue: UUID(0)), text: "pasta?", author: .you, at: asked)
        let reply = MessageID(rawValue: UUID(1))
        var state = ChatFeature.State(
            open: .told(
                ConversationID(rawValue: "dinner"), [question], working: "Using search…", today: on(hour: 18)))
        #expect(state.working == "Using search…")

        state.open.writing = [Message(id: reply, text: "Here", at: asked)]
        #expect(state.said.map(\.id) == [question.id])
        #expect(state.typing?.id == reply)
        #expect(state.typing?.text == "Here")
        #expect(state.typing?.caption == "typing…")
        // What it's doing is the bot's to say: its words showing doesn't end it.
        #expect(state.working == "Using search…")

        let said = on(hour: 14, minute: 1)
        state.open.told.append(Message(id: reply, text: "Here's one.", at: said))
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
                people: .see, bots: .use, requests: nil, tasks: nil, integrations: false,
                deleteConversations: false, configureSpace: false),
            status: .active)
        let mac = ObjectRow(
            id: "mac", title: "Mac", made: nil, summary: nil, actions: [], events: [], node: "127.0.0.1:52034")
        let store = TestStore(initialState: Workspace.State()) {
            Workspace()
        } withDependencies: {
            $0.webSocketClient.events = {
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
            $0.webSocketClient.request = { _ in .ok }
            // With none in it, a conversation is started in it: not what's checked here.
            $0.httpClient.startConversation = { _ in throw URLError(.notConnectedToInternet) }
        }
        // The pages window follows the same space, as its own tests show.
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.spaces(.loaded([family], []))) { $0.spaces.lists.spaces = [family] }
        await store.receive(\.objects.spaceChanged) { $0.objects.space = family.id }
        await store.receive(\.objects.changed) { $0.objects.listing = .loaded([mac]) }
        await store.skipInFlightEffects()
    }
}

struct ScreenTests {
    /// The workspace once the server is ready and someone is signed in; the server's card before,
    /// and while the kept session is read; signing in once it's ready and no one is.
    @Test
    func theWindowShowsTheWorkspaceOnlyWhenReadyAndSignedIn() {
        var state = AppFeature.State(server: .own(.onThisMac))
        state.server.connection = .setupPending
        state.session = .signedIn(Workspace.State())
        #expect(state.screen == .card(.server))
        #expect(
            state.server.card
                == .waiting(ServerFeature.Waiting(connection: .setupPending, server: .own(.onThisMac), hold: .free)))
        state.server.connection = .ready
        #expect(state.screen == .workspace)
        state.session = .restoring
        #expect(state.screen == .card(.server))
        state.session = .signIn(SignIn.State(address: .onThisMac))
        #expect(state.screen == .card(.signIn))
    }

    /// An app with no server of its own asks for one's address first, and talks to the server
    /// there once it's written: what isn't an address is said so.
    @MainActor
    @Test
    func aServerIsChosenByItsAddress() async {
        let asked = LockIsolated<[ServerAddress]>([])
        // What's kept of the choice between launches.
        let saved = LockIsolated<[ServerAddress]>([])
        let store = TestStore(initialState: ServerFeature.State(server: nil)) {
            ServerFeature()
        } withDependencies: {
            $0.httpClient.status = { address in
                asked.withValue { $0.append(address) }
                throw URLError(.cannotConnectToHost)
            }
            $0.serverChoice.save = { address in saved.withValue { $0.append(address) } }
            $0.serverChoice.clear = { saved.withValue { $0.removeAll() } }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)
        #expect(store.state.card == .address)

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
        await store.receive(\.delegate.chosen, chosen)
        await store.receive(\.checked) { $0.connection = .unreachable }
        #expect(asked.value == [chosen])
        #expect(saved.value == [chosen])
        let waiting = ServerFeature.Waiting(connection: .unreachable, server: .elsewhere(chosen), hold: .free)
        #expect(store.state.card == .waiting(waiting))
        #expect(
            waiting.message
                == "Nothing answers at turgai.local:3333 yet. I'll ask again when you're back here, or choose another server."
        )

        // Asked again only as something happens: the app active again, not on a timer.
        await store.send(.check)
        await store.receive(\.checked)
        #expect(asked.value == [chosen, chosen])

        // Not while someone's signed in to it.
        await store.send(.held(.signedIn)) { $0.hold = .signedIn }
        await store.send(.view(.changeServerTapped))
        #expect(store.state.server == .elsewhere(chosen))

        // Another server can be chosen instead, starting from the address written.
        await store.send(.held(.free)) { $0.hold = .free }
        await store.send(.view(.changeServerTapped)) {
            $0.server = nil
            $0.connection = .checking
        }
        await store.receive(\.delegate.chosen, nil)
        #expect(store.state.card == .address)
        await store.finish()
        #expect(saved.value.isEmpty)
    }

    /// The app asks its server again as it's active again, and this Mac's own Turgai once it
    /// listens, instead of until it does.
    @Test @MainActor
    func theServerIsAskedAgainAsSomethingHappens() async {
        let asked = LockIsolated(0)
        let store = TestStore(initialState: AppFeature.State(server: .own(.onThisMac))) {
            AppFeature()
        } withDependencies: {
            $0.httpClient.status = { _ in
                asked.withValue { $0 += 1 }
                return TurgaiServerStatus(setup: .complete)
            }
        }
        await store.send(.serverListening)
        await store.receive(\.server.check)
        await store.receive(\.server.checked) { $0.server.connection = .ready }
        await store.send(.view(.scenePhaseChanged(.inactive)))
        await store.send(.view(.scenePhaseChanged(.active)))
        await store.receive(\.server.check)
        await store.receive(\.server.checked)
        #expect(asked.value == 2)
    }
}
