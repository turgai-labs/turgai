#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Exactly what someone wants done, compared as a value: a thing whose access a space's admins
/// decide, as an object's own decide its. How it's sent, its headers and its credentials, isn't
/// part of it.
public enum ExactRequest: Hashable, Codable, Sendable, CustomStringConvertible {
    /// An HTTP request: its method, its URL, and what it sends, empty for nothing.
    case http(method: String, url: String, body: Data)
    /// A file read.
    case readFile(path: String)
    /// A directory listed.
    case listFiles(path: String)
    /// A file written, with what's written.
    case writeFile(path: String, content: String)
    /// A command run in a terminal, in a directory.
    case command(String, arguments: [String], in: String)
    /// A program run with its arguments, in a directory.
    case program(String, arguments: [String], in: String)
    /// One of the space's objects used, by its id: what another of its objects asks, for its own
    /// work.
    case use(SpaceActor)

    /// As the people deciding read it: `GET https://example.com`.
    public var description: String {
        switch self {
        case .http(let method, let url, let body):
            "\(method) \(url)" + (body.isEmpty ? "" : "\n\(String(decoding: body, as: UTF8.self))")
        case .readFile(let path): "read \(path)"
        case .listFiles(let path): "list \(path)"
        case .writeFile(let path, let content): "write \(path)\n\(content)"
        case .command(let command, let arguments, let directory), .program(let command, let arguments, let directory):
            ([command] + arguments).joined(separator: " ") + " (in \(directory))"
        case .use(let object): "use \(object.name)"
        }
    }

    /// Its kind: what a space can agree to without asking.
    public var kind: RequestKind {
        switch self {
        case .http: .http
        case .readFile: .readFile
        case .listFiles: .listFiles
        case .writeFile: .writeFile
        case .command: .command
        case .program: .program
        case .use: .use
        }
    }
}

/// A kind of exact request: an HTTP request, a file read, listed or written, a command or a program
/// run, or one of the space's objects used.
public enum RequestKind: String, Hashable, Codable, Sendable, CaseIterable {
    case http, readFile, listFiles, writeFile, command, program, use
}

/// What a space agrees to without asking whoever decides: every exact request, while it always
/// agrees, or else those of the kinds it agrees to. It shares nothing: asked again, without it, an
/// exact request is asked of whoever decides, as before.
public struct RequestPolicy: Hashable, Codable, Sendable {
    /// Whether it agrees to every exact request, whatever `agreed` says.
    public let alwaysAgrees: Bool
    /// The kinds it agrees to, while it doesn't always agree.
    public let agreed: Set<RequestKind>

    public init(alwaysAgrees: Bool, agreed: Set<RequestKind>) {
        self.alwaysAgrees = alwaysAgrees
        self.agreed = agreed
    }

    /// Asking whoever decides for every exact request: how a space starts.
    public static let asks = RequestPolicy(alwaysAgrees: false, agreed: [])

    /// Whether it agrees to `request` without asking.
    public func agrees(to request: ExactRequest) -> Bool {
        alwaysAgrees || agreed.contains(request.kind)
    }
}

/// An exact request refused while whoever decides is asked: the request that waits for them.
public struct PendingRequest: Hashable, Codable, Sendable {
    public let id: AccessRequestID
    public let request: ExactRequest

    public init(_ id: AccessRequestID, _ request: ExactRequest) {
        self.id = id
        self.request = request
    }
}

/// How a request ended, for whoever's work waited on it.
public enum RequestEnd: Hashable, Codable, Sendable {
    /// Something changed for it, as it's allowed from now on or shared: what waited is decided
    /// again.
    case decideAgain
    /// Allowed once, for what waited on it: it goes on.
    case granted
    /// Not allowed, or what it was for is gone: what waited is refused.
    case refused
}

extension ExactRequest {
    /// It, written down: what a refusal of it carries, so it's read back as exactly it.
    public func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }

    /// The exact request `encoded` is: refused for anything else.
    public init(encoded: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: encoded)
    }

    /// It refused, written down as a refusal carries it: with the request that waits for whoever
    /// decides, when one does.
    public func refused(waitingOn id: AccessRequestID?) throws -> Data {
        try JSONEncoder().encode(Refused(request: self, waitingOn: id))
    }

    /// What a refusal carrying `refused` refused: refused when it doesn't read as one.
    public init(refused: Data) throws {
        self = try JSONDecoder().decode(Refused.self, from: refused).request
    }
}

extension PendingRequest {
    /// The request a refusal carrying `refused` waits on: none when nothing waits for whoever
    /// decides; refused when it doesn't read as a refusal.
    public init?(refused: Data) throws {
        let refused = try JSONDecoder().decode(Refused.self, from: refused)
        guard let id = refused.waitingOn else { return nil }
        self.init(id, refused.request)
    }
}

