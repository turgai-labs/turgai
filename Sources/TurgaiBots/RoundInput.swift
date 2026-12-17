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
    /// What its bot's agent is given for it, under its id, so one given again isn't answered twice:
    /// what was said, after what's said about it; or the admin's answer, said with exactly what it
    /// answers.
    var input: Hail.Input {
        get throws {
            switch opening {
            case .said(let message):
                let about = About(message)
                let text = message.text.trimmed()
                // Said with no words, as when only something is attached, it's what's said about it.
                guard !text.isEmpty else {
                    guard let about else { throw EmptyText() }
                    return try Hail.Input(id: InputID(id), Content(structured: about))
                }
                return try Hail.Input(id: InputID(id), about: about, text)
            case .answered(let request, let answer):
                return try Hail.Input(
                    id: InputID(id), try Content(answer: GeneratedContent(answer.said(about: request.request))))
            }
        }
    }
}

/// What's said about something said to a bot, as its agent reads it in front of what was said,
/// whether that's typed or spoken: none when there's nothing to tell.
@Generable
struct About: Sendable {
    @Guide(description: "Who said it, by name")
    let from: String?
    @Guide(description: "What was so when they said it, as their app tells it: how it was said, or what they pointed at")
    let context: [Fact]?
    @Guide(description: "What they attached: read one with the tools that take its id")
    let attachments: [Attachment]?

    /// What's said about `message`.
    init?(_ message: Round.Message) {
        self.init(from: message.from, kind: message.kind, context: message.context, attachments: message.attachments)
    }

    /// What's said about something `from` says, made as `kind` says, with what was so and what's
    /// attached.
    init?(from: String?, kind: Round.Kind, context: [Round.Fact] = [], attachments: [TurgaiBots.Attachment] = []) {
        // Spoken, its answer is heard: the agent is told so with it.
        let facts = context.map(Fact.init) + (kind == .spoken ? [Fact(.spoken)] : [])
        guard from != nil || !facts.isEmpty || !attachments.isEmpty else { return nil }
        self.from = from
        self.context = facts.isEmpty ? nil : facts
        self.attachments = attachments.isEmpty ? nil : attachments.map(Attachment.init)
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
