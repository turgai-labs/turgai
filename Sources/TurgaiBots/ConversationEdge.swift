import AnyLanguageModel
import Hail
import TurgaiCalls
import TurgaiConversations

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

// Where a conversation and its bot's agent meet: a conversation's round is what the agent is given
// as an input, under the same id, so the agent's history says which round each of its turns answers.

extension InputID {
    /// What the agent calls the conversation's round `round`.
    init(_ round: RoundID) {
        self.init(rawValue: round.rawValue.uuidString)
    }
}

extension RoundID {
    /// The conversation's round the agent was given as `input`: none for what no round named.
    init?(_ input: InputID) {
        guard let id = UUID(uuidString: input.rawValue) else { return nil }
        self.init(rawValue: id)
    }
}

/// A round of its conversation, as its bot answers it: what opened it, and whom it's answered for.
struct Round: Hashable, Sendable {
    /// Whom a round is answered for, whose scope its work has: whoever said it; or whoever asked
    /// for what an admin has now answered.
    enum Behalf: Hashable, Sendable {
        case person(Person)
        case asker(Party)
    }

    let id: RoundID
    let opening: UnansweredRound.Opening

    var behalf: Behalf {
        switch opening {
        case .said(let message): .person(message.person)
        case .answered(let request, _, _): .asker(request.by)
        }
    }

    /// What its bot's agent is given for it: what was said, with what's attached; or the admin's
    /// answer, said with exactly what it answers.
    var input: RoundInput {
        switch opening {
        case .said(let message): RoundInput(id: InputID(id), content: HailConversationInput(message: message).content)
        case .answered(let request, let answer, _):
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
