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
    /// What its bot's agent is given for it: what was said, with what's attached and what was so
    /// when it was; or the admin's answer, said with exactly what it answers.
    var input: RoundInput {
        switch opening {
        case .said(let message): .round(InputID(id), said: RoundInput.Said(message).given)
        case .answered(let request, let answer):
            .round(InputID(id), said: GeneratedContent(answer.said(about: request.request)))
        }
    }
}

/// What the agent is given: a round, under the round's id, so one given again isn't answered
/// twice; or bytes of what someone is saying, as they come.
enum RoundInput: FrameRepresentable, Identifiable {
    /// What the agent reads: the words alone, for something said with nothing else to tell.
    case round(InputID, said: GeneratedContent)
    case bytes(InputID, Round.Bytes)

    var id: InputID {
        switch self {
        case .round(let id, _), .bytes(let id, _): id
        }
    }

    var frame: Frame {
        get throws(EmptyText) {
            switch self {
            case .round(_, let said): .content(try Content(answer: said))
            case .bytes(_, .first(let data, let type, let final)):
                .bytes(data, of: MediaType(rawValue: type), final: final)
            case .bytes(_, .more(let data, let final)): .continuation(data, final: final)
            }
        }
    }
}

extension RoundInput {
    /// Something said, as the agent reads it when there's more to it than its words.
    @Generable
    struct Said: Sendable {
        @Guide(description: "What the person said")
        let text: String
        @Guide(description: "What was so when they said it, as their app tells it: how it was said, or what they pointed at")
        let context: [Fact]?
        @Guide(description: "What they attached: read one with the tools that take its id")
        let attachments: [Attachment]?

        /// `message`, as the agent reads it.
        init(_ message: Round.Message) {
            text = message.text.trimmed()
            // Spoken, its answer is heard: the agent is told so with it.
            let facts = message.context.map(Fact.init) + (message.kind == .spoken ? [Fact(.spoken)] : [])
            context = facts.isEmpty ? nil : facts
            attachments = message.attachments.isEmpty ? nil : message.attachments.map(Attachment.init)
        }
    }

    /// Something that was so when a message was said.
    @Generable
    struct Fact: Sendable {
        @Guide(description: "What kind of fact it is, such as call or object")
        let kind: String
        @Guide(description: "The fact, in words")
        let description: String
        @Guide(description: "The id of what it points at, to pass to tools: absent when it points at nothing")
        let reference: String?

        init(_ fact: Round.Fact) {
            kind = fact.kind
            description = fact.description
            reference = fact.reference
        }
    }

    /// Something attached to a message.
    @Generable
    struct Attachment: Sendable {
        @Guide(description: "Its id, as tools take it")
        let attachment_id: String
        @Guide(description: "image or file")
        let kind: String
        let filename: String?
        let mime_type: String?

        init(_ attachment: TurgaiBots.Attachment) {
            attachment_id = attachment.id
            kind = attachment.kind.rawValue
            filename = attachment.filename
            mime_type = attachment.mimeType
        }
    }
}

extension Round.Fact {
    /// It was said aloud, where the reply is heard.
    static let spoken = Round.Fact(
        kind: "call",
        description: "Spoken in a voice call, and your reply is read aloud:"
            + " answer simply and naturally, the way you'd say it in conversation,"
            + " in short plain sentences, with no formatting, lists or links.")
}

extension RoundInput.Said {
    /// What the agent is given: the words alone when there's nothing else to tell, as typed.
    var given: GeneratedContent {
        context == nil && attachments == nil ? GeneratedContent(text) : generatedContent
    }
}
