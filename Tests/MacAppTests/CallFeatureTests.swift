import ComposableArchitecture
import Foundation
import Testing
import TurgaiModels

@testable import TurgaiClient

/// A call, on its own: it starts in the conversation it's asked to, says what's heard and whether
/// the bot's voice is heard, ends as asked or by itself, and says how it ended for a moment.
@MainActor
struct CallFeatureTests {
    private let dinner = ConversationID(rawValue: "dinner")

    @Test("started, it's starting until what hears is ready, then says what's heard; ended, it says so for a moment")
    func startedAndEnded() async {
        let (events, call) = AsyncThrowingStream<CallEvent, any Error>.makeStream()
        let started = LockIsolated<[ConversationID]>([])
        let settings = LockIsolated<[CallSettings]>([])
        let ended = LockIsolated(0)
        let clock = TestClock()
        let store = TestStore(initialState: CallFeature.State()) {
            CallFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.voice.start = { conversation, held in
                started.withValue { $0.append(conversation) }
                settings.withValue { $0.append(held) }
                return events
            }
            $0.voice.end = { ended.withValue { $0 += 1 } }
        }

        await store.send(.start(dinner)) { $0.line = .starting }
        await store.receive(\.started) { $0.line = .open(hearing: "") }
        #expect(started.value == [dinner])
        // Talking together, and in the device's own language, until they choose otherwise.
        #expect(settings.value == [CallSettings(speakingOver: .joins, language: nil)])

        call.yield(.hearing("plan"))
        await store.receive(\.event) { $0.line = .open(hearing: "plan") }
        call.yield(.hearing(""))
        await store.receive(\.event) { $0.line = .open(hearing: "") }

        // Started again while held: nothing.
        await store.send(.start(dinner))

        await store.send(.end) { $0.line = .ended }
        await clock.advance(by: .milliseconds(1500))
        await store.receive(\.cleared) { $0.line = .none }
        await store.finish()
        #expect(ended.value == 1)
    }

    @Test("the bot's voice is said as it starts and stops")
    func theBotsVoice() async {
        let (events, call) = AsyncThrowingStream<CallEvent, any Error>.makeStream()
        let clock = TestClock()
        let store = TestStore(initialState: CallFeature.State()) {
            CallFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.voice.start = { _, _ in events }
            $0.voice.end = {}
        }

        await store.send(.start(dinner)) { $0.line = .starting }
        await store.receive(\.started) { $0.line = .open(hearing: "") }
        call.yield(.voice(.speaking))
        await store.receive(\.event) { $0.voice = .speaking }
        call.yield(.voice(.quiet))
        await store.receive(\.event) { $0.voice = .quiet }

        // Over by itself.
        call.finish()
        await store.receive(\.ended) { $0.line = .ended }
        await clock.advance(by: .milliseconds(1500))
        await store.receive(\.cleared) { $0.line = .none }
    }

    @Test("one that can't be held, as when the microphone is refused, says why long enough to read it")
    func oneThatCantBeHeldSaysWhy() async {
        struct Refused: Error, CustomStringConvertible {
            var description: String { "The microphone isn't allowed." }
        }
        let ended = LockIsolated(0)
        let clock = TestClock()
        let store = TestStore(initialState: CallFeature.State()) {
            CallFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.voice.start = { _, _ in throw Refused() }
            $0.voice.end = { ended.withValue { $0 += 1 } }
        }

        await store.send(.start(dinner)) { $0.line = .starting }
        await store.receive(\.ended) { $0.line = .failed("The microphone isn't allowed.") }
        await clock.advance(by: .seconds(4))
        await store.receive(\.cleared) { $0.line = .none }
        await store.finish()
        #expect(ended.value == 1)
    }

    @Test("ended with none held, nothing happens")
    func endedWithNoneHeld() async {
        let store = TestStore(initialState: CallFeature.State()) { CallFeature() }
        await store.send(.end)
    }
}
