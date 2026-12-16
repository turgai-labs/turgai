import Foundation
import Testing
import TurgaiDesign
import TurgaiModels

@testable import TurgaiClient

/// What the agent sheet says while someone's speaking: how the call stands, what was said, quoted,
/// and what the agent answers.
struct VoiceSheetTests {
    private func said(_ text: String, _ at: TimeInterval) -> Message {
        Message(id: MessageID(), text: text, author: .you, at: Date(timeIntervalSince1970: at))
    }

    private func answered(_ text: String, _ at: TimeInterval) -> Message {
        Message(id: MessageID(), text: text, at: Date(timeIntervalSince1970: at))
    }

    @Test("listening, it quotes what's heard as it's heard")
    func listeningQuotesWhatsHeard() {
        let voice = AgentVoice(call: .hearing("plan dinner"), messages: [], you: "you", working: nil, typing: nil)
        #expect(voice == AgentVoice(mark: .listening, status: "I\u{2019}m listening…", quote: "plan dinner"))
    }

    @Test("between turns, it quotes what was said last, and the answer to it")
    func betweenTurnsTheLastExchange() {
        let messages = [said("hi", 1), answered("hello", 2), said("plan dinner", 3), answered("pasta?", 4)]
        let voice = AgentVoice(call: .hearing(""), messages: messages, you: "you", working: nil, typing: nil)
        #expect(voice.quote == "plan dinner")
        #expect(voice.reply == "pasta?")
    }

    @Test("an answer to something said before isn't this one's, while the agent works on this one")
    func anOlderAnswerIsntShown() {
        let voice = AgentVoice(call: .hearing(""), messages: [answered("hello", 1), said("plan dinner", 2)], you: "you", working: "Thinking…", typing: nil)
        #expect(voice.quote == "plan dinner")
        #expect(voice.reply == nil)
    }

    @Test("working, it says what the agent is doing; speaking, the reply as it's written")
    func workingAndSpeaking() {
        func hearing(working: String?, typing: String?) -> AgentVoice {
            AgentVoice(call: .hearing(""), messages: [], you: "you", working: working, typing: typing)
        }
        #expect(hearing(working: "Creating an object…", typing: nil).status == "Creating an object…")
        #expect(hearing(working: nil, typing: "Pasta").status == "Answering…")

        let speaking = AgentVoice(call: .speaking, messages: [], you: "you", working: nil, typing: "Pasta, then")
        #expect(speaking.mark == .speaking)
        #expect(speaking.reply == "Pasta, then")
    }

    @Test("with no call, it says the key starts one; failed, why")
    func noCallAndFailed() {
        #expect(AgentVoice(call: .none, messages: [], you: "you", working: nil, typing: nil).mark == .quiet)
        let failed = AgentVoice(call: .failed(why: "No microphone."), messages: [], you: "you", working: nil, typing: nil)
        #expect(failed == AgentVoice(mark: .problem, status: "The call ended: No microphone."))
    }
}
