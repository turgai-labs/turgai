import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

extension Workspace.State {
    /// What the speak button shows of the call: nothing going on; listening; the agent at work;
    /// speaking; just ended; or failed.
    var speakButtonShows: SpeakButton.Shows { SpeakButton.Shows(call: callInChat, turn: chat?.open.turn) }

    /// Why the call ended, said over the speak button while its popup's down: none while it didn't fail.
    var callProblem: String? {
        guard case .failed(let why) = callInChat else { return nil }
        return "The call ended: \(why)"
    }

    /// What the popup says while they speak.
    var voice: AgentVoice {
        AgentVoice(call: callInChat, messages: chat?.open.messages ?? [], turn: chat?.open.turn)
    }
}

extension SpeakButton.Shows {
    /// What the speak button shows of a call that stands as `call` says, the agent's reply `turn`
    /// while it's worked on.
    init(call: ChatFeature.Call, turn: ChatFeature.Turn?) {
        self =
            switch call {
            case .none: .idle
            // Getting ready is the agent at work, as the button has it.
            case .gettingReady: .thinking
            case .hearing: turn == nil ? .listening : .thinking
            case .speaking: .speaking
            case .ended: .completed
            case .failed: .error
            }
    }
}

extension AgentVoice {
    /// What the agent sheet says of a call that stands as `call` says, in a conversation where
    /// `messages` were said and the agent's reply is `turn` while it's worked on: what's heard now,
    /// or else what they said last; the reply as it's typed, or else the last one.
    init(call: ChatFeature.Call, messages: [Message], turn: ChatFeature.Turn?) {
        let (mark, status) = Self.standing(call, turn: turn)
        let lastSaid = messages.lastIndex { $0.role == .user }
        let heard: String? = if case .hearing(let heard) = call, !heard.isEmpty { heard } else { nil }
        let answered = messages.last.flatMap { last in
            last.role == .assistant && lastSaid.map { messages.index(before: messages.endIndex) > $0 } != false
                ? last.text : nil
        }
        self.init(
            mark: mark, status: status, quote: heard ?? lastSaid.map { messages[$0].text },
            reply: turn?.partial.map(\.text).flatMap { $0.isEmpty ? nil : $0 } ?? answered)
    }

    /// The mark and the words for a call that stands as `call`, the agent's reply `turn` while it's
    /// worked on.
    private static func standing(_ call: ChatFeature.Call, turn: ChatFeature.Turn?) -> (Mark, String) {
        switch call {
        case .none: (.quiet, "Tap the key to talk")
        case .gettingReady: (.working, "Getting ready to listen…")
        case .hearing:
            turn == nil ? (.listening, "I\u{2019}m listening…") : (.working, turn?.activity ?? "Thinking…")
        case .speaking: (.speaking, "Speaking…")
        case .ended: (.quiet, "The call ended")
        case .failed(let why): (.problem, "The call ended: \(why)")
        }
    }
}
