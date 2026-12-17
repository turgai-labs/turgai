import Foundation
import TurgaiModels

/// The app's one connection as a value: whether someone's signed in, its socket, what waits to be
/// sent until the socket's open, the topics joined, and the pushes waiting for replies. What happens
/// to it goes in as an ``Event``; what's to be done comes out as ``Effect``s, which ``LiveSocket``
/// does. Nothing here opens a socket, waits or keeps time.
package struct LiveConnection: Equatable, Sendable {
    /// One socket opened for it: each another, so what an old one says is told apart.
    package struct SocketID: Hashable, Sendable {
        package let rawValue: Int
    }

    /// Its socket: none while no one's signed in; opening; open; closed, and why, until it's opened
    /// again; or refused, as the server doesn't take the session, which only signing in again ends.
    package enum Socket: Equatable, Sendable {
        case signedOut
        case opening(SocketID)
        case open(SocketID)
        case closed(why: String)
        case refused
    }

    package private(set) var socket = Socket.signedOut
    /// What's sent before the socket's open, in the order it was sent, as Phoenix's client buffers it.
    package private(set) var waiting: [LiveCommand] = []
    /// The topics joined, each as often as it's joined, joined again on each new socket, as
    /// Phoenix's client rejoins: a topic is followed until every join of it is left.
    package private(set) var joined: [LiveTopic: Int] = [:]
    /// The pushes someone waits for the reply to.
    package private(set) var requested: Set<LiveRequestID> = []
    /// The joins sent again on a new socket, whose replies no one waits for: what each says its topic
    /// is now is told as the topic's other events are.
    package private(set) var rejoins: Set<LiveRequestID> = []
    /// How many sockets it's opened.
    private var sockets = 0

    /// How long a push waits for its reply.
    package static let responseTimeout: Duration = .seconds(10)
    /// How long it waits before opening a socket again once one closes.
    package static let reconnectPause: Duration = .seconds(2)

    package init() {}

    /// How it stands, as those who use it are told.
    package var status: LiveStatus {
        switch socket {
        case .signedOut, .opening: .connecting
        case .open: .open
        case .closed(let why): .closed(why: why)
        case .refused: .closed(why: "The server doesn't take this sign-in. Sign in again.")
        }
    }

    /// The socket being opened or open: none otherwise.
    private var current: SocketID? {
        switch socket {
        case .opening(let id), .open(let id): id
        case .signedOut, .closed, .refused: nil
        }
    }

    /// What happens to it.
    package enum Event: Equatable, Sendable {
        /// Someone's signed in, or another session's taken the place of the one before.
        case signedIn
        case signedOut
        /// A push, `ref`, whose reply someone waits for.
        case requested(LiveRequestID, LiveRequest)
        /// Something sent, whose reply no one waits for.
        case sent(LiveCommand)
        case opened(SocketID)
        /// Something the socket heard, read.
        case heard(Heard, on: SocketID)
        /// The socket closed, and why.
        case closed(SocketID, why: String)
        /// The server didn't take the session the socket was opened with.
        case refused(SocketID)
        /// The push `ref` waited as long as a reply's waited for.
        case timedOut(LiveRequestID)
        /// The pause after a socket closed is over.
        case retryDue
    }

    /// What's to be done.
    package enum Effect: Equatable, Sendable {
        /// A socket opened, as whoever's signed in.
        case open(SocketID)
        case close(SocketID)
        /// `command` written to the socket, after what was written before it.
        case write(LiveCommand, on: SocketID)
        /// Whoever waits for the push `ref` given its reply, or why there's none.
        case respond(LiveRequestID, Result<LiveResponse, LiveSocketError>)
        /// Whoever listens told what was heard.
        case tell(LiveEvent)
        /// Whoever listens told how it stands now.
        case status(LiveStatus)
        /// ``Event/retryDue`` after `after`.
        case retry(after: Duration)
        /// ``Event/timedOut(_:)`` for `ref` after `after`.
        case timeout(LiveRequestID, after: Duration)
        /// Who's signed in told the server didn't take their session.
        case refuseSession
    }

    /// `event` happened: what's to be done. `newRef` gives each join sent again on a new socket its
    /// own reference.
    package mutating func reduce(_ event: Event, newRef: () -> LiveRequestID) -> [Effect] {
        switch event {
        case .signedIn:
            // Another session's: nothing of the one before is joined, waits or is waited for.
            let forgotten = socket == .signedOut ? [] : forget()
            return forgotten + openSocket(newRef)

        case .signedOut:
            let forgotten = forget()
            socket = .signedOut
            return forgotten + [.status(status)]

        case .requested(let ref, let request):
            switch request {
            case .join(let topic): joined[topic, default: 0] += 1
            case .leave(let topic):
                joined[topic, default: 0] -= 1
                if joined[topic, default: 0] <= 0 { joined[topic] = nil }
            case .memory, .forgetMemory, .setRemembering, .setPreferences, .archiveSpace, .unarchiveSpace,
                .leaveConversation, .deleteConversation, .stopConversation, .messages, .changeSchedule,
                .cancelReminder,
                .actOnPage, .answerRequest:
                break
            }
            requested.insert(ref)
            return [.timeout(ref, after: Self.responseTimeout)] + sending(.request(id: ref, request))

        case .sent(let command):
            return sending(command)

        case .opened(let id):
            guard socket == .opening(id) else { return [] }
            socket = .open(id)
            let written = waiting.map { Effect.write($0, on: id) }
            waiting = []
            return written + [.status(status)]

        case .heard(let heard, let id):
            guard current == id else { return [] }
            switch heard {
            case .unreadable(let ref):
                guard let ref else { return [] }
                rejoins.remove(ref)
                return responding(ref, .failure(.unreadable))
            case .event(let event):
                guard case .response(let ref, let reply) = event.payload else { return [.tell(event)] }
                // A join sent again: what it says its topic is now is told, as the topic's events are.
                if rejoins.remove(ref) != nil, case .joined(let now) = reply { return [.tell(now)] }
                return responding(ref, .success(reply))
            }

        case .closed(let id, let why):
            guard current == id else { return [] }
            socket = .closed(why: why)
            return dropped() + [.status(status), .retry(after: Self.reconnectPause)]

        case .refused(let id):
            guard current == id else { return [] }
            socket = .refused
            return dropped() + [.status(status), .refuseSession]

        case .timedOut(let ref):
            return responding(ref, .failure(.noResponse))

        case .retryDue:
            guard case .closed = socket else { return [] }
            return openSocket(newRef)
        }
    }

    /// `command` written now, while the socket's open; otherwise once it is.
    private mutating func sending(_ command: LiveCommand) -> [Effect] {
        guard case .open(let id) = socket else {
            waiting.append(command)
            return []
        }
        return [.write(command, on: id)]
    }

    /// Another socket opened: each topic joined again as often as it was, but for the joins that
    /// wait to be sent anyway, so each leave still finds one.
    private mutating func openSocket(_ newRef: () -> LiveRequestID) -> [Effect] {
        sockets += 1
        let id = SocketID(rawValue: sockets)
        socket = .opening(id)
        var waitingJoins: [LiveTopic: Int] = [:]
        for case .request(_, .join(let topic)) in waiting { waitingJoins[topic, default: 0] += 1 }
        for (topic, joins) in joined.sorted(by: { "\($0.key)" < "\($1.key)" }) {
            for _ in 0..<max(0, joins - waitingJoins[topic, default: 0]) {
                let ref = newRef()
                rejoins.insert(ref)
                waiting.append(.request(id: ref, .join(topic)))
            }
        }
        return [.status(status), .open(id)]
    }

    /// The socket gone: what waited to be sent on it isn't, and every push waited for fails.
    private mutating func dropped() -> [Effect] {
        waiting = []
        rejoins = []
        return failRequested()
    }

    /// Nothing joined, waiting or waited for, and the socket closed: as they sign out, or before
    /// another session's.
    private mutating func forget() -> [Effect] {
        let closing = current.map { [Effect.close($0)] } ?? []
        joined = [:]
        return closing + dropped()
    }

    private mutating func failRequested() -> [Effect] {
        let failed = requested.sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
        requested = []
        return failed.map { .respond($0, .failure(.closed)) }
    }

    /// The request `ref` answered with `result`, while someone still waits for it.
    private mutating func responding(_ ref: LiveRequestID, _ result: Result<LiveResponse, LiveSocketError>) -> [Effect] {
        guard requested.remove(ref) != nil else { return [] }
        return [.respond(ref, result)]
    }
}
