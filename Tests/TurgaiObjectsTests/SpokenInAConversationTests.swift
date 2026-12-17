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
            authority: { system in TurgaiAuthority(deciding: .bySpace(system)) },
            naming: AgentPlace.naming)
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

    /// A conversation's bot has one agent, whoever reaches it: its bot, and anyone who reaches it
    /// by its id, as Hail's own tools do, get the same one, so nothing starts a second agent on its
    /// history while it's answering.
    @Test(.timeLimit(.minutes(1)))
    func aBotsAgentIsOneWhoeverReachesIt() async throws {
        try await withClusterSystem(
            "one-agent", store: MemoryEventStore(), hostsVirtualActors: true, people: [], installing: try node()
        ) { system in
            let id = try await madeSpace("Family", by: .ann, on: system)
            let family = try await Space.identified(by: id, on: system)
            let main = try #require(try await family.bots(for: .ann).first)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)

            let role = Role(main.id.role)
            let itsBots = try await ConversationBot.agent(of: role, in: chat, of: id.address, on: system)
            let byID = try await system.agent(ConversationBot.agentID(of: role, in: chat, of: id.address))
            #expect(itsBots.id == byID.id)
        }
    }

    /// What's been said in a conversation is pages one of its bots opens: the last messages, each
    /// with who said it, and from there a link to the page before, until nothing was said before.
    /// Only for a bot that's in it.
    @Test(.timeLimit(.minutes(1)))
    func aBotOpensWhatWasSaidAPageAtATime() async throws {
        try await withClusterSystem(
            "history", store: MemoryEventStore(), hostsVirtualActors: true, people: [], installing: try node()
        ) { system in
            let id = try await madeSpace("Family", by: .ann, on: system)
            let family = try await Space.identified(by: id, on: system)
            let main = try #require(try await family.bots(for: .ann).first)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            let heard = Told()
            let ann = try await User.identified(by: .ann, on: system)
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            _ = try await ann.follow(.conversation(chat.address(in: id.address)), from: connection)
            let room = try await family.conversation(chat, for: .ann)
            try await ann.send(.join, to: room)
            // Eleven things said, each answered: two more than a page shows.
            for number in 1...11 {
                try await ann.send(.message(Said(text: "Question \(number)")), to: room)
                _ = try #require(await heard.said(number * 2, within: .seconds(30)), "\(number) wasn't answered")
            }

            let bot = Participant.bot(TurgaiConversations.BotID(main.id))
            let history = ConversationHistory(of: chat, in: id, for: bot, on: system)
            let last = try await history.open(ConversationHistory.link.address)
            let lines = last.output.textRepresentation.split(separator: "\n")
            #expect(lines.count == 20)
            #expect(lines.first?.hasSuffix("Question 2") == true, "it starts \(lines.first ?? "")")
            // The bot's own answers are by its name.
            #expect(lines.last?.contains("\(main.name.rawValue): Answered:") == true, "it ends \(lines.last ?? "")")
            let earlier = try #require(last.links.first as? ToolPageLink)
            #expect(last.links.count == 1)
            #expect(earlier.name == "earlier_messages")

            let first = try await history.open(earlier.address)
            let before = first.output.textRepresentation.split(separator: "\n")
            #expect(before.count == 2)
            #expect(before.first?.hasSuffix("Question 1") == true)
            #expect(first.links.isEmpty)

            // Not one of its pages: another host's, if anyone's.
            await #expect(throws: ToolPageUnavailable.gone) {
                _ = try await history.open(ToolPageAddress(rawValue: "objects"))
            }
            // A bot that isn't in it reads nothing of it.
            let outsider = ConversationHistory(
                of: chat, in: id, for: .bot(TurgaiConversations.BotID(rawValue: "someone-else")), on: system)
            await #expect(throws: ToolPageUnavailable.self) {
                _ = try await outsider.open(ConversationHistory.link.address)
            }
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
            // Her voice starts, saying what it is, that it's spoken, and who's speaking; its chunks follow.
            let about = About(kind: .spoken, author: MessageAuthor(displayName: "Ann"))
            for frame in [Frame.start(Header("audio/pcm;rate=16000", about: about)), .chunk(stretch), .chunk(stretch)] {
                try await ann.send(.frame(frame, of: speaking, part: 1), to: room)
            }

            let said = try #require(await heard.said(2, within: .seconds(30)), "it wasn't heard and answered")
            #expect(said.first?.text == "What's the weather?")
            // The agent is given what she said after what's said about it, as with anything typed: who
            // said it, and that it was spoken. The model here says back all it's given.
            #expect(said.last?.text.hasPrefix("Answered:") == true)
            #expect(said.last?.text.contains("What's the weather?") == true)
            #expect(said.last?.text.contains("Ann") == true)
            #expect(said.first?.by == .participant(.person(Person(UserID.ann))))
            #expect(said.last.map { if case .participant(.bot) = $0.by { true } else { false } } == true)
            // Kept as text, as anything typed is.
            #expect(try await family.messages(of: chat, before: nil, limit: 50, for: .ann).messages.map(\.text) == said.map(\.text))
            // The answer's sound came too, as a part of the bot's message while it was made, under
            // the id it's said with: it started once, saying what it is, and had something in it.
            let sound = await heard.sound()
            #expect(sound.map(\.type) == ["audio/pcm;rate=24000"])
            #expect(sound.first?.id == said.last?.id)
            #expect(sound.first?.bytes.isEmpty == false)

            try await ann.send(.frame(.end, of: speaking, part: 1), to: room)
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
    /// What its bots' messages had besides their text, while they were made: each such part as it
    /// started, what it said it is, and the bytes that followed.
    func sound() -> [(id: MessageID, type: String, bytes: Data)] {
        var parts: [(id: MessageID, type: String, bytes: Data)] = []
        for change in changes {
            guard case .conversation(_, .frame(_, let frame, let message, let part, .bot)) = change, part != 0
            else { continue }
            switch frame {
            case .start(let header): parts.append((message, header.mediaType, Data()))
            case .chunk(let data):
                if let index = parts.lastIndex(where: { $0.id == message }) { parts[index].bytes.append(data) }
            case .end: break
            }
        }
        return parts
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
