import ComposableArchitecture
import Foundation
import SwiftUI
import Testing
import TurgaiModels

@testable import TurgaiClient

/// The conversation key in the app: what it asks for is done, it's told how the call and the open
/// conversation stand, and the list opens conversations as it always has, whatever the key shows.
@MainActor
struct ConversationKeyTests {
    private let dinner = ConversationID(rawValue: "dinner")

    /// Signed in, with the conversation open and nothing held in it: the key told so.
    private var withDinnerOpen: AppFeature.State {
        var state = AppFeature.State(server: .own(.onThisMac))
        state.chat = ChatFeature.State(connection: .connected(botID: BotID(rawValue: "conversation")), open: .told(dinner))
        state.key = ConversationKeyFeature.State(conversation: .open)
        return state
    }

    private func store(_ state: AppFeature.State, ended: LockIsolated<Int>) -> TestStoreOf<AppFeature> {
        // Each call its own events, held open until it's ended.
        let calls = LockIsolated<[AsyncThrowingStream<CallEvent, any Error>.Continuation]>([])
        let store = TestStore(initialState: state) {
            AppFeature()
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

    @Test("the key tapped starts a call in the open conversation, its sheet showing the voice; tapped again, it ends")
    func theKeyStartsAndEndsACall() async {
        let ended = LockIsolated(0)
        let store = store(withDinnerOpen, ended: ended)

        await store.send(.key(.view(.tapped)))
        await store.receive(\.call.started)
        #expect(store.state.key.sheet == .voice)
        #expect(store.state.key.call == .held)

        await store.send(.key(.view(.tapped)))
        await store.receive(\.call.end)
        #expect(store.state.key.sheet == .down)
        #expect(!store.state.call.line.isHeld)
        await store.finish()
        #expect(ended.value == 1)
    }

    @Test("slid up to the chat, the call ends; slid down to the voice, it starts again; ✕ ends it all")
    func slidingUpAndDownAndClosing() async {
        let ended = LockIsolated(0)
        let store = store(withDinnerOpen, ended: ended)

        await store.send(.key(.view(.tapped)))
        await store.receive(\.call.started)

        // What's written isn't heard.
        await store.send(.key(.view(.slidUp)))
        await store.receive(\.call.end)
        #expect(store.state.key.sheet == .chat)
        #expect(!store.state.call.line.isHeld)

        await store.send(.key(.view(.slidDown)))
        await store.receive(\.call.started)
        #expect(store.state.key.sheet == .voice)
        #expect(store.state.call.line.isHeld)

        await store.send(.key(.view(.closed)))
        await store.receive(\.call.end)
        #expect(store.state.key.sheet == .down)
        #expect(!store.state.call.line.isHeld)
        await store.finish()
        #expect(ended.value == 2)
    }

    @Test("tapped with no conversation open, the latest opens where they are, not over the spaces, and the call starts as it opens")
    func aTapWithNothingOpen() async {
        var state = AppFeature.State(server: .own(.onThisMac))
        state.chat = ChatFeature.State(connection: .connected(botID: BotID(rawValue: "conversation")))
        let store = store(state, ended: LockIsolated(0))

        await store.send(.key(.view(.tapped)))
        await store.receive(\.sidebar.openLatest)
        #expect(store.state.key.sheet == .voice)
        #expect(store.state.key.waits == .call)
        #expect(store.state.compactColumn == .sidebar)

        // Open, its messages not read yet: the key's told, and the call starts.
        await store.send(.chat(.open(dinner, in: Self.space)))
        await store.receive(\.key.conversationIs)
        await store.receive(\.call.started)
        #expect(store.state.key.waits == .nothing)
        await store.skipInFlightEffects()
    }

    @Test("a conversation chosen in the list opens over the spaces as it always has, whatever the key's sheet shows")
    func theListIsTheListsWhateverTheKeyShows() async {
        var state = withDinnerOpen
        state.key.sheet = .voice
        let store = store(state, ended: LockIsolated(0))

        await store.send(.sidebar(.delegate(.chosen)))
        #expect(store.state.compactColumn == .detail)
    }

    @Test("the chat's call button starts a call in the open conversation, and ends it, the key's sheet as it was")
    func theChatsButtonCalls() async {
        let ended = LockIsolated(0)
        let store = store(withDinnerOpen, ended: ended)

        await store.send(.chat(.view(.callTapped)))
        await store.receive(\.call.started)
        #expect(store.state.key.sheet == .down)

        await store.send(.chat(.view(.callTapped)))
        await store.receive(\.call.end)
        #expect(!store.state.call.line.isHeld)
        await store.finish()
        #expect(ended.value == 1)
    }

    @Test("no call starts with no conversation open")
    func noCallWithNoConversation() async {
        var state = AppFeature.State(server: .own(.onThisMac))
        state.chat = ChatFeature.State(connection: .connected(botID: nil))
        let store = store(state, ended: LockIsolated(0))
        await store.send(.chat(.view(.callTapped)))
        await store.finish()
        #expect(store.state.call.line == .none)
    }

    @Test("a call is held in one conversation: opening another ends it")
    func openingAnotherEndsTheCall() async {
        let ended = LockIsolated(0)
        let store = store(withDinnerOpen, ended: ended)

        await store.send(.chat(.view(.callTapped)))
        await store.receive(\.call.started)
        await store.send(.sidebar(.delegate(.open(ConversationID(rawValue: "trip"), in: Self.space))))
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

/// The conversation key on its own: what its sheet shows, and what it asks for, from what it's told.
@MainActor
struct ConversationKeyFeatureTests {
    @Test("tapped with a conversation open, its sheet shows the voice and it asks for a call; tapped with one held, it's down and asks for its end")
    func tapped() async {
        let store = TestStore(initialState: ConversationKeyFeature.State(conversation: .open)) { ConversationKeyFeature() }
        await store.send(.view(.tapped)) { $0.sheet = .voice }
        await store.receive(\.delegate.startCall)
        await store.send(.callIs(.held)) { $0.call = .held }
        await store.send(.view(.tapped)) { $0.sheet = .down }
        await store.receive(\.delegate.endCall)
    }

    @Test("tapped with none open, it asks for the latest, and for the call once it's told one's open")
    func tappedWithNoneOpen() async {
        let store = TestStore(initialState: ConversationKeyFeature.State()) { ConversationKeyFeature() }
        await store.send(.view(.tapped)) {
            $0.sheet = .voice
            $0.waits = .call
        }
        await store.receive(\.delegate.openLatest)
        await store.send(.conversationIs(.open)) {
            $0.conversation = .open
            $0.waits = .nothing
        }
        await store.receive(\.delegate.startCall)
    }

    @Test("closed before its conversation opens, it forgets the call it waited for")
    func closedForgets() async {
        let store = TestStore(initialState: ConversationKeyFeature.State()) { ConversationKeyFeature() }
        await store.send(.view(.tapped)) {
            $0.sheet = .voice
            $0.waits = .call
        }
        await store.receive(\.delegate.openLatest)
        await store.send(.view(.closed)) {
            $0.sheet = .down
            $0.waits = .nothing
        }
        await store.receive(\.delegate.putAway)
        await store.send(.conversationIs(.open)) { $0.conversation = .open }
    }

    @Test("slid up, it asks for the chat and the call's end; slid down, for the voice and a call again")
    func slid() async {
        let store = TestStore(initialState: ConversationKeyFeature.State(sheet: .voice, call: .held, conversation: .open)) {
            ConversationKeyFeature()
        }
        await store.send(.view(.slidUp)) { $0.sheet = .chat }
        await store.receive(\.delegate.bringUp)
        await store.receive(\.delegate.endCall)
        await store.send(.callIs(.none)) { $0.call = .none }
        await store.send(.view(.slidDown)) { $0.sheet = .voice }
        await store.receive(\.delegate.putAway)
        await store.receive(\.delegate.startCall)
    }
}
