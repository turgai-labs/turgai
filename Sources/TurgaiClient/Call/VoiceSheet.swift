import TurgaiDesign
import TurgaiModels

extension AgentVoice {
    /// What the agent sheet says while someone's speaking, as the call stands as `call` says, with
    /// `hearing` what's being heard now; `messages` what was said in the conversation, and `turn` the
    /// agent's reply while it's being worked on.
    init(call: CallState, hearing: String?, messages: [Message], turn: ChatFeature.Turn?) {
        let (mark, status) = Self.standing(call, activity: turn?.activity)
        let lastSaid = messages.lastIndex { $0.role == .user }
        let heard = hearing.flatMap { $0.isEmpty ? nil : $0 }
        let answered = messages.last.flatMap { last in
            last.role == .assistant && lastSaid.map { messages.index(before: messages.endIndex) > $0 } != false
                ? last.text : nil
        }
        self.init(
            mark: mark, status: status, quote: heard ?? lastSaid.map { messages[$0].text },
            reply: turn?.partial.map(\.text).flatMap { $0.isEmpty ? nil : $0 } ?? answered)
    }

    /// The mark and the words for a call that stands as `call`, the agent at `activity` if it says.
    private static func standing(_ call: CallState, activity: String?) -> (Mark, String) {
        switch call {
        case .idle: (.quiet, "Tap the key to talk")
        case .connecting: (.working, "Getting ready to listen…")
        case .listening: (.listening, "I\u{2019}m listening…")
        case .thinking: (.working, activity ?? "Thinking…")
        case .speaking: (.speaking, "Speaking…")
        case .ended: (.quiet, "The call ended")
        case .failed(let why): (.problem, "The call ended: \(why)")
        }
    }
}
