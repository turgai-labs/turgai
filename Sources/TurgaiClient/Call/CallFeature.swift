import ComposableArchitecture
import Foundation
import TurgaiModels

/// A spoken conversation with a conversation's bot: it starts in the conversation it's asked to,
/// says what's being heard and whether the bot's voice is heard, ends as asked or by itself, and says
/// how it ended for a moment. It knows nothing of what shows the conversation.
@Reducer
package struct CallFeature {
    @ObservableState
    package struct State: Equatable {
        /// The call: none, starting, open, or just over.
        package var line = Line.none
        /// Whether the bot's voice is heard in it.
        package var voice = CallVoice.quiet
        /// The person's preferences: what speaking over the bot does in a call, and the main language
        /// they talk with bots in, are among them.
        @SharedReader(.preferences) package var preferences

        package init(line: Line = .none, voice: CallVoice = .quiet) {
            self.line = line
            self.voice = voice
        }

        /// How a call is held: cutting in, until they choose otherwise, and in their main language on
        /// this device.
        var settings: CallSettings {
            CallSettings(speakingOver: preferences.speakingOver ?? .interrupts, language: preferences.mainLanguage)
        }
    }

    /// A call: none, starting, open, or just over, said for a moment.
    package enum Line: Equatable, Sendable {
        case none
        /// Asking for the microphone, and getting what hears ready.
        case starting
        /// Held: what's being said now, so far, or nothing while no one speaks.
        case open(hearing: String)
        /// Ended, as asked.
        case ended
        /// It couldn't be held, or ended by itself, and why.
        case failed(String)

        /// Whether one is held, or being started.
        package var isHeld: Bool {
            switch self {
            case .starting, .open: true
            case .none, .ended, .failed: false
            }
        }
    }

    package enum Action: Equatable {
        /// A call in `conversation` starts: nothing while one's held.
        case start(ConversationID)
        /// The call held ends: nothing while none is.
        case end
        /// It started: it hears.
        case started
        /// Something happened in it.
        case event(CallEvent)
        /// It's over by itself: with why, when it failed.
        case ended(why: String?)
        /// How it ended has been said for long enough.
        case cleared
    }

    private enum CancelID {
        case call
        /// How a call ended, said for a moment.
        case over
    }

    /// How long a call's end is said: a done call briefly, a failed one long enough to read why.
    private static let endSaid: Duration = .milliseconds(1500)
    private static let failureSaid: Duration = .seconds(4)

    @Dependency(\.voice) package var voice
    @Dependency(\.continuousClock) package var clock

    package init() {}

    package var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .start(let conversation):
                guard !state.line.isHeld else { return .none }
                state.line = .starting
                state.voice = .quiet
                return .merge(
                    .cancel(id: CancelID.over),
                    .run { [settings = state.settings] send in
                        do {
                            let events = try await voice.start(conversation, settings)
                            await send(.started)
                            for try await event in events { await send(.event(event)) }
                            await send(.ended(why: nil))
                        } catch is CancellationError {
                            // Ended by whoever held it.
                        } catch {
                            await send(.ended(why: String(describing: error)))
                        }
                    }
                    .cancellable(id: CancelID.call, cancelInFlight: true))

            case .end:
                guard state.line.isHeld else { return .none }
                state.line = .ended
                state.voice = .quiet
                return .merge(
                    .cancel(id: CancelID.call), .run { _ in await voice.end() }, clearing(after: Self.endSaid))

            case .started:
                if case .starting = state.line { state.line = .open(hearing: "") }
                return .none

            case .event(let event):
                guard state.line.isHeld else { return .none }
                switch event {
                case .hearing(let text): state.line = .open(hearing: text)
                case .voice(let voice): state.voice = voice
                }
                return .none

            case .ended(let why):
                state.line = why.map(Line.failed) ?? .ended
                state.voice = .quiet
                return .merge(
                    .cancel(id: CancelID.call), .run { _ in await voice.end() },
                    clearing(after: why == nil ? Self.endSaid : Self.failureSaid))

            case .cleared:
                if !state.line.isHeld { state.line = .none }
                return .none
            }
        }
    }

    /// How a call ended, no longer said once `said` has passed.
    private func clearing(after said: Duration) -> Effect<Action> {
        .run { send in
            try await clock.sleep(for: said)
            await send(.cleared)
        }
        .cancellable(id: CancelID.over, cancelInFlight: true)
    }
}
