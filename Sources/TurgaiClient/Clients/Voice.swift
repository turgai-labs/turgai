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

/// What a call says in its conversation: the words this device heard; or the voice itself, as
/// it's spoken.
package enum CallSays: String, Equatable, Sendable {
    case words
    case voice
}

/// What a call plays of what answers it: its words, which this device speaks; or the voice that
/// comes with them.
package enum CallPlays: String, Equatable, Sendable {
    case words
    case voice
}

/// How a call is held: what it says in its conversation and what it plays of what answers it, each
/// this device's own to choose; what speaking over the bot does; and the language it's held in.
package struct CallSettings: Equatable, Sendable {
    package var says: CallSays
    package var plays: CallPlays
    package var speakingOver: SpeakingOver
    /// The language's tag: none for the device's own.
    package var language: String?

    package init(
        says: CallSays = .words, plays: CallPlays = .words, speakingOver: SpeakingOver = .joins,
        language: String? = nil
    ) {
        self.says = says
        self.plays = plays
        self.speakingOver = speakingOver
        self.language = language
    }
}

/// A reply's text as it comes: so far, while it's written; or whole, as it ended.
enum ReplyText: Equatable, Sendable {
    case soFar(String)
    case whole(String)

    var text: String {
        switch self {
        case .soFar(let text), .whole(let text): text
        }
    }
}

/// What a call does with something the person said, whole: says it to the bot now, or holds it until
/// the bot has answered and been heard out. It decides; the call does it.
struct SpokenTurns: Equatable, Sendable {
    let speakingOver: SpeakingOver
    /// Whether a message was said whose reply hasn't ended.
    private var reply = Reply.ended
    /// Whether the reply is being spoken.
    private var voice = CallVoice.quiet
    /// What was said meanwhile, in the order it was said.
    private var held: [String] = []

    init(_ speakingOver: SpeakingOver) {
        self.speakingOver = speakingOver
    }

    /// `text` was said: what's said to the bot now, if anything.
    mutating func heard(_ text: String) -> String? {
        switch speakingOver {
        case .interrupts, .joins:
            reply = .awaited
            return text
        case .waits:
            held.append(text)
            return next()
        }
    }

    /// The reply started being spoken.
    mutating func startedSpeaking() {
        voice = .speaking
    }

    /// The reply ended, as text: what's said to the bot now, if anything.
    mutating func replyEnded() -> String? {
        reply = .ended
        return next()
    }

    /// The reply has been heard out, or was cut off: what's said to the bot now, if anything.
    mutating func stoppedSpeaking() -> String? {
        voice = .quiet
        return next()
    }

    /// What was held, said as one, once the bot isn't answering and isn't being heard.
    private mutating func next() -> String? {
        guard reply == .ended, voice == .quiet, !held.isEmpty else { return nil }
        defer { held = [] }
        reply = .awaited
        return held.joined(separator: " ")
    }

    /// Whether a reply is awaited, or the last one has ended.
    private enum Reply: Equatable {
        case awaited
        case ended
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

    extension AudioChunk {
        /// It, as bytes a conversation carries: 16-bit samples.
        var bytes: Data {
            var data = Data(capacity: samples.count * 2)
            for sample in samples {
                withUnsafeBytes(of: Int16(max(-1, min(1, sample)) * Float(Int16.max)).littleEndian) { data.append(contentsOf: $0) }
            }
            return data
        }

        /// What its bytes are, as a media type says it.
        var mediaType: String { "audio/pcm;rate=\(sampleRate.hertz)" }

        /// The sound `bytes` are, as `mediaType` says: none for anything but 16-bit samples at a rate
        /// it says.
        init?(_ bytes: Data, of mediaType: String) {
            let parts = mediaType.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.first == "audio/pcm",
                let hertz = parts.dropFirst().first(where: { $0.hasPrefix("rate=") }).flatMap({ Int($0.dropFirst(5)) }),
                let rate = try? SampleRate(hertz: hertz)
            else { return nil }
            let samples = bytes.withUnsafeBytes { bytes in
                bytes.bindMemory(to: Int16.self).map { Float(Int16(littleEndian: $0)) / Float(Int16.max) }
            }
            self.init(samples: samples, sampleRate: rate)
        }
    }