/// What a refusal says it refused: exactly the request, and what waits for whoever decides.
private struct Refused: Codable {
    let request: ExactRequest
    let waitingOn: AccessRequestID?
}

/// What an answer allows from then on: an HTTP request's endpoint, its method and its URL without
/// its query, whatever the query asks; anything else, exactly itself. Allowed once, a request
/// runs exactly as it was asked, and no other.
public enum Grant: Hashable, Codable, Sendable, CustomStringConvertible {
    /// An HTTP endpoint: its method, and its URL with no query or fragment.
    case http(method: String, endpoint: String)
    /// Anything that isn't an HTTP request, exactly.
    case exactly(ExactRequest)

    /// What allowing `request` from then on allows.
    public init(covering request: ExactRequest) {
        guard case .http(let method, let url, _) = request else {
            self = .exactly(request)
            return
        }
        var components = URLComponents(string: url)
        components?.query = nil
        components?.fragment = nil
        self = .http(method: method, endpoint: components?.string ?? url)
    }

    /// As the people deciding read it: `GET https://example.com/forecast, with any query`.
    public var description: String {
        switch self {
        case .http(let method, let endpoint): "\(method) \(endpoint), with any query"
        case .exactly(let request): request.description
        }
    }
}

/// Which access request it is: the same one however often it's asked for again while it waits.
public struct AccessRequestID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: UUID

    public init(_ rawValue: UUID) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue.uuidString }
}

/// One of a space's own actors, as its id places it: its space, then each kind and name down to
/// it, such as the object `coffee-counter`, or the bot of one of its conversations.
public struct SpaceActor: Hashable, Codable, Sendable, CustomStringConvertible {
    /// A kind, and a name of that kind.
    public struct Step: Hashable, Codable, Sendable {
        public let kind: String
        public let name: String

        public init(_ kind: String, _ name: String) {
            self.kind = kind
            self.name = name
        }
    }

    public let space: SpaceAddress
    /// Its own kind and name, or the actor of its space it's under.
    public let first: Step
    /// The kinds and names after the first, down to its own.
    public let rest: [Step]

    public init(in space: SpaceAddress, _ first: Step, _ rest: [Step] = []) {
        self.space = space
        self.first = first
        self.rest = rest
    }

    /// Each kind and name, down to its own.
    public var steps: [Step] { [first] + rest }

    /// What it's called: its own name.
    public var name: String { (rest.last ?? first).name }

    public var description: String { name }
}

/// Who asks something of a space: one of its people, or one of its own actors, doing its own work.
public enum Party: Hashable, Codable, Sendable {
    case person(UserAddress)
    case actor(SpaceActor)

    /// The person, when it's one.
    public var person: UserAddress? {
        if case .person(let person) = self { person } else { nil }
    }
}

/// Someone asking their space's admins to run exactly what they may not run yet, until they answer:
/// waiting, or allowed once and not yet run.
public struct AccessRequest: Hashable, Codable, Sendable, Identifiable {
    public let id: AccessRequestID
    public let request: ExactRequest
    /// Whose it is: who asked.
    public let by: Party
    /// The conversation it was asked in, when it was asked in one: its turn waits for the answer.
    public let place: ConversationAddress?
    public let standing: Standing

    /// Where it stands.
    public enum Standing: Hashable, Codable, Sendable {
        /// Waiting for an admin's answer.
        case waiting
        /// Allowed once: the next scope that opens for whoever asked has it, and none after.
        case allowedOnce
    }

    public init(id: AccessRequestID, request: ExactRequest, by: Party, place: ConversationAddress?, standing: Standing)
    {
        self.id = id
        self.request = request
        self.by = by
        self.place = place
        self.standing = standing
    }

    /// How it's asked in a conversation: exactly what's asked for, and, when answering Always allows
    /// more than that, what it allows.
    public var words: String {
        let always = Grant(covering: request)
        let asked = "May I: \(request.description)?"
        return always == .exactly(request) ? asked : "\(asked)\nAlways allows \(always.description)."
    }

    /// The same request, standing as `standing`.
    public func standing(_ standing: Standing) -> AccessRequest {
        AccessRequest(id: id, request: request, by: by, place: place, standing: standing)
    }
}

/// An admin's answer to an access request.
public enum AccessAnswer: Hashable, Codable, Sendable {
    /// The next scope that opens for whoever asked has it, and none after: what it allows doesn't
    /// change.
    case once
    /// It's shared with whoever asked: every scope that opens for them from now on has it.
    case always
    /// It's shared with everyone in the space: every scope that opens for any of them has it.
    case everyone
    case no

    /// The answer, said with exactly what it answers: what whoever asked is told.
    public func said(about request: ExactRequest) -> String {
        switch self {
        case .once: "Allowed once: \(request)"
        case .always: "Allowed from now on: \(Grant(covering: request))"
        case .everyone: "Allowed for everyone here from now on: \(Grant(covering: request))"
        case .no: "Not allowed: \(request)"
        }
    }
}
