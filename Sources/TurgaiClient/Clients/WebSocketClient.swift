import ComposableArchitecture
import Foundation
import OSLog
import TurgaiModels

/// What the app's connection does, as Console shows it: what it sends, what comes back and when,
/// and how it ends.
private let log = Logger(subsystem: "Turgai", category: "live")

/// The app's one connection, `/api/v1/live`. It keeps itself: open while someone's signed in, as
/// ``AuthClient`` says, made again when it drops, closed as they sign out. No one who uses it opens
/// it, or needs it open first: what's sent or asked before it's open waits until it is.
@DependencyClient
package struct WebSocketClient: Sendable {
    /// How the connection stands, now and as it changes, until the one listening stops.
    package var status: @Sendable () async -> AsyncStream<LiveStatus> = { .finished }
    /// What the connection hears, but replies, from whichever connection is open, until the one
    /// listening stops: a connection made again doesn't end it.
    package var events: @Sendable () async -> AsyncStream<LiveEvent> = { .finished }
    /// Sends what the window asks on the connection: a conversation to show, a message to it, or an
    /// answer to an access request. Before it's open, it waits until it is.
    package var send: @Sendable (LiveCommand) async throws -> Void
    /// Sends `request` and waits for its response: throws when the connection closes first, or no reply
    /// comes in time.
    package var request: @Sendable (LiveRequest) async throws -> LiveResponse
}

/// How the app's connection stands: being opened; open; or closed, and why, until it's opened again.
package enum LiveStatus: Equatable, Sendable {
    case connecting
    case open
    case closed(why: String)
}

/// Why a push got no reply.
package enum LiveSocketError: Error, Equatable {
    /// The connection closed before it came.
    case closed
    /// It didn't come in time.
    case noResponse
    /// It came, and said it couldn't be done, and why.
    case failed(ChatError)
    /// It came, but wasn't what was asked for.
    case refused
    /// It came, but couldn't be read, as from a server newer than the app.
    case unreadable
}

/// What the connection heard, read: an event, or what couldn't be read, which is skipped, and,
/// when it was a reply, fails only the push it answers. One thing that can't be read never ends
/// the connection.
package enum Heard: Equatable, Sendable {
    case event(LiveEvent)
    /// It couldn't be read; the push it replies to, when it's a reply whose ref can be.
    case unreadable(reply: LiveRequestID?)

    package init(_ text: String) {
        let data = Data(text.utf8)
        if let event = try? JSONDecoder().decode(LiveEvent.self, from: data) {
            self = .event(event)
        } else {
            self = .unreadable(reply: (try? JSONDecoder().decode(Replying.self, from: data))?.ref)
        }
    }

    /// Only which push something replies to.
    private struct Replying: Decodable {
        let ref: LiveRequestID
    }
}

extension WebSocketClient {
    /// `request` done: throws when it wasn't.
    package func perform(_ request: LiveRequest) async throws {
        switch try await self.request(request) {
        // Asked of whoever decides, it shows among what's asked: nothing failed.
        case .ok, .joined, .asked: return
        case .failed(let error): throw LiveSocketError.failed(error)
        case .memory, .messages: throw LiveSocketError.refused
        }
    }

    /// What was said in `conversation` of `space` before the message `before`: a page of it.
    package func messages(
        in conversation: ConversationID, of space: SpaceID, before: MessageID
    ) async throws -> MessagePage {
        switch try await request(.messages(in: conversation, of: space, before: before)) {
        case .messages(let page): return page
        case .failed(let error): throw LiveSocketError.failed(error)
        case .ok, .joined, .memory, .asked: throw LiveSocketError.refused
        }
    }

    /// `topic` joined: what it is now, as its join's answer tells it, as the chat's open answers
    /// with its history; none for a topic that tells nothing until it changes.
    package func join(_ topic: LiveTopic) async throws -> LiveEvent? {
        switch try await request(.join(topic)) {
        case .joined(let now): return now
        case .ok: return nil
        case .failed(let error): throw LiveSocketError.failed(error)
        case .memory, .messages, .asked: throw LiveSocketError.refused
        }
    }

