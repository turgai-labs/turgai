import AnyLanguageModel
import Hail

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

// Where a bot and its agent meet: a round is what the agent is given as an input, under the same
// id, so the agent's history says which round each of its turns answers.

extension InputID {
    /// What the agent calls the round `round`.
    init(_ round: Round.ID) {
        self.init(rawValue: round.rawValue.uuidString)
    }
}

extension Round.ID {
    /// The round the agent was given as `input`: none for what no round named.
    init?(_ input: InputID) {
        guard let id = UUID(uuidString: input.rawValue) else { return nil }
        self.init(rawValue: id)
    }
}

extension Round {
    /// What its bot's agent is given for it: what was said, with what's attached; or the admin's
    /// answer, said with exactly what it answers.
    var input: RoundInput {
        switch opening {
        case .said(let message): RoundInput(id: InputID(id), content: HailConversationInput(message: message).content)
        case .answered(let request, let answer):
            RoundInput(id: InputID(id), content: answer.said(about: request.request))
        }
    }
}

/// A round, as the agent is given it: under the round's id, so one given again isn't answered twice.
struct RoundInput: ConvertibleToGeneratedContent, Codable, Sendable, Identifiable {
    let id: InputID
    let content: String

    var generatedContent: GeneratedContent { GeneratedContent(content) }
}
