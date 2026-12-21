public import TurgaiCalls

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// Something a bot is given to answer, in the room it's in: what opened it, and whose work
/// answering it is.
public struct Round: Identifiable, Hashable, Codable, Sendable {
    public struct ID: Hashable, Codable, Sendable {
        public let rawValue: UUID

        public init(rawValue: UUID = UUID()) {
            self.rawValue = rawValue
        }
    }

    /// What opens a round: something said to the bot; or an admin's answer to what the bot asked
    /// for in an earlier round, which it goes on from.
    public enum Opening: Hashable, Codable, Sendable {
        case said(Round.Message)
        case answered(AccessRequest, AccessAnswer)
    }

    public let id: ID
    public let opening: Opening
    /// Whose work answering it is: what it does runs in their scope.
    public let behalf: Party

    public init(id: ID = ID(), opening: Opening, behalf: Party) {
        self.id = id
        self.opening = opening
        self.behalf = behalf
    }
}

extension Round {
    /// What was said to a bot, as it reads it.
    public struct Message: Hashable, Codable, Sendable {
        public let id: UUID
        /// Its id where it was said, when that gave it one.
        public let reference: String?
        public let text: String
        public let attachments: [Attachment]
        /// What was so when it was said, as whoever sent it tells it.
        public let context: [Fact]
        public let at: Date
        public let kind: Kind
        /// Who said it, by name, as wherever it was said names them: none when it doesn't.
        public let from: String?

        public init(
            id: UUID = UUID(), reference: String? = nil, text: String, attachments: [Attachment] = [],
            context: [Fact] = [], at: Date, kind: Kind = .written, from: String? = nil
        ) {
            self.kind = kind
            self.from = from
            self.id = id
            self.reference = reference
            self.text = text
            self.attachments = attachments
            self.context = context
            self.at = at
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(UUID.self, forKey: .id)
            reference = try values.decodeIfPresent(String.self, forKey: .reference)
            text = try values.decode(String.self, forKey: .text)
            attachments = try values.decode([Attachment].self, forKey: .attachments)
            // Nothing told of one given before a message could tell.
            context = try values.decodeIfPresent([Fact].self, forKey: .context) ?? []
            at = try values.decode(Date.self, forKey: .at)
            kind = try values.decodeIfPresent(Kind.self, forKey: .kind) ?? .written
            from = try values.decodeIfPresent(String.self, forKey: .from)
        }
    }

    /// Something that was so when a message was said, which the bot's agent reads with it: the bot
    /// reads nothing into it.
    public struct Fact: Hashable, Codable, Sendable {
        public let kind: String
        /// It, as the agent reads it.
        public let description: String
        /// The id of what it points at, as the agent's tools take it: none when it points at nothing.
        public let reference: String?

        public init(kind: String, description: String, reference: String? = nil) {
            self.kind = kind
            self.description = description
            self.reference = reference
        }
    }
}

extension Round {
    /// How what's said to a bot is made: written; or spoken, as what's said in a call is, whether
    /// it comes as the words heard or as the voice itself.
    public enum Kind: String, Hashable, Codable, Sendable {
        case written
        case spoken
    }

    /// What kind of thing opens it: an admin's answer is written.
    public var kind: Kind {
        if case .said(let message) = opening { message.kind } else { .written }
    }

    /// A frame of what someone says to a bot, or of a part of what it answers, as it comes, as a
    /// WebSocket's frames are: it starts, saying what it is, as a media type says it; its chunks
    /// follow; and it ends.
    public enum Frame: Hashable, Codable, Sendable {
        case start(mediaType: String)
        case chunk(Data)
        case end
    }
}

/// Something attached to what was said: the bot's agent gets it by its id, when it asks.
public struct Attachment: Hashable, Codable, Sendable {
    public enum Kind: String, Hashable, Codable, Sendable {
        case image
        case file
    }

    public let id: String
    public let kind: Kind
    public let filename: String?
    public let mimeType: String?

    public init(id: String, kind: Kind, filename: String?, mimeType: String?) {
        self.id = id
        self.kind = kind
        self.filename = filename
        self.mimeType = mimeType
    }
}

