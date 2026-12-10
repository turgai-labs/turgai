import TurgaiModels

extension ChatFeature.Call {
    /// The call held as `line` says, the bot's voice as `voice` says, as the chat shows it.
    init(line: CallFeature.Line, voice: CallVoice) {
        switch (line, voice) {
        case (.none, _): self = .none
        case (.starting, _): self = .gettingReady
        case (.open, .speaking): self = .speaking
        case (.open(let heard), .quiet): self = .hearing(heard)
        case (.ended, _): self = .ended
        case (.failed(let why), _): self = .failed(why: why)
        }
    }
}
