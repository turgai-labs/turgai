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

    private func store(open: Bool = true) -> TestStoreOf<ChatFeature> {
        TestStore(
            initialState: ChatFeature.State(
                connection: .connected(botID: BotID(rawValue: "conversation")), open: open ? .told(dinner) : nil)
        ) {
            ChatFeature()
        }
    }

    @Test("speaking asks for a call; writing then asks for its end; reading after writing asks nothing")
    func speakingWritingReading() async {
        let store = store()
        await store.send(.view(.speak)) { $0.mode = .speaking }
        await store.receive(\.delegate, .startSpeaking)
        await store.send(.view(.write(.keySheet))) { $0.mode = .writing(.keySheet) }
        await store.receive(\.delegate, .stopSpeaking)
        await store.send(.view(.read)) { $0.mode = .reading }
    }

    @Test("writing with no conversation open asks for one")
    func writingWithNoneOpen() async {
        let store = store(open: false)
        await store.send(.view(.write(.keySheet))) { $0.mode = .writing(.keySheet) }
        await store.receive(\.delegate, .wantsAConversation)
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

/// Speaking in the workspace: what the chat asks for is done, a call started or ended, and the
/// conversation that's spoken in opened when none is.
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
        await store.send(.chat(.view(.write(.keySheet))))
        await store.receive(\.call.end)
        #expect(store.state.chat.mode == .writing(.keySheet))

        await store.send(.chat(.view(.speak)))
        await store.receive(\.call.started)
        await store.send(.chat(.view(.read)))
        await store.receive(\.call.end)
        await store.finish()
        #expect(ended.value == 2)
    }

    @Test("speaking with no conversation open opens the latest where they are, and the call starts as it opens")
    func speakingWithNothingOpen() async {
        var state = Workspace.State()
        state.chat = ChatFeature.State(connection: .connected(botID: BotID(rawValue: "conversation")))
        let store = store(state, ended: LockIsolated(0))

        await store.send(.chat(.view(.speak)))
        await store.receive(\.spaces.openLatest)
        #expect(store.state.compactColumn == .sidebar)

        // Open, its messages not read yet: they still speak, so the call starts.
        await store.send(.chat(.open(dinner, in: Self.space)))
        await store.receive(\.call.started)
        await store.skipInFlightEffects()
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
        #expect(store.state.chat.mode == .writing(.column))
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

    private static let space = SpaceSummary(
        id: SpaceID(rawValue: "family"), name: "Family",
        permissions: SpacePermissions(
            people: .see, bots: .use, requests: nil, tasks: nil, integrations: false, deleteConversations: false,
            configureSpace: false),
        status: .active)
}