    extension Voice {
        /// A call held on the device's microphone and speaker. Saying words, Apple's recognizer
        /// hears, in the language asked for or the device's own, what's heard is said in the
        /// conversation as if typed, and Apple's voice speaks the reply as it's written. Saying the
        /// voice, it goes to the conversation as it's spoken, and the voice that answers is played
        /// as it comes.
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
                    @Dependency(\.webSocketClient) var webSocketClient
                    return try await call.start(in: conversation, over: webSocketClient, as: settings)
                },
                end: { await call.end() })
        }

        /// The locale a call in `language` is heard in: the device's own for none.
        fileprivate static func locale(of language: String?) -> Locale {
            language.map(Locale.init(identifier:)) ?? .current
        }
    }

    /// A call on the device, in one conversation: what's said goes there, as words it heard or as
    /// the voice itself, and the reply comes from there, spoken by it or played as the bot's voice.
    private actor DeviceCall {
        /// The microphone and the speaker, while the call is held.
        private var audio: CallAudio?
        /// What hears on the device, in a call that says words.
        private var listener: SpeechListener?
        /// What speaks on the device, in a call that plays words.
        private var speaker: SpeechSpeaker?
        /// The message the person's voice is, as the conversation knows it, in a call that says it.
        private var voice: MessageID?
        /// Where the voice being played gets its sound.
        private var sound: AsyncThrowingStream<AudioChunk, any Error>.Continuation?
        /// What the bytes of the voice being played are, as its first said.
        private var soundType: String?
        /// What the call does: hears, or sends the voice.
        private var work: Task<Void, Never>?
        /// Hears the conversation's replies, while the call is held.
        private var replies: Task<Void, Never>?
        private var pieces = ReplyPieces()
        /// Where the reply being spoken gets its text.
        private var writing: AsyncStream<String>.Continuation?
        /// What's done with each thing said: said now, or held until the bot's been heard out.
        private var turns = SpokenTurns(.interrupts)
        /// The app's connection, and the conversation the call is held in, while it's held: what's
        /// said goes out on it, to that conversation.
        private var chat: (connection: WebSocketClient, conversation: ConversationID)?
        /// Where what happens in the call is told, while it's held.
        private var events: AsyncThrowingStream<CallEvent, any Error>.Continuation?

        func start(in conversation: ConversationID, over webSocketClient: WebSocketClient, as settings: CallSettings) async throws
            -> AsyncThrowingStream<CallEvent, any Error>
        {
            await end()
            let audio = CallAudio.device()
            self.audio = audio
            self.chat = (webSocketClient, conversation)
            turns = SpokenTurns(settings.speakingOver)
            let (told, continuation) = AsyncThrowingStream.makeStream(of: CallEvent.self)
            events = continuation
            if settings.plays == .words {
                // It speaks the language it hears: one whose tag doesn't read is the device's own.
                let spoken: Language?
                do {
                    spoken = try settings.language.map(Language.init(tag:))
                } catch {
                    log.error("The call's language doesn't read: \(error, privacy: .public)")
                    spoken = nil
                }
                speaker = SpeechSpeaker(model: SystemSpeechSynthesisModel(), language: spoken, output: audio.output)
            }
            switch settings.says {
            case .words:
                work = try await hearing(
                    from: audio, in: settings.language, stopping: settings.speakingOver == .interrupts,
                    telling: continuation)
            case .voice:
                work = try await sendingVoice(from: audio, to: conversation, over: webSocketClient, telling: continuation)
            }
            let plays = settings.plays
            replies = Task { [weak self] in
                for await event in await webSocketClient.events() where event.conversationID == conversation {
                    switch (event.payload, plays) {
                    // A bot's answer starts: what it is, said once, with its first part.
                    case (.frame(_, .start(let header), let id, _), _) where header.about?.author?.kind == .agent:
                        await self?.answers(id)
                    // Words that answer are spoken as they're written, and their rest once they're said.
                    case (.frame(_, .chunk(let text), let id, 0), .words):
                        if await self?.isAnswer(id) == true {
                            await self?.replied(.soFar(String(decoding: text, as: UTF8.self)))
                        }
                    case (.message(_, let message), .words) where message.author?.kind == .agent:
                        await self?.replied(.whole(message.text))
                    // A voice that answers is played as it comes, to its end once the answer's said:
                    // its sound says what it is as it starts.
                    case (.frame(_, let frame, let id, let part), .voice) where part != 0:
                        guard await self?.isAnswer(id) == true else { break }
                        switch frame {
                        case .start(let header): await self?.sounds(as: header.mediaType)
                        case .chunk(let bytes): await self?.play(bytes)
                        case .end: break
                        }
                    case (.message(_, let message), .voice) where message.author?.kind == .agent:
                        await self?.saidAll()
                    default: break
                    }
                }
            }
            continuation.onTermination = { [weak self] _ in Task { await self?.work?.cancel() } }
            return told
        }

        /// The person's voice sent to `conversation` as they speak, as one message being made, for
        /// its bot to hear.
        private func sendingVoice(
            from audio: CallAudio, to conversation: ConversationID, over webSocketClient: WebSocketClient,
            telling continuation: AsyncThrowingStream<CallEvent, any Error>.Continuation
        ) async throws -> Task<Void, Never> {
            guard await audio.source.requestAccess() else { throw NoVoice() }
            let microphone = try await audio.source.capture()
            let voice = MessageID()
            self.voice = voice
            return Task {
                do {
                    // Their voice starts once, saying what it is and that it's spoken; each stretch
                    // follows as a chunk. It's the message's sound: the part after its text.
                    var begun = false
                    for await stretch in microphone {
                        if !begun {
                            try await webSocketClient.send(
                                .frame(
                                    .start(Header(stretch.mediaType, about: About(kind: .spoken))), of: voice, part: 1,
                                    in: conversation))
                            begun = true
                        }
                        try await webSocketClient.send(.frame(.chunk(stretch.bytes), of: voice, part: 1, in: conversation))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }

        /// The person heard on the device, in `language`: what they say so far told as they say it,
        /// and each thing said, whole, said in the conversation. What's being spoken stops as they
        /// speak, when `stopping` says so.
        private func hearing(
            from audio: CallAudio, in language: String?, stopping: Bool,
            telling continuation: AsyncThrowingStream<CallEvent, any Error>.Continuation
        ) async throws -> Task<Void, Never> {
            let listener = SpeechListener(
                model: SystemSpeechTranscriptionModel(locale: Voice.locale(of: language)), source: audio.source)
            self.listener = listener
            let heard = try await listener.listen()
            return Task {
                do {
                    for try await event in heard {
                        switch event {
                        case .partial(_, let text):
                            if stopping { await self.hush() }
                            continuation.yield(.hearing(text))
                        case .final(_, let text):
                            if stopping { await self.hush() }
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
        }

        /// What's being spoken or played stops, mid-sentence.
        private func hush() async {
            await speaker?.stop()
            await audio?.output.stop()
        }

        /// `bytes` of the bot's voice, which are `type` when they're its first, played after what's
        /// playing of it, or as its start.
        /// The bot's messages being made, which answer: those whose first part said a bot makes them.
        private var answers: Set<MessageID> = []

        private func answers(_ message: MessageID) { answers.insert(message) }

        private func isAnswer(_ message: MessageID) -> Bool { answers.contains(message) }

        /// The bot's voice is `type` from now on, as its sound said when it started.
        private func sounds(as type: String) { soundType = type }

        private func play(_ bytes: Data) async {
            guard let audio, let soundType, let stretch = AudioChunk(bytes, of: soundType) else { return }
            if let sound {
                sound.yield(stretch)
                return
            }
            let (playing, sound) = AsyncThrowingStream.makeStream(of: AudioChunk.self)
            self.sound = sound
            sound.yield(stretch)
            turns.startedSpeaking()
            events?.yield(.voice(.speaking))
            Task {
                do {
                    try await audio.output.play(playing)
                } catch {
                    log.error("The bot's voice wasn't played: \(error, privacy: .public)")
                }
                await self.stoppedSpeaking()
            }
        }

        /// The bot has said all of its reply: what's left of its voice is played out.
        private func saidAll() async {
            sound?.finish()
            sound = nil
            await sayHeld(turns.replyEnded())
        }

        /// `text`, which the person said: said to the bot now, or held until it's been heard out.
        private func heard(_ text: String) async throws {
            if let now = turns.heard(text) { try await say(now) }
        }

        /// `text` said in the conversation the call is held in, as something spoken.
        private func say(_ text: String) async throws {
            guard let chat else { return }
            try await chat.connection.send(
                .message(SendMessageRequest(id: MessageID(), text: text, to: [], kind: .spoken), in: chat.conversation))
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

        /// The reply has been heard out, or was cut off.
        private func stoppedSpeaking() async {
            events?.yield(.voice(.quiet))
            await sayHeld(turns.stoppedSpeaking())
        }

        /// The reply as far as it's written, or whole as it ended: what's new of it is spoken.
        private func replied(_ reply: ReplyText) async {
            guard let speaker else { return }
            switch pieces.take(reply.text) {
            case .nothing: break
            case .more(let piece): speak(piece, with: speaker)
            case .anew(let reply):
                // What it was saying isn't the reply any more: it says this one, from its start.
                writing?.finish()
                writing = nil
                speak(reply, with: speaker)
            }
            guard case .whole = reply else { return }
            writing?.finish()
            writing = nil
            pieces = ReplyPieces()
            await sayHeld(turns.replyEnded())
        }

        /// `piece` spoken after what the reply being spoken has so far, or as the start of one.
        private func speak(_ piece: String, with speaker: SpeechSpeaker) {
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
                    await speaker.stop()
                    try await speaker.speak(text)
                } catch {
                    log.error("A reply wasn't spoken: \(error, privacy: .public)")
                }
                await self.stoppedSpeaking()
            }
        }

        func end() async {
            replies?.cancel()
            replies = nil
            work?.cancel()
            work = nil
            writing?.finish()
            writing = nil
            sound?.finish()
            sound = nil
            soundType = nil
            answers = []
            pieces = ReplyPieces()
            // The voice has ended: it says so.
            if let voice, let chat {
                do {
                    try await chat.connection.send(.frame(.end, of: voice, part: 1, in: chat.conversation))
                } catch {
                    log.error("The conversation wasn't told the voice ended: \(error, privacy: .public)")
                }
            }
            voice = nil
            await listener?.stop()
            listener = nil
            await speaker?.stop()
            speaker = nil
            await audio?.end()
            audio = nil
            chat = nil
            events?.finish()
            events = nil
        }
    }
#endif
