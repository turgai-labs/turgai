import ComposableArchitecture
import Foundation
import OSLog
import TurgaiModels

/// What signing in and out does that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "auth")

/// Who's signed in: the one place the session is, which whatever talks to the server asks for,
/// and which no feature holds; and who they are, as ``SharedReaderKey/currentUser`` shares it. Both
/// are let go of as they sign out, as the server refuses the session, and as it runs out.
@DependencyClient
package struct AuthClient: Sendable {
    /// The session signed in with now: none while signed out.
    package var session: @Sendable () async -> Session? = { nil }
    /// The session now, then each other one: none once signed out, refused, or run out.
    package var sessions: @Sendable () async -> AsyncStream<Session?> = { .finished }
    /// The session kept from last time, signed in with again, with who they are as it was kept: the
    /// server it's on. None when none is kept, or the one kept has run out. Refused when what's kept
    /// can't be read.
    package var restore: @Sendable () async throws -> ServerAddress?
    /// Signed in at the server as `username`, who they are read as it answers: refused as an
    /// ``AccountError``. Its session is kept for next time, or why not is said.
    package var signIn: @Sendable (ServerAddress, _ username: String, _ password: String) async throws -> SignedIn
    /// A new account at the server, its password typed twice, signed in to: refused as an
    /// ``AccountError``. Its session is kept for next time, or why not is said.
    package var register:
        @Sendable (ServerAddress, _ username: String, _ password: String, _ passwordAgain: String) async throws ->
            SignedIn
    /// Signed out: the session let go of, and no longer kept. Refused when what's kept can't be
    /// removed, which then still is.
    package var signOut: @Sendable () async throws -> Void
    /// The server doesn't take the session any more: it's let go of, as when it runs out.
    package var refused: @Sendable () async -> Void
}

/// Someone signed in.
package struct SignedIn: Equatable, Sendable {
    /// Why their session isn't kept for next time: none when it is.
    package let notKept: String?

    package init(notKept: String?) {
        self.notKept = notKept
    }
}

extension AuthClient: DependencyKey {
    package static let liveValue = live()

    /// Signing in and out as the app does, the session kept by `\.sessions`, run out by
    /// `\.continuousClock`: as the dependencies are where it's made.
    package static func live() -> AuthClient {
        @Dependency(\.sessions) var kept
        @Dependency(\.continuousClock) var clock
        @Dependency(\.date) var date
        let currentUser = Shared(.currentUser)
        let signedIn = SignedInSession(clock: clock, date: date, currentUser: currentUser)
        /// Signed in as the session the server gives, who they are read with it: kept for next
        /// time, or why not said.
        @Sendable func signingIn(_ session: Session) async throws -> SignedIn {
            await signedIn.set(session, as: try await me(as: session))
            do {
                try kept.save(session)
                return SignedIn(notKept: nil)
            } catch {
                log.error("The session wasn't kept: \(error, privacy: .public)")
                return SignedIn(notKept: error.localizedDescription)
            }
        }
        return AuthClient(
            session: { await signedIn.session },
            sessions: { await signedIn.sessions() },
            restore: {
                guard let session = try kept.load(), session.expiresAt > date.now,
                    let me = currentUser.wrappedValue
                else { return nil }
                await signedIn.set(session, as: me)
                return session.server
            },
            signIn: { server, username, password in
                try await signingIn(
                    try await postCredentials(
                        [
                            URLQueryItem(name: "username", value: username),
                            URLQueryItem(name: "password", value: password),
                        ], to: server, at: "login"))
            },
            register: { server, username, password, passwordAgain in
                try await signingIn(
                    try await postCredentials(
                        [
                            URLQueryItem(name: "username", value: username),
                            URLQueryItem(name: "password", value: password),
                            URLQueryItem(name: "passwordAgain", value: passwordAgain),
                        ], to: server, at: "register"))
            },
            signOut: {
                await signedIn.signOut()
                try kept.clear()
            },
            refused: {
                log.error("The server doesn't take the session")
                await signedIn.signOut()
                do {
                    try kept.clear()
                } catch {
                    log.error("The refused session is still kept: \(error, privacy: .public)")
                }
            }
        )
    }

    /// No one signed in: a test that signs someone in says how.
    package static let testValue: AuthClient = {
        var auth = AuthClient()
        auth.session = { nil }
        auth.sessions = { .finished }
        return auth
    }()
}

