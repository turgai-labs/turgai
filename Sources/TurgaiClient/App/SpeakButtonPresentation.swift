import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

extension Workspace.State {
    /// What the speak button shows of the call: nothing going on; listening; the agent at work;
    /// speaking; just ended; or failed.
    var speakButtonShows: SpeakButton.Shows {
        SpeakButton.Shows(call: callInChat, answering: chat?.open.working.isEmpty == false || chat?.typing != nil)
    }

    /// Why the call ended, said over the speak button while its popup's down: none while it didn't fail.
    var callProblem: String? {
        guard case .failed(let why) = callInChat else { return nil }
        return "The call ended: \(why)"
    }

    /// What the popup says while they speak.
    var voice: AgentVoice {
        AgentVoice(
            call: callInChat, messages: chat?.open.messages ?? [], you: chat?.you, working: chat?.voiceWorking,
            typing: chat?.typing?.text)
    }
}

extension SpeakButton.Shows {
    /// What the speak button shows of a call that stands as `call` says, while an answer is worked
    /// on or written, as `answering` says.
    init(call: ChatFeature.Call, answering: Bool) {
        self =
            switch call {
            case .none: .idle
            // Getting ready is the agent at work, as the button has it.
            case .gettingReady: .thinking
            case .hearing: answering ? .thinking : .listening
            case .speaking: .speaking
            case .ended: .completed
            case .failed: .error
            }
    }
}

extension AgentVoice {
    /// What the agent sheet says of a call that stands as `call` says, in a conversation where
    /// `messages` were said, `you` being who holds it: what's heard now, or else what they said
    /// last; the answer as it's written, `typing`, or else the last one. `working` is what a bot is
    /// doing before its answer is written.
    init(call: ChatFeature.Call, messages: [Message], you: String?, working: String?, typing: String?) {
        let (mark, status) = Self.standing(call, working: working, typing: typing)
        let lastSaid = messages.lastIndex { $0.author?.kind == .person && $0.author?.id == you }
        let heard: String? = if case .hearing(let heard) = call, !heard.isEmpty { heard } else { nil }
        let answered = messages.last.flatMap { last in
            last.author?.kind != .person && lastSaid.map { messages.index(before: messages.endIndex) > $0 } != false
                ? last.text : nil
        }
        self.init(
            mark: mark, status: status, quote: heard ?? lastSaid.map { messages[$0].text },
            reply: typing.flatMap { $0.isEmpty ? nil : $0 } ?? answered)
    }

    /// The mark and the words for a call that stands as `call`, while an answer is worked on, as
    /// `working` says, or written.
    private static func standing(_ call: ChatFeature.Call, working: String?, typing: String?) -> (Mark, String) {
        switch call {
        case .none: (.quiet, "Tap the key to talk")
        case .gettingReady: (.working, "Getting ready to listen…")
        case .hearing:
            working == nil && typing == nil
                ? (.listening, "I\u{2019}m listening…") : (.working, working ?? "Answering…")
        case .speaking: (.speaking, "Speaking…")
        case .ended: (.quiet, "The call ended")
        case .failed(let why): (.problem, "The call ended: \(why)")
        }
    }
}
