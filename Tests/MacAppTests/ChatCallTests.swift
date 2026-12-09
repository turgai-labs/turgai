import ComposableArchitecture
import Foundation
import Testing
import TurgaiModels

@testable import TurgaiClient

/// A spoken conversation in the open one: the chat starts it, shows what's being heard, and ends
/// it. What's said reaches the bot, and its reply is spoken, by the call itself.
@MainActor
struct ChatCallTests {
    private let dinner = ConversationID(rawValue: "dinner")

    private var open: ChatFeature.State {
        ChatFeature.State(connection: .connected(botID: BotID(rawValue: "conversation")), open: .told(dinner))
    }

    /// The call's button starts a call in the open conversation: it's starting until what hears is
    /// ready, then what's being said shows as it's heard. Tapped again, the call ends.
    @Test
    func theButtonStartsACallAndEndsIt() async {
        let (events, call) = AsyncThrowingStream<CallEvent, any Error>.makeStream()
        let started = LockIsolated<[ConversationID]>([])
        let modes = LockIsolated<[CallSettings]>([])
        let ended = LockIsolated(0)
        let store = TestStore(initialState: open) {
            ChatFeature()
        } withDependencies: {
            $0.voice.start = { conversation, settings in
                started.withValue { $0.append(conversation) }
                modes.withValue { $0.append(settings) }
                return events
            }
            $0.voice.end = { ended.withValue { $0 += 1 } }
        }

        await store.send(.view(.callTapped)) { $0.call = .starting }
        await store.receive(\.callStarted) { $0.call = .on(hearing: "") }
        #expect(started.value == [dinner])
        // Cutting in, and in the device's own language, until they choose otherwise.
        #expect(modes.value == [CallSettings(speakingOver: .interrupts, language: nil)])

        call.yield(.hearing("plan"))
        await store.receive(\.callEvent) { $0.call = .on(hearing: "plan") }
        call.yield(.hearing("plan dinner"))
        await store.receive(\.callEvent) { $0.call = .on(hearing: "plan dinner") }
        call.yield(.hearing(""))
        await store.receive(\.callEvent) { $0.call = .on(hearing: "") }

        await store.send(.view(.callTapped)) { $0.call = .off }
        await store.finish()
        #expect(ended.value == 1)
    }

    /// A call that can't be held, as when the microphone is refused, says why, and is ended.
    @Test
    func aCallThatCantBeHeldSaysWhy() async {
        struct Refused: Error, CustomStringConvertible {
            var description: String { "The microphone isn't allowed." }
        }
        let ended = LockIsolated(0)
        let store = TestStore(initialState: open) {
            ChatFeature()
        } withDependencies: {
            $0.voice.start = { _, _ in throw Refused() }
            $0.voice.end = { ended.withValue { $0 += 1 } }
        }

        await store.send(.view(.callTapped)) { $0.call = .starting }
        await store.receive(\.callEnded) { $0.call = .failed("The microphone isn't allowed.") }
        await store.finish()
        #expect(ended.value == 1)
    }

    /// No call starts while nothing can be said: with no conversation open.
    @Test
    func noCallStartsWithNoConversationOpen() async {
        let store = TestStore(initialState: ChatFeature.State(connection: .connected(botID: nil))) {
            ChatFeature()
        }
        await store.send(.view(.callTapped))
    }

    /// A call is held in one conversation: opening another ends it.
    @Test
    func openingAnotherConversationEndsTheCall() async {
        let (events, _) = AsyncThrowingStream<CallEvent, any Error>.makeStream()
        let ended = LockIsolated(0)
        let trip = ConversationID(rawValue: "trip")
        let space = SpaceSummary(
            id: SpaceID(rawValue: "family"), name: "Family",
            permissions: SpacePermissions(
                people: .see, bots: .use, requests: nil, tasks: nil, integrations: false, deleteConversations: false,
                configureSpace: false),
            status: .active)
        let store = TestStore(initialState: open) {
            ChatFeature()
        } withDependencies: {
            $0.voice.start = { _, _ in events }
            $0.voice.end = { ended.withValue { $0 += 1 } }
            $0.chat.send = { _ in }
            $0.server.participants = { _, _ in [] }
            $0.server.people = { _ in [] }
        }
        store.exhaustivity = .off

        await store.send(.view(.callTapped))
        await store.receive(\.callStarted)
        await store.send(.open(trip, in: space))
        await store.finish()
        #expect(store.state.call == .off)
        #expect(ended.value == 1)
    }

    /// Cutting in, what's said goes to the bot at once, whatever it's doing.
    @Test
    func cuttingInWhatsSaidGoesAtOnce() {
        var turns = SpokenTurns(.interrupts)
        #expect(turns.heard("plan dinner") == "plan dinner")
        turns.startedSpeaking()
        #expect(turns.heard("and wine") == "and wine")
    }

    /// Waiting their turn, what's said while the bot answers or is being heard is held, and said as
    /// one once the reply has ended and been heard out: whichever of the two comes last.
    @Test
    func waitingWhatsSaidIsHeldUntilTheBotIsHeardOut() {
        var turns = SpokenTurns(.waits)
        // Nothing's going on: it's said at once.
        #expect(turns.heard("plan dinner") == "plan dinner")
        // The bot is answering, then speaking: what's said waits.
        #expect(turns.heard("and wine") == nil)
        turns.startedSpeaking()
        #expect(turns.heard("a red") == nil)
        // Its reply ended as text, but it's still being heard.
        #expect(turns.replyEnded() == nil)
        // Heard out: what waited is said, as one.
        #expect(turns.stoppedSpeaking() == "and wine a red")
        // That's a message of its own: the next waits for its reply in turn.
        #expect(turns.heard("thanks") == nil)
        #expect(turns.replyEnded() == "thanks")
    }

    /// A reply that's heard out before it ends as text, as a short one can be, still lets what
    /// waited go once it has ended.
    @Test
    func waitingAlsoEndsWhenTheReplyEndsLast() {
        var turns = SpokenTurns(.waits)
        _ = turns.heard("plan dinner")
        turns.startedSpeaking()
        #expect(turns.heard("and wine") == nil)
        #expect(turns.stoppedSpeaking() == nil)
        #expect(turns.replyEnded() == "and wine")
    }

    /// What's new in a reply that comes whole each time: more of the same is its end; one that
    /// doesn't go on from what was given is another, from its start.
    @Test
    func whatsNewInAReplyIsItsEndOrAllOfAnother() {
        var pieces = ReplyPieces()
        #expect(pieces.take("There's a") == .more("There's a"))
        #expect(pieces.take("There's a flight") == .more(" flight"))
        #expect(pieces.take("There's a flight") == .nothing)
        // Written over, as when more was said and the bot answers again.
        #expect(pieces.take("On Saturday") == .anew("On Saturday"))
        #expect(pieces.take("On Saturday there is.") == .more(" there is."))
    }
}
