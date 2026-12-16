import AnyLanguageModel
import AnySpeechModel
import DistributedCluster
import DurableWorkflows
import EventSourcing
import Foundation
import Hail
import RunningActors
import Testing
import TurgaiAgents
import TurgaiCalls
import TurgaiPeople
import TurgaiSpaces

@testable import TurgaiBots
@testable import TurgaiConversations

/// What someone says aloud in a conversation, given as their voice arrives: its main bot's agent
/// hears it with its model that hears, what was said is theirs, said, as if typed, and the bot
/// answers it: aloud, with its model that talks, the sound coming as its answer is written.
struct SpokenInAConversationTests {
    /// A node whose agents answer with what they're told, hear with a model that hears, and talk
    /// with one that talks.
    private func node() throws -> @Sendable (inout ClusterSystemSettings) -> Void {
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("turgai-spoken-\(UUID())").path
        let agents = try HailRuntimeConfiguration().makeAgentRuntimePlugin(
            workspaceRoot: workspace,
            spawnConfigProvider: { AgentSpawnConfig(agentID: $0, interruptedTurns: .close) },
            modelEndpointProvider: { _, _ in AnswersWhatItsTold() },
            modelSelectionProvider: { _, _ in
                NonEmpty<[Model]>(
                    Model(id: try AgentModel("ollama/answers"), abilities: [.text]),
                    Model(id: try AgentModel("openai/hears"), abilities: [.hear]),
                    Model(id: try AgentModel("openai/talks"), abilities: [.talk]))
            },
            speechModelProvider: { model, _, _ -> (any SpeechModel)? in
                if model.id.rawValue == "talks" { Talks() } else { HearsAsItsSaid() }
            },
            authority: { system in TurgaiAuthority(deciding: .bySpace(system)) })
        return {
            $0.plugins.install(plugin: agents)
            $0.plugins.install(plugin: DurableWorkflowsPlugin())
        }
    }