/// The session signed in with, who they are, and who's told each other session: let go of as it
/// runs out.
private actor SignedInSession {
    private(set) var session: Session?
    private var listeners: [UUID: AsyncStream<Session?>.Continuation] = [:]
    /// Letting it go as it runs out: none while none is signed in with.
    private var expiry: Task<Void, Never>?
    private let clock: any Clock<Duration>
    private let date: DateGenerator
    /// Who they are, for every screen that shows it.
    private let currentUser: Shared<Me?>

    init(clock: any Clock<Duration>, date: DateGenerator, currentUser: Shared<Me?>) {
        self.clock = clock
        self.date = date
        self.currentUser = currentUser
    }

    /// Signed in with `session`, as `me`.
    func set(_ session: Session, as me: Me) {
        currentUser.withLock { $0 = me }
        set(session)
    }

    /// Signed out: no session, and no one.
    func signOut() {
        currentUser.withLock { $0 = nil }
        set(nil)
    }

    /// Signed in with `session`, or out with none: whoever listens is told, when it's another.
    private func set(_ session: Session?) {
        guard session != self.session else { return }
        self.session = session
        expiry?.cancel()
        expiry = session.map { session in
            Task { [clock, date] in
                do {
                    try await clock.sleep(for: .seconds(session.expiresAt.timeIntervalSince(date.now)))
                } catch {
                    // Let go of, or another signed in with, before it ran out.
                    return
                }
                log.info("The session ran out")
                self.ranOut(session)
            }
        }
        for listener in listeners.values { listener.yield(session) }
    }

    /// `session` ran out: let go of, unless another is signed in with by now.
    private func ranOut(_ session: Session) {
        guard self.session == session else { return }
        signOut()
    }

    func sessions() -> AsyncStream<Session?> {
        let (sessions, continuation) = AsyncStream.makeStream(of: Session?.self)
        let listener = UUID()
        listeners[listener] = continuation
        continuation.onTermination = { _ in Task { await self.stopListening(listener) } }
        continuation.yield(session)
        return sessions
    }

    private func stopListening(_ listener: UUID) {
        listeners[listener] = nil
    }
}

/// Who `session` is of, as the server says.
private func me(as session: Session) async throws -> Me {
    let response: (Data, URLResponse)
    do {
        response = try await URLSession.shared.data(for: session.request("api/v1/me"))
    } catch {
        throw AccountError.unavailable(error.localizedDescription)
    }
    guard let http = response.1 as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
        throw AccountError.unavailable("status \((response.1 as? HTTPURLResponse)?.statusCode ?? 0)")
    }
    return try JSONDecoder().decode(Me.self, from: response.0)
}

/// Posts the web app's credentials form and returns the session its redirect sets.
private func postCredentials(_ fields: [URLQueryItem], to server: ServerAddress, at path: String) async throws
    -> Session
{
    let url = server.url.appending(path: path)
    // A fresh cookie jar per attempt, so only this attempt's cookie is read.
    let session = URLSession(configuration: .ephemeral)
    var form = URLComponents()
    form.queryItems = fields
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    // The server reads "+" as a space, so a literal plus must be escaped.
    request.httpBody = Data((form.percentEncodedQuery ?? "").replacing("+", with: "%2B").utf8)

    let response: URLResponse
    do {
        (_, response) = try await session.data(for: request)
    } catch {
        throw AccountError.unavailable(error.localizedDescription)
    }
    if let http = response as? HTTPURLResponse, http.statusCode >= 500 {
        throw AccountError.unavailable("status \(http.statusCode)")
    }
    // Success redirects with the session cookie; a refusal shows the form again.
    guard
        let cookie = session.configuration.httpCookieStorage?.cookies(for: server.url)?
            .first(where: { $0.name == ServerAddress.sessionCookie }),
        let expiresAt = cookie.expiresDate
    else { throw AccountError.rejected }
    return Session(server: server, token: cookie.value, expiresAt: expiresAt)
}

extension SharedReaderKey where Self == FileStorageKey<Me?>.Default {
    /// Who's signed in, kept between launches as their session is: none while no one is. Only
    /// ``AuthClient`` changes it; every screen that shows who they are reads it.
    package static var currentUser: Self {
        Self[.fileStorage(.applicationSupportDirectory.appending(path: "Turgai/current-user.json")), default: nil]
    }
}

extension DependencyValues {
    package var auth: AuthClient {
        get { self[AuthClient.self] }
        set { self[AuthClient.self] = newValue }
    }
}
