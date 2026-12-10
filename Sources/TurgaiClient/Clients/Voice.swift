import ComposableArchitecture
import Foundation
import OSLog
import TurgaiModels

#if canImport(AVFAudio)
    import AnySpeechModel
    import LocalSpeech
#endif

/// A language a call can be held in, on this device.
package struct CallLanguage: Equatable, Hashable, Sendable, Identifiable {
    /// Its tag, such as `ru-RU`.
    package let id: String
    /// What it's called, in the device's own language.
    package let name: String

    package init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Whether this device can hold a call in a language now.
package enum LanguageReadiness: Equatable, Sendable {
    case ready
    /// What hears it has to be downloaded first.
    case needsDownload
    case downloading
    /// This device can't hear it.
    case unsupported
}

/// How a call is held: what speaking over the bot does, and the language it's held in.
package struct CallSettings: Equatable, Sendable {
    package var speakingOver: SpeakingOver
    /// The language's tag: none for the device's own.
    package var language: String?

    package init(speakingOver: SpeakingOver = .interrupts, language: String? = nil) {
        self.speakingOver = speakingOver
        self.language = language
    }
}

/// What a call does with something the person said, whole: says it to the bot now, or holds it until
/// the bot has answered and been heard out. It decides; the call does it.
struct SpokenTurns: Equatable, Sendable {
    let speakingOver: SpeakingOver
    /// A message was said and its reply hasn't ended.
    private var awaitingReply = false
    /// The reply is being spoken.
    private var speaking = false
    /// What was said meanwhile, in the order it was said.
    private var held: [String] = []

    init(_ speakingOver: SpeakingOver) {
        self.speakingOver = speakingOver
    }

    /// `text` was said: what's said to the bot now, if anything.
    mutating func heard(_ text: String) -> String? {
        switch speakingOver {
        case .interrupts:
            awaitingReply = true
            return text
        case .waits:
            held.append(text)
            return next()
        }
    }

    /// The reply started being spoken.
    mutating func startedSpeaking() {
        speaking = true
    }

    /// The reply ended, as text: what's said to the bot now, if anything.
    mutating func replyEnded() -> String? {
        awaitingReply = false
        return next()
    }

    /// The reply has been heard out, or was cut off: what's said to the bot now, if anything.
    mutating func stoppedSpeaking() -> String? {
        speaking = false
        return next()
    }

    /// What was held, said as one, once the bot isn't answering and isn't being heard.
    private mutating func next() -> String? {
        guard !awaitingReply, !speaking, !held.isEmpty else { return nil }
        defer { held = [] }
        awaitingReply = true
        return held.joined(separator: " ")
    }
}

/// What happens in a spoken conversation, as the chat shows it.
package enum CallEvent: Equatable, Sendable {
    /// What the person is saying now, so far: shown while they say it, and nothing between turns.
    case hearing(String)
    /// The bot's voice started, or stopped: only the call knows, as only it plays it.
    case voice(CallVoice)
}

/// Whether the bot's voice is being heard in a call: its reply being read aloud, or not.
package enum CallVoice: Equatable, Sendable {
    case quiet
    case speaking
}

/// A spoken conversation with a conversation's bot: the person speaks and is heard, and the bot's
/// reply is spoken back. However it's done, on the device or elsewhere, the chat only starts it,
/// shows what's heard, and ends it: what's said reaches the bot, and its reply is spoken, by the
/// call itself.
@DependencyClient
package struct Voice: Sendable {
    /// The languages a call can be held in on this device, by name.
    package var languages: @Sendable () async -> [CallLanguage] = { [] }
    /// Whether a call can be held in `language` now: none is the device's own.
    package var readiness: @Sendable (_ language: String?) async -> LanguageReadiness = { _ in .unsupported }
    /// Downloads what hearing `language` needs, onto this device.
    package var download: @Sendable (_ language: String?) async throws -> Void
    /// Starts a call in `conversation`, which the app's connection has open, held as `settings`
    /// say: what to show of it, until it's ended or it fails.
    package var start:
        @Sendable (_ conversation: ConversationID, _ settings: CallSettings) async throws
            -> AsyncThrowingStream<CallEvent, any Error>
    /// Ends the call: nothing more is heard or spoken.
    package var end: @Sendable () async -> Void
}

extension Voice: DependencyKey {
    package static let liveValue: Voice = {
        #if canImport(AVFAudio)
            return .onDevice()
        #else
            return Voice(
                languages: { [] }, readiness: { _ in .unsupported }, download: { _ in throw NoVoice() },
                start: { _, _ in throw NoVoice() }, end: {})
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
        /// A call held on the device: Apple's recognizer hears, in the language asked for or the
        /// device's own, and Apple's voice speaks, so nothing leaves it as audio. What's heard is
        /// said in the conversation over the app's connection, as if typed, and the reply that
        /// comes back over it is spoken as it's written.
        package static func onDevice() -> Voice {
            let call = DeviceCall()
            return Voice(
                languages: {
                    guard case .listed(let languages) = await SystemSpeechTranscriptionModel().languages() else {
                        return []
                    }
                    return languages.map { language in
                        CallLanguage(
                            id: language.tag,
                            name: Locale.current.localizedString(forIdentifier: language.tag) ?? language.tag)
                    }
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                },
                readiness: { language in
                    switch await SystemSpeechTranscriptionModel(locale: locale(of: language)).availability() {
                    case .ready: .ready
                    case .preparing: .downloading
                    case .missingAssets, .notPrepared: .needsDownload
                    case .unsupportedLanguage, .unsupportedDevice: .unsupported
                    }
                },
                download: { language in
                    try await SystemSpeechTranscriptionModel(locale: locale(of: language)).prepare()
                },
                start: { conversation, settings in
                    @Dependency(\.chat) var chat
                    return try await call.start(in: conversation, over: chat, as: settings)
                },
                end: { await call.end() })
        }

        /// The locale a call in `language` is heard in: the device's own for none.
        fileprivate static func locale(of language: String?) -> Locale {
            language.map(Locale.init(identifier:)) ?? .current
        }
    }

    /// A call on the device, in one conversation: what it hears it says there, and the reply it
    /// hears of there it speaks, what's new of it as it comes.
    private actor DeviceCall {
        private var call: VoiceCall?
        /// Hears the conversation's replies, while the call is held.
        private var replies: Task<Void, Never>?
        private var pieces = ReplyPieces()
        /// Where the reply being spoken gets its text.
        private var writing: AsyncStream<String>.Continuation?
        /// What's done with each thing said: said now, or held until the bot's been heard out.
        private var turns = SpokenTurns(.interrupts)
        /// The app's connection, while the call is held: what's said goes out on it.
        private var chat: LiveClient?
        /// Where what happens in the call is told, while it's held.
        private var events: AsyncThrowingStream<CallEvent, any Error>.Continuation?

        func start(in conversation: ConversationID, over chat: LiveClient, as settings: CallSettings) async throws
            -> AsyncThrowingStream<CallEvent, any Error>
        {
            await end()
            // It speaks the language it hears: one whose tag doesn't read is the device's own.
            let spoken: Language?
            do {
                spoken = try settings.language.map(Language.init(tag:))
            } catch {
                log.error("The call's language doesn't read: \(error, privacy: .public)")
                spoken = nil
            }
            let call = VoiceCall(
                hearing: SystemSpeechTranscriptionModel(locale: Voice.locale(of: settings.language)),
                voice: SystemSpeechSynthesisModel(), language: spoken,
                whenHeard: settings.speakingOver == .interrupts ? .stopsSpeaking : .keepsSpeaking)
            self.call = call
            self.chat = chat
            turns = SpokenTurns(settings.speakingOver)
            let heard = try await call.start()
            replies = Task { [weak self] in
                for await event in await chat.events() where event.conversationID == conversation {
                    switch event.payload {
                    case .turnPartial(_, _, let reply): await self?.replied(reply.text, whole: false)
                    case .turnCompleted(_, _, let message): await self?.replied(message.text, whole: true)
                    case .turnFailed: await self?.replyFailed()
                    default: break
                    }
                }
            }
            let (told, continuation) = AsyncThrowingStream.makeStream(of: CallEvent.self)
            events = continuation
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
                            try await self.heard(said)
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
            return told
        }

        /// `text`, which the person said: said to the bot now, or held until it's been heard out.
        private func heard(_ text: String) async throws {
            if let now = turns.heard(text) { try await say(now) }
        }

        /// `text` said in the conversation the connection has open, told as spoken in a call.
        private func say(_ text: String) async throws {
            try await chat?.send(
                .message(
                    SendMessageRequest(
                        id: MessageID(), text: text, to: [], context: MessageContext(facts: [.spoken]))))
        }

        /// What was held is said, now that the bot can hear it: nothing when nothing was.
        private func sayHeld(_ held: String?) async {
            guard let held else { return }
            do {
                try await say(held)
            } catch {
                log.error("What was said while it answered wasn't sent: \(error, privacy: .public)")
            }
        }

        /// The reply ended with none.
        private func replyFailed() async {
            await sayHeld(turns.replyEnded())
        }

        /// The reply has been heard out, or was cut off.
        private func stoppedSpeaking() async {
            events?.yield(.voice(.quiet))
            await sayHeld(turns.stoppedSpeaking())
        }

        /// The reply as far as it's written, or `whole` as it ended: what's new of it is spoken.
        private func replied(_ text: String, whole: Bool) async {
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
                await sayHeld(turns.replyEnded())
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
            turns.startedSpeaking()
            events?.yield(.voice(.speaking))
            Task {
                do {
                    try await call.say(text)
                } catch {
                    log.error("A reply wasn't spoken: \(error, privacy: .public)")
                }
                await self.stoppedSpeaking()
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
            chat = nil
            events?.finish()
            events = nil
        }
    }
#endif