    /// What's spoken and sent as the words heard is answered aloud all the same: the answer's
    /// sound comes with its text. What's written is answered in text alone.
    @Test(.timeLimit(.minutes(1)))
    func spokenWordsAreAnsweredAloudAndWrittenOnesInText() async throws {
        try await withClusterSystem(
            "words", store: MemoryEventStore(), hostsVirtualActors: true, people: [], installing: try node()
        ) { system in
            let id = try await madeSpace("Family", by: .ann, on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            let heard = Told()
            let ann = try await User.identified(by: .ann, on: system)
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            _ = try await ann.follow(.conversation(chat.address(in: id.address)), from: connection)
            let room = try await family.conversation(chat, for: .ann)
            try await ann.send(.join, to: room)

            try await ann.send(.message(Said(text: "Written", kind: .written)), to: room)
            _ = try #require(await heard.said(2, within: .seconds(30)), "what's written wasn't answered")
            #expect(await heard.sound().isEmpty)

            try await ann.send(.message(Said(text: "Spoken", kind: .spoken)), to: room)
            let said = try #require(await heard.said(4, within: .seconds(30)), "what's spoken wasn't answered")
            // The agent is given what was said with that it was spoken, and the model here says back
            // all it's given.
            #expect(said.last?.text.hasPrefix("Answered:") == true)
            #expect(said.last?.text.contains("Spoken") == true)
            let sound = await heard.sound()
            #expect(sound.map(\.type) == ["audio/pcm;rate=24000"])
            #expect(sound.first?.id == said.last?.id)
            try await ann.disconnect(connection)
        }
    }

    /// What a bot does while it answers is read from its agent in the conversation, which does it:
    /// thinking once it starts, idle once it has answered. Nothing of it is said in the room.
    @Test(.timeLimit(.minutes(1)))
    func aBotIsReadForWhatItsDoing() async throws {
        try await withClusterSystem(
            "doing", store: MemoryEventStore(), hostsVirtualActors: true, people: [], installing: try node()
        ) { system in
            let id = try await madeSpace("Family", by: .ann, on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            let ann = try await User.identified(by: .ann, on: system)
            let heard = Told()
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            _ = try await ann.follow(.conversation(chat.address(in: id.address)), from: connection)
            let room = try await family.conversation(chat, for: .ann)
            try await ann.send(.join, to: room)

            let agent = try await ConversationBot.agent(
                of: Role(try await family.mainBot().id.role), in: chat, of: id.address, on: system)
            // Read on Ann's behalf, as whoever shows her the conversation reads it.
            let chain = CallChain.start(try await family.scope(of: .ann), in: nil)
            let doing = Task { () -> [ParticipantStatus.Doing] in
                try await CallChain.$current.withValue(chain) {
                    var seen: [ParticipantStatus.Doing] = []
                    for try await activity in agent {
                        guard let doing = ParticipantStatus.Doing(activity) else { continue }
                        seen.append(doing)
                        if doing == .idle { break }
                    }
                    return seen
                }
            }
            // Once it's read, someone says something it answers.
            try await Task.sleep(for: .milliseconds(500))
            try await ann.send(.message(Said(text: "Hello")), to: room)

            let seen = try await doing.value
            #expect(seen.first == .thinking)
            #expect(seen.last == .idle)
            try await ann.disconnect(connection)
        }
    }

    /// What a person is doing in a conversation, as their app says, is read from them by whoever
    /// shows it to someone else in it, on that someone's behalf: typing, then not.
    @Test(.timeLimit(.minutes(1)))
    func aPersonIsReadForWhatTheyreDoing() async throws {
        try await withClusterSystem(
            "typing", store: MemoryEventStore(), hostsVirtualActors: true, people: [], installing: try node()
        ) { system in
            let id = try await madeSpace("Family", by: .ann, joinedBy: [.bob], on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            let address = chat.address(in: id.address)
            let ann = try await User.identified(by: .ann, on: system)

            let chain = CallChain.start(try await family.scope(of: .bob), in: nil)
            let doing = Task { () -> [ParticipantStatus.Doing] in
                try await CallChain.$current.withValue(chain) {
                    var seen: [ParticipantStatus.Doing] = []
                    for try await status in ann where status.place == address {
                        seen.append(status.doing)
                        if status.doing == .idle { break }
                    }
                    return seen
                }
            }
            try await Task.sleep(for: .milliseconds(500))
            try await ann.doing(.typing, in: address)
            try await ann.doing(.idle, in: address)
            #expect(try await doing.value == [.typing, .idle])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatsSaidAloudIsHeardSaidAndAnswered() async throws {
        try await withClusterSystem(
            "spoken", store: MemoryEventStore(), hostsVirtualActors: true, people: [], installing: try node()
        ) { system in
            let id = try await madeSpace("Family", by: .ann, on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            let heard = Told()
            let ann = try await User.identified(by: .ann, on: system)
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            _ = try await ann.follow(.conversation(chat.address(in: id.address)), from: connection)
            let room = try await family.conversation(chat, for: .ann)
            try await ann.send(.join, to: room)

            // Two stretches of Ann speaking, then she stops.
            let speaking = MessageID()
            let stretch = Data([1, 0, 2, 0, 3, 0, 4, 0])
            try await ann.send(
                .writing(
                    Writing(id: speaking, kind: .spoken, content: .bytes(stretch, of: "audio/pcm;rate=16000", final: false))),
                to: room)
            try await ann.send(
                .writing(Writing(id: speaking, kind: .spoken, content: .continuation(stretch, final: false))), to: room)

            let said = try #require(await heard.said(2, within: .seconds(30)), "it wasn't heard and answered")
            #expect(said.map(\.text) == ["What's the weather?", "Answered: What's the weather?"])
            #expect(said.first?.by == .participant(.person(Person(UserID.ann))))
            #expect(said.last.map { if case .participant(.bot) = $0.by { true } else { false } } == true)
            // Kept as text, as anything typed is.
            #expect(try await family.messages(of: chat, for: .ann).map(\.text) == said.map(\.text))
            // The answer's sound came too, as content of the bot's message while it was made, under
            // the id it's said with.
            let sound = await heard.sound()
            #expect(sound.map(\.type) == ["audio/pcm;rate=24000"])
            #expect(sound.first?.id == said.last?.id)
            #expect(sound.first?.bytes.isEmpty == false)

            try await ann.send(
                .writing(Writing(id: speaking, kind: .spoken, content: .continuation(Data(), final: true))), to: room)
            try await ann.disconnect(connection)
        }
    }
}

/// What a person's connection is told.
private actor Told {
    fileprivate var changes: [UserChange] = []

    func add(_ change: UserChange) { changes.append(change) }

    /// The first `count` messages said in a conversation it follows, once that many are, or none
    /// after `limit`.
    func said(_ count: Int, within limit: Duration) async -> [TurgaiConversations.Message]? {
        let deadline = ContinuousClock.now + limit
        while ContinuousClock.now < deadline {
            let said = changes.compactMap { change -> TurgaiConversations.Message? in
                guard case .conversation(_, .said(let message)) = change else { return nil }
                return message
            }
            if said.count >= count { return Array(said.prefix(count)) }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return nil }
        }
        return nil
    }
}

extension Told {
    /// The first bytes its bots' messages had besides their text, while they were made.
    func sound() -> [(id: MessageID, type: String, bytes: Data)] {
        changes.compactMap { change in
            guard case .conversation(_, .writing(_, let message, .bot)) = change,
                case .bytes(let bytes, let type, _) = message.content
            else { return nil }
            return (message.id, type, bytes)
        }
    }
}

/// A model that says each thing it's asked as one short stretch of sound.
private struct Talks: SpeechSynthesisModel {
    let modelID = "test/talks"

    func availability() async -> SpeechModelAvailability { .ready }
    func languages() async -> LanguageSupport { .unlisted }
    func voices() async throws -> [Voice] { [] }

    func synthesize(_ utterance: Utterance) -> AsyncThrowingStream<AudioChunk, any Error> {
        AsyncThrowingStream { continuation in
            do {
                continuation.yield(AudioChunk(samples: [0.1, 0.2, 0.3], sampleRate: try SampleRate(hertz: 24_000)))
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }
}

/// A model that hears "What's" in the first stretch of audio, and that all that was said is
/// "What's the weather?" in the second.
private struct HearsAsItsSaid: LiveSpeechTranscriptionModel {
    let modelID = "test/hears"

    func availability() async -> SpeechModelAvailability { .ready }
    func languages() async -> LanguageSupport { .unlisted }

    func transcribe(live audio: AsyncStream<AudioChunk>, options: TranscriptionOptions)
        -> AsyncThrowingStream<TranscriptionEvent, any Error>
    {
        AsyncThrowingStream { continuation in
            let work = Task {
                let turn = AnySpeechModel.TurnID("1")
                var stretches = 0
                for await _ in audio {
                    stretches += 1
                    continuation.yield(stretches == 1 ? .partial(turn, "What's") : .final(turn, "What's the weather?"))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }
}

/// A model that answers with the last thing it was told.
private struct AnswersWhatItsTold: ModelEndpoint {
    let model = "test/answers"
    let effectiveContextWindow: Int? = 16_384

    func stream<Input: Sendable, Output: Codable & Sendable & Generable>(
        request: ModelRequest<Input>, tools: [AnyTool], authority: any Authority, generating: Output.Type,
        purpose: ModelRequestPurpose
    ) -> AsyncStream<ModelEvent<Output>> where Output.PartiallyGenerated: Sendable {
        var told = ""
        for case .prompt(let content) in request.entries { told = content.asText }
        let answer = "Answered: " + told
        return AsyncStream { continuation in
            do {
                // Its words alone for an answer said aloud; else as a reply.
                let written =
                    Output.self == Spoken.self ? GeneratedContent(answer) : AgentReply(text: answer).generatedContent
                continuation.yield(.generated(try Output(written)))
            } catch {
                continuation.yield(.failed(.answerOutOfShape(written: answer)))
            }
            continuation.finish()
        }
    }
}
