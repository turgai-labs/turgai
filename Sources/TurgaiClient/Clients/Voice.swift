import ComposableArchitecture
import Foundation
import OSLog
import TurgaiModels

#if canImport(AVFAudio)
    import AnySpeechModel
    import LocalSpeech
#endif

/// What happens in a spoken conversation, as the chat shows it.
package enum CallEvent: Equatable, Sendable {
    /// What the person is saying now, so far: shown while they say it, and nothing between turns.
    case hearing(String)
}

/// A spoken conversation with a conversation's bot: the person speaks and is heard, and the bot's
/// reply is spoken back. However it's done, on the device or elsewhere, the chat only starts it,
/// shows what's heard, and ends it: what's said reaches the bot, and its reply is spoken, by the
/// call itself.
@DependencyClient
package struct Voice: Sendable {
    /// Starts a call in `conversation`, which the app's connection has open: what to show of it,
    /// until it's ended or it fails.
    package var start:
        @Sendable (_ conversation: ConversationID) async throws -> AsyncThrowingStream<CallEvent, any Error>
    /// Ends the call: nothing more is heard or spoken.
    package var end: @Sendable () async -> Void
}

extension Voice: DependencyKey {
    package static let liveValue: Voice = {
        #if canImport(AVFAudio)
            return .onDevice()
        #else
            return Voice(start: { _ in throw NoVoice() }, end: {})
        #endif
    }()
}

extension DependencyValues {
    package var voice: Voice {
        get { self[Voice.self] }
        set { self[Voice.self] = newValue }
    }
}

/// This device can't hold a spoken conversation.
package struct NoVoice: Error, CustomStringConvertible {
    package var description: String { "This device can't hear or speak." }
}

/// What of a reply is new since it was last given: a reply comes whole each time, and what speaks
/// it wants only what it hasn't spoken yet.
struct ReplyPieces: Equatable, Sendable {
    enum Next: Equatable, Sendable {
        /// Nothing new.
        case nothing
        /// More of the same reply.
        case more(String)
        /// Another reply, or one written over: what was being spoken isn't what it says any more.
        case anew(String)
    }

    private var given = ""

    /// What's new in `reply`, which is the whole of it so far.
    mutating func take(_ reply: String) -> Next {
        defer { given = reply }
        if reply == given { return .nothing }
        if reply.hasPrefix(given) { return .more(String(reply.dropFirst(given.count))) }
        return .anew(reply)
    }
}

#if canImport(AVFAudio)
    private let log = Logger(subsystem: "Turgai", category: "voice")

    extension Voice {
        /// A call held on the device: Apple's recognizer hears, in the device's language, and
        /// Apple's voice speaks, so nothing leaves it as audio. What's heard is said in the
        /// conversation over the app's connection, as if typed, and the reply that comes back over
        /// it is spoken as it's written.
        package static func onDevice(locale: Locale = .current) -> Voice {
            let call = DeviceCall(locale: locale)
            return Voice(
                start: { conversation in
                    @Dependency(\.chat) var chat
                    return try await call.start(in: conversation, over: chat)
                },
                end: { await call.end() })
        }
    }

    /// A call on the device, in one conversation: what it hears it says there, and the reply it
    /// hears of there it speaks, what's new of it as it comes.
    private actor DeviceCall {
        private let locale: Locale
        private var call: VoiceCall?
        /// Hears the conversation's replies, while the call is held.
        private var replies: Task<Void, Never>?
        private var pieces = ReplyPieces()
        /// Where the reply being spoken gets its text.
        private var writing: AsyncStream<String>.Continuation?

        init(locale: Locale) {
            self.locale = locale
        }

        func start(in conversation: ConversationID, over chat: LiveClient) async throws
            -> AsyncThrowingStream<CallEvent, any Error>
        {
            await end()
            let call = VoiceCall(
                hearing: SystemSpeechTranscriptionModel(locale: locale), voice: SystemSpeechSynthesisModel())
            self.call = call
            let heard = try await call.start()
            replies = Task { [weak self] in
                for await event in await chat.events() where event.conversationID == conversation {
                    switch event.payload {
                    case .turnPartial(_, _, let reply): await self?.replied(reply.text, whole: false)
                    case .turnCompleted(_, _, let message): await self?.replied(message.text, whole: true)
                    default: break
                    }
                }
            }
            return AsyncThrowingStream { continuation in
                let work = Task {
                    do {
                        for try await event in heard {
                            switch event {
                            case .partial(_, let text):
                                continuation.yield(.hearing(text))
                            case .final(_, let text):
                                continuation.yield(.hearing(""))
                                let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !said.isEmpty else { continue }
                                // Said in the conversation the connection has open, as if typed.
                                try await chat.send(.message(SendMessageRequest(id: MessageID(), text: said, to: [])))
                            case .failed(_, let reason):
                                log.info("A turn of speech wasn't made out: \(reason, privacy: .public)")
                            }
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
                continuation.onTermination = { _ in work.cancel() }
            }
        }

        /// The reply as far as it's written, or `whole` as it ended: what's new of it is spoken.
        private func replied(_ text: String, whole: Bool) {
            guard let call else { return }
            switch pieces.take(text) {
            case .nothing: break
            case .more(let piece): speak(piece, on: call)
            case .anew(let reply):
                // What it was saying isn't the reply any more: it says this one, from its start.
                writing?.finish()
                writing = nil
                speak(reply, on: call)
            }
            if whole {
                writing?.finish()
                writing = nil
                pieces = ReplyPieces()
            }
        }

        /// `piece` spoken after what the reply being spoken has so far, or as the start of one.
        private func speak(_ piece: String, on call: VoiceCall) {
            if let writing {
                writing.yield(piece)
                return
            }
            let (text, writing) = AsyncStream.makeStream(of: String.self)
            self.writing = writing
            writing.yield(piece)
            Task {
                do {
                    try await call.say(text)
                } catch {
                    log.error("A reply wasn't spoken: \(error, privacy: .public)")
                }
            }
        }

        func end() async {
            replies?.cancel()
            replies = nil
            writing?.finish()
            writing = nil
            pieces = ReplyPieces()
            await call?.end()
            call = nil
        }
    }
#endif
