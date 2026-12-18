import TurgaiCalls

/// What happened to what's asked of a space: asked, answered, spent, closed, and whoever had to
/// hear of it told.
public enum RequestsEvent: Hashable, Codable, Sendable {
    /// Someone asked to run exactly what they may not run yet: one of the space's people, or one
    /// of its own actors.
    case asked(AccessRequest)
    /// Someone who decides for the space answered, with what the space shares because of it.
    case answered(AccessRequestID, AccessAnswer, sharing: Sharing?)
    /// What was allowed once ran.
    case spent(AccessRequestID)
    /// A request closed with no answer: what it asked was allowed some other way, or isn't needed
    /// any more.
    case closed(AccessRequestID, RequestClosing)
    /// The space shares what an answer to the request shares.
    case shared(AccessRequestID)
    /// The one of the space's own actors that asked was told how its request ended.
    case told(AccessRequestID)
    /// What the space agrees to without asking whoever decides is as the policy says from now on.
    case policySet(RequestPolicy)
}

/// What an answer shares: who may run what the grant covers, besides whoever may already.
public struct Sharing: Hashable, Codable, Sendable {
    public let grant: Grant
    public let audiences: Set<Audience>

    public init(_ grant: Grant, with audiences: Set<Audience>) {
        self.grant = grant
        self.audiences = audiences
    }
}

/// Why a request closed with no answer.
public enum RequestClosing: String, Hashable, Codable, Sendable {
    /// What it asked was allowed some other way, as when the object it asks to use was shared.
    case satisfied
    /// Whoever asked no longer needs it, or what it asks to use is gone.
    case withdrawn
}

/// How a request one of a space's own actors asked ended, kept until it's told.
public struct Untold: Hashable, Codable, Sendable {
    public let asker: Party
    public let ended: RequestEnd

    public init(asker: Party, ended: RequestEnd) {
        self.asker = asker
        self.ended = ended
    }
}

/// What a space's requests are asked to do. Its space has decided who may: these say what is.
public enum RequestsCommand: Hashable, Sendable {
    /// `asker` needs exactly `request`, which what they may and what's shared with them doesn't
    /// allow: agreed to, allowed once and spent, or asked of whoever decides, in `place` when it's
    /// asked in one. Asked already, it's the same request.
    case decide(ExactRequest, by: Party, id: AccessRequestID, in: ConversationAddress?)
    /// The request answered as `answer` says, by someone who may decide for it, sharing what
    /// `sharing` says.
    case answer(AccessRequestID, AccessAnswer, sharing: Sharing?)
    /// What's allowed once for `asker`, spent as their work starts.
    case spendOnce(for: Party)
    /// The requests, each still waiting, closed as `closing` says.
    case close(Set<AccessRequestID>, RequestClosing)
    /// What `asker` asked to run, exactly `request`, isn't needed any more.
    case withdraw(ExactRequest, by: Party)
    /// `used` was removed: each request waiting to use it closes, as withdrawn.
    case usedRemoved(SpaceActor)
    /// What it agrees to without asking whoever decides is as `policy` says: each request waiting
    /// that it now agrees to closes, as satisfied.
    case setPolicy(RequestPolicy)
    /// The space shares what the answer to the request shares.
    case shared(AccessRequestID)
    /// Whoever asked the request was told how it ended; once allowed, the calls that waited on it
    /// spent it when `spent` says so.
    case told(AccessRequestID, spent: Bool)
}

/// What's asked of a space: waiting for an answer, or allowed once and not yet run; what it agrees
/// to without asking; and what it still has to share, and whom it still has to tell.
public struct RequestsState: Hashable, Codable, Sendable {
    public let space: SpaceID
    public fileprivate(set) var requests: [AccessRequestID: AccessRequest] = [:]
    /// Its requests, in the order they were asked.
    public fileprivate(set) var asked: [AccessRequestID] = []
    public fileprivate(set) var policy: RequestPolicy = .asks
    /// What answers share that the space doesn't yet.
    public fileprivate(set) var toShare: [AccessRequestID: Sharing] = [:]
    /// How requests of the space's own actors ended, each kept until whoever asked is told.
    public fileprivate(set) var untold: [AccessRequestID: Untold] = [:]

    /// Whether anything is still to be shared or told.
    public var hasNotices: Bool { !toShare.isEmpty || !untold.isEmpty }