    /// `topic` followed while `listen` hears it: what it is now, as its join answers, then each
    /// change as the connection hears it, listened to before it's joined, so none goes unheard.
    /// Left once `listen` ends, also when it's cancelled, as it is when another space is shown. A
    /// join the connection dropped is joined again as it's back, which tells what it is then; one
    /// the server refused is left, and refused here.
    package func following(
        _ topic: LiveTopic, _ listen: (AsyncStream<LiveEvent>) async -> Void
    ) async throws(ScreenFailure) {
        let heard = await events()
        let (told, telling) = AsyncStream.makeStream(of: LiveEvent.self)
        do {
            let now = try await join(topic)
            log.info(
                "Joined \(String(describing: topic), privacy: .public): \(now.map { $0.type.rawValue } ?? "nothing", privacy: .public)"
            )
            if let now { telling.yield(now) }
        } catch {
            switch Failure(error) {
            case .disconnected:
                log.info("Joined again once the connection is back: \(String(describing: topic), privacy: .public)")
            case .screen(let failure):
                log.error("Not joined \(String(describing: topic), privacy: .public): \(error, privacy: .public)")
                await leave(topic)
                throw failure
            }
        }
        let forwarding = Task {
            for await event in heard { telling.yield(event) }
            telling.finish()
        }
        await listen(told)
        log.info(
            "Following \(String(describing: topic), privacy: .public) ended, cancelled: \(Task.isCancelled, privacy: .public)"
        )
        forwarding.cancel()
        await Task { await leave(topic) }.value
    }

    /// `topic` left: one that isn't is said, as nothing waits for it.
    private func leave(_ topic: LiveTopic) async {
        do {
            try await perform(.leave(topic))
        } catch {
            log.info("Not left \(String(describing: topic), privacy: .public): \(error, privacy: .public)")
        }
    }
}

extension WebSocketClient: DependencyKey {
    package static let liveValue: WebSocketClient = {
        @Dependency(\.auth) var auth
        let socket = LiveSocket(auth: auth)
        return WebSocketClient(
            status: { await socket.statuses() },
            events: { await socket.events() },
            send: { await socket.send($0) },
            request: { try await socket.request($0) }
        )
    }()

    /// No connection: a test that uses it says how it answers.
    package static let testValue = WebSocketClient(
        status: { .finished }, events: { .finished },
        send: unimplemented("WebSocketClient.send"),
        request: unimplemented("WebSocketClient.request")
    )
}

extension DependencyValues {
    package var webSocketClient: WebSocketClient {
        get { self[WebSocketClient.self] }
        set { self[WebSocketClient.self] = newValue }
    }
}