/// The rounds one reply, or one failure, covers: the first, and what was said while the bot was
/// answering it.
public struct Rounds: Hashable, Codable, Sendable {
    public let first: Round.ID
    public let rest: [Round.ID]

    public init(_ first: Round.ID, _ rest: [Round.ID] = []) {
        self.first = first
        self.rest = rest
    }

    /// `rounds`, in order: none when there are none.
    public init?(_ rounds: [Round.ID]) {
        guard let first = rounds.first else { return nil }
        self.init(first, Array(rounds.dropFirst()))
    }

    public var all: [Round.ID] { [first] + rest }
}

/// What a bot is doing with a round.
public enum Phase: String, Hashable, Codable, Sendable {
    case thinking
    case typing
}

/// One thing a bot's agent did on the way to its reply.
public enum Step: Hashable, Codable, Sendable {
    /// A tool the model called, with its arguments as the model wrote them.
    case toolCalled(name: String, arguments: String, at: Date)
    /// A tool call's result; `failure` says why it failed, when it did.
    case toolFinished(name: String, output: String, failure: String?, at: Date)
    /// Something the agent was told on the way.
    case noticed(words: String, at: Date)
}

extension Round {
    /// What a bot shows of a round while it answers it.
    public enum Progress: Hashable, Codable, Sendable {
        case phase(Phase)
        case status(String)
        case step(Step)
        /// A frame of the reply being made, of its part `part`: its text is its first part, each
        /// chunk all of it so far; what else it has, such as its sound, comes after, each chunk
        /// adding to those before.
        case frame(Frame, part: Int)
        /// The reply being made is taken back: what's shown of it goes, and the next one starts
        /// again.
        case withdrawn
        /// It's still answering, said now and then for those that stop showing it otherwise.
        case stillAnswering(Phase)
    }
}

/// A bot's reply, to every round it answers.
public struct Reply: Hashable, Codable, Sendable {
    public let text: String
    public let rounds: Rounds
    public let at: Date

    public init(text: String, rounds: Rounds, at: Date) {
        self.text = text
        self.rounds = rounds
        self.at = at
    }
}

/// Rounds that ended with no reply, and why.
public struct Failure: Hashable, Codable, Sendable {
    public enum Reason: Error, Hashable, Codable, Sendable {
        /// Someone stopped it.
        case stopped
        /// Its model couldn't answer: in words for whoever asked.
        case model(String)
        /// It ended some other way: in words for whoever asked.
        case unknown(String)
    }

    public let reason: Reason
    public let rounds: Rounds
    public let at: Date

    public init(reason: Reason, rounds: Rounds, at: Date) {
        self.reason = reason
        self.rounds = rounds
        self.at = at
    }
}

/// What a bot tells its room.
public enum BotEvent: Hashable, Codable, Sendable {
    case started(Round.ID)
    case progress(Round.ID, Round.Progress)
    case replied(Reply)
    case failed(Failure)
    /// It needs what its scope didn't allow, which its space's admins are asked for.
    case asked(AccessRequest)
    /// Something it shows that belongs to no round.
    case notice(String)
    /// It read what was said: the message with this id.
    case read(UUID)
    /// What it was given in pieces, by whoever said it, came to this, whole: theirs, said.
    case heard(Round)
}

/// The room a bot is in, as it keeps it: what reaches it, and where it is for the work done there.
public struct Room: Hashable, Codable, Sendable {
    public let reference: StoredReference
    public let place: ConversationAddress

    public init(reference: StoredReference, place: ConversationAddress) {
        self.reference = reference
        self.place = place
    }
}

/// A round as a bot's agent answered it, read from the agent's history: what was said, what the
/// agent did, and how it ended.
public struct RoundRecord: Hashable, Codable, Sendable, Identifiable {
    public enum Outcome: Hashable, Codable, Sendable {
        case running
        case replied(String, at: Date)
        case failed(String, at: Date)
        case cancelled(at: Date)
        /// A restart cut it off.
        case interrupted(at: Date)
    }

    public let id: Round.ID
    public let message: String
    public let startedAt: Date
    public let steps: [Step]
    public let outcome: Outcome
}