    /// The request `asker` made for exactly `request` that's still open: waiting, or allowed once.
    public func request(for request: ExactRequest, by asker: Party) -> AccessRequest? {
        requests.values.first { $0.request == request && $0.by == asker }
    }

    /// What waits for an answer, oldest asked first.
    public var waiting: [AccessRequest] {
        asked.compactMap { requests[$0] }.filter { $0.standing == .waiting }
    }
}

/// How what's asked of a space changes: deciding a command from what it is now, and becoming what
/// each event makes it.
public enum RequestsDecider {
    public static func initial(_ space: SpaceID) -> RequestsState {
        RequestsState(space: space)
    }

    /// What happens when `state` is asked to do `command`.
    public static func decide(_ command: RequestsCommand, _ state: RequestsState) -> [RequestsEvent] {
        switch command {
        case .decide(let request, let asker, let id, let place):
            // What it agrees to, it allows without asking.
            if state.policy.agrees(to: request) { return [] }
            if let once = state.requests.values.first(where: {
                $0.by == asker && $0.standing == .allowedOnce && $0.request == request
            }) {
                return [.spent(once.id)]
            }
            guard state.request(for: request, by: asker) == nil else { return [] }
            return [.asked(AccessRequest(id: id, request: request, by: asker, place: place, standing: .waiting))]
        case .answer(let id, let answer, let sharing):
            guard state.requests[id]?.standing == .waiting else { return [] }
            return [.answered(id, answer, sharing: sharing)]
        case .spendOnce(let asker):
            return state.requests.values.filter { $0.by == asker && $0.standing == .allowedOnce }
                .sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
                .map { .spent($0.id) }
        case .close(let ids, let closing):
            return state.waiting.filter { ids.contains($0.id) }.map { .closed($0.id, closing) }
        case .withdraw(let request, let asker):
            guard let open = state.request(for: request, by: asker), open.standing == .waiting else { return [] }
            return [.closed(open.id, .withdrawn)]
        case .usedRemoved(let used):
            return state.waiting.filter { $0.request == .use(used) }.map { .closed($0.id, .withdrawn) }
        case .setPolicy(let policy):
            guard policy != state.policy else { return [] }
            // What waits for an answer it now agrees to is allowed another way.
            return [.policySet(policy)]
                + state.waiting.filter { policy.agrees(to: $0.request) }.map { .closed($0.id, .satisfied) }
        case .shared(let id):
            return state.toShare[id] == nil ? [] : [.shared(id)]
        case .told(let id, let spent):
            guard state.untold[id] != nil else { return [] }
            let spends = spent && state.requests[id]?.standing == .allowedOnce
            return [.told(id)] + (spends ? [.spent(id)] : [])
        }
    }

    /// What `state` becomes after each of `events`, in turn.
    public static func evolve(_ state: RequestsState, _ events: [RequestsEvent]) -> RequestsState {
        events.reduce(state, evolve)
    }

    /// What `state` becomes after `event`.
    public static func evolve(_ state: RequestsState, _ event: RequestsEvent) -> RequestsState {
        var next = state
        switch event {
        case .asked(let request):
            next.requests[request.id] = request
            if !next.asked.contains(request.id) { next.asked.append(request.id) }
        case .answered(let id, let answer, let sharing):
            guard let open = state.requests[id] else { return next }
            next.requests[id] = answer == .once ? open.standing(.allowedOnce) : nil
            if let sharing { next.toShare[id] = sharing }
            // One of the space's own actors that asked is told how it ended.
            if case .actor = open.by {
                let ended: RequestEnd =
                    switch answer {
                    case .no: .refused
                    case .once: .granted
                    case .always, .everyone: .decideAgain
                    }
                next.untold[id] = Untold(asker: open.by, ended: ended)
            }
        case .spent(let id):
            next.requests[id] = nil
        case .closed(let id, let closing):
            // One of the space's own actors that asked is told: allowed another way, it decides
            // again; what it asked for gone, or no longer needed, it's refused.
            if let open = state.requests[id], case .actor = open.by {
                next.untold[id] = Untold(asker: open.by, ended: closing == .satisfied ? .decideAgain : .refused)
            }
            next.requests[id] = nil
        case .shared(let id):
            next.toShare[id] = nil
        case .told(let id):
            next.untold[id] = nil
        case .policySet(let policy):
            next.policy = policy
        }
        // Only what's still open is kept in order.
        next.asked.removeAll { next.requests[$0] == nil }
        return next
    }
}
