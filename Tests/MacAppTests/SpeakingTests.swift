import ComposableArchitecture
import Foundation
import Testing
import TurgaiModels

@testable import TurgaiClient

/// How the person has the open conversation, on its own: reading, writing, or speaking; what each
/// change asks for; and the field's keyboard following it.
@MainActor
struct ChatModeTests {
    private let dinner = ConversationID(rawValue: "dinner")

    private func store() -> TestStoreOf<ChatFeature> {
        TestStore(
            initialState: ChatFeature.State(
                connection: .connected(botID: BotID(rawValue: "conversation")), open: .told(dinner))
        ) {
            ChatFeature()
        }
    }

    @Test("speaking asks for a call; writing then asks for its end; reading after writing asks nothing")
    func speakingWritingReading() async {
        let store = store()
        await store.send(.view(.speak)) { $0.mode = .speaking }
        await store.receive(\.delegate, .startSpeaking)
        await store.send(.view(.write(.popup))) { $0.mode = .writing(.popup) }
        await store.receive(\.delegate, .stopSpeaking)
        await store.send(.view(.read)) { $0.mode = .reading }
    }

    @Test("the field's keyboard is where they write: taken, they write there; let go, they read, unless they speak")
    func theKeyboardFollowsTheMode() async {
        let store = store()
        await store.send(.binding(.set(\.writingIn, .column))) { $0.mode = .writing(.column) }
        await store.send(.binding(.set(\.writingIn, nil))) { $0.mode = .reading }
        await store.send(.view(.speak)) { $0.mode = .speaking }
        await store.receive(\.delegate, .startSpeaking)
        await store.send(.binding(.set(\.writingIn, nil)))
    }

    @Test("put away, what was written in isn't any more; speaking goes on")
    func puttingAway() async {
        let store = store()
        await store.send(.broughtUp(.column)) { $0.mode = .writing(.column) }
        await store.send(.putAway) { $0.mode = .reading }
        await store.send(.view(.speak)) { $0.mode = .speaking }
        await store.receive(\.delegate, .startSpeaking)
        await store.send(.putAway)
    }
}

/// Speaking in the workspace: what the speak button and the conversation ask for is done, a call
/// started or ended, and the conversation that's spoken in opened, as its own state, when none is.
@MainActor
struct SpeakingTests {
    private let dinner = ConversationID(rawValue: "dinner")

    /// Signed in, with the conversation open and nothing held in it.
    private var withDinnerOpen: Workspace.State {
        var state = Workspace.State()
        state.chat = ChatFeature.State(connection: .connected(botID: BotID(rawValue: "conversation")), open: .told(dinner))
        return state
    }

    private func store(_ state: Workspace.State, ended: LockIsolated<Int>) -> TestStoreOf<Workspace> {
        // Each call its own events, held open until it's ended.
        let calls = LockIsolated<[AsyncThrowingStream<CallEvent, any Error>.Continuation]>([])
        let store = TestStore(initialState: state) {
            Workspace()
        } withDependencies: {
            $0.voice.start = { _, _ in
                let (events, call) = AsyncThrowingStream<CallEvent, any Error>.makeStream()
                calls.withValue { $0.append(call) }
                return events
            }
            $0.voice.end = { ended.withValue { $0 += 1 } }
            $0.continuousClock = ImmediateClock()
            $0.date = .constant(Date(timeIntervalSince1970: 1))
            $0.chat.send = { _ in }
            // A conversation opened is followed on the connection: joined, and nothing heard yet.
            $0.chat.request = { _ in .ok }
            $0.chat.events = { AsyncStream { _ in } }
            $0.server.participants = { _, _ in [] }
            $0.server.people = { _ in [] }
        }
        store.exhaustivity = .off
        return store
    }

    @Test("speaking starts a call in the open conversation; reading ends it")
    func speakingStartsAndReadingEndsACall() async {
        let ended = LockIsolated(0)
        let store = store(withDinnerOpen, ended: ended)

        await store.send(.chat(.view(.speak)))
        await store.receive(\.call.started)
        #expect(store.state.call.line.isHeld)

        await store.send(.chat(.view(.read)))
        await store.receive(\.call.end)
        #expect(!store.state.call.line.isHeld)
        await store.finish()
        #expect(ended.value == 1)
    }

    @Test("what's written isn't heard: writing ends the call, speaking again starts another")
    func writingEndsTheCall() async {
        let ended = LockIsolated(0)
        let store = store(withDinnerOpen, ended: ended)

        await store.send(.chat(.view(.speak)))
        await store.receive(\.call.started)
        await store.send(.chat(.view(.write(.popup))))
        await store.receive(\.call.end)
        #expect(store.state.chat?.mode == .writing(.popup))

        await store.send(.chat(.view(.speak)))
        await store.receive(\.call.started)
        await store.send(.chat(.view(.read)))
        await store.receive(\.call.end)
        await store.finish()
        #expect(ended.value == 2)
    }