/// The connection's shell: the sockets, who waits for replies and who listens, and the time it
/// keeps. What happens goes to ``LiveConnection``, and this does what it says, nothing more.
private actor LiveSocket {
    private var connection = LiveConnection()
    /// Who waits for each push's reply.
    private var waiting: [LiveRequestID: CheckedContinuation<LiveResponse, any Error>] = [:]
    /// When each request still waited for was made.
    private var requestedAt: [LiveRequestID: ContinuousClock.Instant] = [:]
    /// Each socket opened and not yet gone: how it's written to, and what runs it.
    private var sockets: [LiveConnection.SocketID: Opened] = [:]
    /// Who listens to what's heard, and to how it stands, while they listen.
    private var listeners: [UUID: AsyncStream<LiveEvent>.Continuation] = [:]
    private var statusListeners: [UUID: AsyncStream<LiveStatus>.Continuation] = [:]
    /// Who's signed in, which a socket's opened as.
    private let auth: AuthClient
    /// What follows who's signed in: started as it's first used.
    private var keeping: Task<Void, Never>?

    private struct Opened {
        /// What's written to it, in order.
        let outgoing: AsyncStream<LiveCommand>.Continuation
        let running: Task<Void, Never>
    }

    init(auth: AuthClient) {
        self.auth = auth
    }

    /// `event` told to the connection, and what it says done.
    private func happened(_ event: LiveConnection.Event) {
        for effect in connection.reduce(event, newRef: { LiveRequestID() }) { perform(effect) }
    }

    private func perform(_ effect: LiveConnection.Effect) {
        switch effect {
        case .open(let id):
            log.info("Connecting, joining \(self.connection.rejoins.count, privacy: .public) topics again")
            let (outgoing, writing) = AsyncStream.makeStream(of: LiveCommand.self)
            sockets[id] = Opened(outgoing: writing, running: Task { await self.run(id, writing: outgoing) })
        case .close(let id):
            sockets.removeValue(forKey: id)?.running.cancel()
        case .write(let command, let id):
            sockets[id]?.outgoing.yield(command)
        case .respond(let ref, let result):
            let took = requestedAt.removeValue(forKey: ref).map { ContinuousClock.now - $0 }
            guard let waited = waiting.removeValue(forKey: ref) else { return }
            switch result {
            case .success(let reply):
                log.info(
                    "Replied \(ref.rawValue, privacy: .public): \(reply.description, privacy: .public), after \(String(describing: took), privacy: .public)"
                )
                waited.resume(returning: reply)
            case .failure(let error):
                log.error("No reply \(ref.rawValue, privacy: .public): \(error, privacy: .public)")
                waited.resume(throwing: error)
            }
        case .tell(let event):
            for listener in listeners.values { listener.yield(event) }
        case .status(let status):
            for listener in statusListeners.values { listener.yield(status) }
        case .retry(let pause):
            Task {
                do { try await Task.sleep(for: pause) } catch { return }
                self.happened(.retryDue)
            }
        case .timeout(let ref, let pause):
            Task {
                do { try await Task.sleep(for: pause) } catch { return }
                self.happened(.timedOut(ref))
            }
        case .refuseSession:
            log.error("Connection ended: the session isn't taken")
            Task { await self.auth.refused() }
        }
    }

    /// Follows who's signed in from its first use on.
    private func keepConnected() {
        guard keeping == nil else { return }
        keeping = Task {
            for await session in await auth.sessions() {
                self.happened(session == nil ? .signedOut : .signedIn)
            }
        }
    }

    /// The socket `id`, as whoever's signed in, to their server, until it closes, a message can't be
    /// received or written, or a ping isn't answered: what it hears and how it ends told to the
    /// connection.
    private func run(_ id: LiveConnection.SocketID, writing outgoing: AsyncStream<LiveCommand>) async {
        guard let account = await auth.session() else {
            happened(.closed(id, why: "No one is signed in."))
            return
        }
        // To the session's own server, as a socket, its opening and closing told by its delegate, as
        // TCA's socket is.
        var request = account.request("api/v1/live")
        var components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        components.scheme = account.server.url.scheme == "https" ? "wss" : "ws"
        request.url = components.url
        let delegate = SocketDelegate()
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        let task = session.webSocketTask(with: request)
        task.resume()
        let why = await withTaskGroup(of: (any Error)?.self) { group in
            group.addTask {
                for await result in Self.receive(task) {
                    switch result {
                    case .success(.string(let text)): await self.heard(text, on: id)
                    case .success: continue
                    case .failure(let error): return error
                    }
                }
                return nil
            }
            group.addTask {
                for await event in delegate.events {
                    switch event {
                    case .opened:
                        log.info("Open, sending what's waiting")
                        await self.happened(.opened(id))
                    case .closed(let code):
                        log.info("Closed: \(code.rawValue, privacy: .public)")
                        return nil
                    }
                }
                return nil
            }
            group.addTask {
                for await command in outgoing {
                    do {
                        let data = try JSONEncoder().encode(command)
                        try await task.send(.string(String(decoding: data, as: UTF8.self)))
                    } catch {
                        return error
                    }
                }
                return nil
            }
            group.addTask { await Self.keepAlive(task) }
            let why = await group.next() ?? nil
            group.cancelAll()
            return why
        }
        let refused = task.closeCode == .policyViolation
        task.cancel(with: .goingAway, reason: nil)
        session.finishTasksAndInvalidate()
        sockets[id] = nil
        if refused {
            happened(.refused(id))
        } else {
            log.error("Connection ended: \(why.map { "\($0)" } ?? "closed", privacy: .public)")
            happened(.closed(id, why: why?.localizedDescription ?? "The server closed the connection."))
        }
    }

    /// `text`, heard on the socket `id`, read and told to the connection.
    private func heard(_ text: String, on id: LiveConnection.SocketID) {
        let heard = Heard(text)
        if case .unreadable = heard { log.error("Not read: \(String(text.prefix(300)), privacy: .public)") }
        happened(.heard(heard, on: id))
    }

    /// `task`'s messages, each as it comes, a failure as one of them: the one place a socket's
    /// messages are made a stream, as TCA's socket makes them.
    private nonisolated static func receive(
        _ task: URLSessionWebSocketTask
    ) -> AsyncStream<Result<URLSessionWebSocketTask.Message, any Error>> {
        AsyncStream { continuation in
            let receiving = Task {
                while !Task.isCancelled {
                    do {
                        continuation.yield(.success(try await task.receive()))
                    } catch {
                        continuation.yield(.failure(error))
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in receiving.cancel() }
        }
    }

    /// `task` pinged every ten seconds, as TCA's socket is, so a connection gone quiet is noticed:
    /// why it's gone, once a ping isn't answered.
    private nonisolated static func keepAlive(_ task: URLSessionWebSocketTask) async -> (any Error)? {
        for await _ in ContinuousClock().timer(interval: .seconds(10)) {
            do {
                try await withCheckedThrowingContinuation { (answered: CheckedContinuation<Void, any Error>) in
                    // The pong's handler can be called more than once: as a connection dies, once for
                    // each way it failed. The first call answers the ping; the rest find it answered.
                    let waiting = LockIsolated<CheckedContinuation<Void, any Error>?>(answered)
                    task.sendPing { error in
                        let answered = waiting.withValue { waiting in
                            defer { waiting = nil }
                            return waiting
                        }
                        guard let answered else { return }
                        if let error { answered.resume(throwing: error) } else { answered.resume() }
                    }
                }
            } catch {
                return error
            }
        }
        return nil
    }

    /// How it stands, now and as it changes, until the stream's dropped.
    package func statuses() -> AsyncStream<LiveStatus> {
        keepConnected()
        let (statuses, continuation) = AsyncStream.makeStream(of: LiveStatus.self)
        let listener = UUID()
        statusListeners[listener] = continuation
        continuation.onTermination = { _ in Task { await self.stopListeningToStatus(listener) } }
        continuation.yield(connection.status)
        return statuses
    }

    private func stopListeningToStatus(_ listener: UUID) {
        statusListeners[listener] = nil
    }

    /// What's heard from now on, until the stream's dropped.
    package func events() -> AsyncStream<LiveEvent> {
        keepConnected()
        let (events, continuation) = AsyncStream.makeStream(of: LiveEvent.self)
        let listener = UUID()
        listeners[listener] = continuation
        continuation.onTermination = { _ in Task { await self.stopListening(listener) } }
        return events
    }

    private func stopListening(_ listener: UUID) {
        listeners[listener] = nil
    }

    /// `command` sent: now, while the socket's open; once it is, otherwise.
    package func send(_ command: LiveCommand) {
        keepConnected()
        happened(.sent(command))
    }

    /// `request` sent, and its response waited for: throws when the socket closes first, or no reply
    /// comes in time.
    package func request(_ request: LiveRequest) async throws -> LiveResponse {
        keepConnected()
        let ref = LiveRequestID()
        log.info("Asked \(ref.rawValue, privacy: .public): \(String(describing: request), privacy: .public)")
        return try await withCheckedThrowingContinuation { continuation in
            waiting[ref] = continuation
            requestedAt[ref] = .now
            happened(.requested(ref, request))
        }
    }
}

/// What a socket's delegate tells of it: that it opened, and that it closed, and how.
private enum SocketEvent: Sendable {
    case opened
    case closed(URLSessionWebSocketTask.CloseCode)
}

/// A socket's delegate: its opening and closing, as a stream, as TCA's socket's delegate tells
/// them. It ends as the socket closes, or fails before it opens.
private final class SocketDelegate: NSObject, URLSessionWebSocketDelegate, Sendable {
    let events: AsyncStream<SocketEvent>
    private let telling: AsyncStream<SocketEvent>.Continuation

    override init() {
        (events, telling) = AsyncStream.makeStream(of: SocketEvent.self)
    }

    func urlSession(
        _ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?
    ) {
        telling.yield(.opened)
    }

    func urlSession(
        _ session: URLSession, webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?
    ) {
        telling.yield(.closed(closeCode))
        telling.finish()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        telling.finish()
    }
}
