import Foundation
import Testing
import TurgaiDesign
import TurgaiModels

@testable import TurgaiClient

/// What the agent sheet says while someone's speaking: how the call stands, what was said, quoted,
/// and what the agent answers.
struct VoiceSheetTests {
    private func said(_ text: String, _ at: TimeInterval) -> Message {
        Message(id: MessageID(), role: .user, text: text, at: Date(timeIntervalSince1970: at))
    }

    private func answered(_ text: String, _ at: TimeInterval) -> Message {
        Message(id: MessageID(), role: .assistant, text: text, at: Date(timeIntervalSince1970: at))
    }

    @Test("listening, it quotes what's heard as it's heard")
    func listeningQuotesWhatsHeard() {
        let voice = AgentVoice(call: .listening, hearing: "plan dinner", messages: [], turn: nil)
        #expect(voice == AgentVoice(mark: .listening, status: "I\u{2019}m listening…", quote: "plan dinner"))
    }

    @Test("between turns, it quotes what was said last, and the answer to it")
    func betweenTurnsTheLastExchange() {
        let messages = [said("hi", 1), answered("hello", 2), said("plan dinner", 3), answered("pasta?", 4)]
        let voice = AgentVoice(call: .listening, hearing: "", messages: messages, turn: nil)
        #expect(voice.quote == "plan dinner")
        #expect(voice.reply == "pasta?")
    }

    @Test("an answer to something said before isn't this one's")
    func anOlderAnswerIsntShown() {
        let voice = AgentVoice(call: .thinking, hearing: nil, messages: [answered("hello", 1), said("plan dinner", 2)], turn: nil)
        #expect(voice.quote == "plan dinner")
        #expect(voice.reply == nil)
    }

    @Test("working, it says what the agent is doing; speaking, the reply as it's written")
    func workingAndSpeaking() {
        var turn = ChatFeature.Turn()
        turn.activity = "Creating an object…"
        #expect(AgentVoice(call: .thinking, hearing: nil, messages: [], turn: turn).status == "Creating an object…")
        #expect(AgentVoice(call: .thinking, hearing: nil, messages: [], turn: nil).status == "Thinking…")

        turn.partial = ReplySoFar(id: MessageID(), text: "Pasta, then")
        let speaking = AgentVoice(call: .speaking, hearing: nil, messages: [], turn: turn)
        #expect(speaking.mark == .speaking)
        #expect(speaking.reply == "Pasta, then")
    }

    @Test("with no call, it says the key starts one; failed, why")
    func noCallAndFailed() {
        #expect(AgentVoice(call: .idle, hearing: nil, messages: [], turn: nil).mark == .quiet)
        let failed = AgentVoice(call: .failed("No microphone."), hearing: nil, messages: [], turn: nil)
        #expect(failed == AgentVoice(mark: .problem, status: "The call ended: No microphone."))
    }
}
