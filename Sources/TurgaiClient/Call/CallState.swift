import TurgaiDesign

/// How a call stands, as what shows it reads it: built from what each part knows, the call its line
/// and the bot's voice, the conversation whether the bot's answering. However the call's held,
/// on the device or through a server, these are the same.
package enum CallState: Equatable, Sendable {
    /// No call.
    case idle
    /// Getting ready to listen.
    case connecting
    /// Held, and no one's answering: what's said is heard.
    case listening
    /// What was said is with the bot, which is answering.
    case thinking
    /// The bot's reply is being read aloud.
    case speaking
    /// Just ended.
    case ended
    /// Just failed, and why.
    case failed(String)

    /// Why it failed, while it's said: none otherwise.
    package var problem: String? {
        guard case .failed(let why) = self else { return nil }
        return why
    }

    /// Whether the bot's answering in the conversation.
    package enum Reply: Equatable, Sendable {
        case none
        case running
    }

    /// The call held as `line` says, with the bot's voice as `voice` says, while it's answering as
    /// `reply` says. Its voice comes before its answering: a reply can be all written while it's still
    /// read aloud.
    package init(line: CallFeature.Line, voice: CallVoice, reply: Reply) {
        switch line {
        case .none: self = .idle
        case .starting: self = .connecting
        case .ended: self = .ended
        case .failed(let why): self = .failed(why)
        case .open:
            switch (voice, reply) {
            case (.speaking, _): self = .speaking
            case (.quiet, .running): self = .thinking
            case (.quiet, .none): self = .listening
            }
        }
    }
}

extension ConversationKey.Shows {
    /// What the conversation key shows of a call that stands as `state` does.
    package init(_ state: CallState) {
        switch state {
        case .idle: self = .idle
        // Getting ready is the agent at work, as the key has it.
        case .connecting, .thinking: self = .thinking
        case .listening: self = .listening
        case .speaking: self = .speaking
        case .ended: self = .completed
        case .failed: self = .error
        }
    }
}