    @Test("the speak button with no conversation open opens the latest where they are, and the call starts as it can be talked in")
    func speakingWithNothingOpen() async {
        let store = store(Workspace.State(), ended: LockIsolated(0))
        #expect(store.state.chat == nil)

        await store.send(.view(.speakButtonTapped))
        await store.receive(\.spaces.openLatest)
        #expect(store.state.mode == .speaking)
        #expect(store.state.compactColumn == .sidebar)

        // Opened: a conversation of its own, spoken in as they asked; ready, its call starts.
        await store.send(.spaces(.delegate(.open(dinner, in: Self.space))))
        #expect(store.state.chat?.id == dinner)
        #expect(store.state.chat?.mode == .speaking)
        #expect(store.state.wanted == nil)
        await store.send(.chat(.received(Self.ready(dinner))))
        await store.receive(\.call.started)
        await store.skipInFlightEffects()
    }

    @Test("the speak button tapped again before a conversation opened: they no longer ask to speak")
    func speakingTakenBackWithNothingOpen() async {
        let store = store(Workspace.State(), ended: LockIsolated(0))
        await store.send(.view(.speakButtonTapped))
        await store.send(.view(.speakButtonTapped))
        #expect(store.state.mode == .reading)
    }

    @Test("slid up with no conversation open: the latest opens in the popup, its field to write in")
    func writingWithNothingOpen() async {
        let store = store(Workspace.State(), ended: LockIsolated(0))
        await store.send(.view(.writeSlid))
        await store.receive(\.spaces.openLatest)
        await store.send(.spaces(.delegate(.open(dinner, in: Self.space))))
        #expect(store.state.chat?.mode == .writing(.popup))
        #expect(store.state.writingIn == .popup)
        await store.skipInFlightEffects()
    }

    @Test("speaking in a space with no conversations starts one for them where they are: the spaces stay on top, and it's spoken in")
    func speakingInAnEmptySpace() async {
        var state = Workspace.State()
        state.spaces.lists = .loaded(SpacesFeature.Lists(spaces: [Self.space], conversations: []))
        state.spaces.shownSpaceID = Self.space.id
        let new = Conversation(
            id: dinner, botID: BotID(rawValue: "conversation"), title: nil, spaceID: Self.space.id, people: 1)
        let store = store(state, ended: LockIsolated(0))
        store.dependencies.server.startConversation = { _ in new }

        await store.send(.view(.speakButtonTapped))
        await store.receive(\.spaces.started)
        await store.receive(\.chat.start)
        #expect(store.state.compactColumn == .sidebar)
        #expect(store.state.chat?.mode == .speaking)
        #expect(store.state.chat?.id == dinner)
        await store.skipInFlightEffects()
    }

    @Test("another conversation opened is another state: nothing of the one before is in it")
    func anotherConversationIsAnotherState() async {
        var state = withDinnerOpen
        state.chat?.draft = "half a thought"
        let store = store(state, ended: LockIsolated(0))
        let trip = ConversationID(rawValue: "trip")

        await store.send(.spaces(.delegate(.open(trip, in: Self.space))))
        #expect(store.state.chat == ChatFeature.State(id: trip, in: Self.space))
        await store.skipInFlightEffects()
    }

    @Test("the space has no conversation to show: none is open")
    func noConversationToShow() async {
        let store = store(withDinnerOpen, ended: LockIsolated(0))
        await store.send(.spaces(.delegate(.close(Self.space))))
        #expect(store.state.chat == nil)
    }

    @Test("a conversation chosen in the list opens over the spaces with its field to write in, and what was spoken ends")
    func theListOpensAsItAlwaysHas() async {
        let ended = LockIsolated(0)
        let store = store(withDinnerOpen, ended: ended)

        await store.send(.chat(.view(.speak)))
        await store.receive(\.call.started)
        await store.send(.spaces(.delegate(.chosen)))
        await store.receive(\.chat.broughtUp)
        #expect(store.state.compactColumn == .detail)
        #expect(store.state.chat?.mode == .writing(.column))
        await store.receive(\.call.end)
        await store.finish()
        #expect(ended.value == 1)
    }

    @Test("a call is held in one conversation: opening another ends it")
    func openingAnotherEndsTheCall() async {
        let ended = LockIsolated(0)
        let store = store(withDinnerOpen, ended: ended)

        await store.send(.chat(.view(.speak)))
        await store.receive(\.call.started)
        await store.send(.spaces(.delegate(.open(ConversationID(rawValue: "trip"), in: Self.space))))
        await store.receive(\.call.end)
        #expect(!store.state.call.line.isHeld)
        await store.finish()
        #expect(ended.value == 1)
    }

    /// The conversation says it's ready, as it's joined.
    private static func ready(_ id: ConversationID) -> LiveEvent {
        LiveEvent(
            payload: .ready(conversationID: id, botID: BotID(rawValue: "conversation"), status: .idle, you: "ann"))
    }

    private static let space = SpaceSummary(
        id: SpaceID(rawValue: "family"), name: "Family",
        permissions: SpacePermissions(
            people: .see, bots: .use, requests: nil, tasks: nil, integrations: false, deleteConversations: false,
            configureSpace: false),
        status: .active)
}
