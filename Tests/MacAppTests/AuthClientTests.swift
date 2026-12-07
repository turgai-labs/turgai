import ComposableArchitecture
import Foundation
import Testing
import TurgaiModels

@testable import TurgaiClient

/// Who's signed in, as the app holds it: the session kept from last time signed in with again,
/// and let go of as it runs out, as the server refuses it, and as they sign out.
@MainActor
struct AuthClientTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    /// A kept session is signed in with again, and let go of once it runs out: whoever follows who's
    /// signed in is told each.
    @Test
    func aKeptSessionIsSignedInWithUntilItRunsOut() async throws {
        let clock = TestClock()
        let session = Session(server: .onThisMac, token: "token", expiresAt: now.addingTimeInterval(60))
        let ada = Me(id: "account-ada", name: "ada")
        let (auth, currentUser) = withDependencies {
            $0.sessions.load = { session }
            $0.continuousClock = clock
            $0.date.now = now
        } operation: {
            // Who they are, kept with it.
            let currentUser = Shared(.currentUser)
            currentUser.withLock { $0 = ada }
            return (AuthClient.live(), currentUser)
        }
        var told = await auth.sessions().makeAsyncIterator()
        #expect(await told.next() == .some(nil))

        #expect(try await auth.restore() == .onThisMac)
        #expect(await auth.session() == session)
        #expect(await told.next() == session)

        await clock.advance(by: .seconds(59))
        #expect(await auth.session() == session)
        #expect(currentUser.wrappedValue == ada)
        await clock.advance(by: .seconds(1))
        #expect(await told.next() == .some(nil))
        #expect(await auth.session() == nil)
        #expect(currentUser.wrappedValue == nil)
    }

    /// A kept session with no one kept with it isn't signed in with: who they are is unknown.
    @Test
    func aSessionWithNoOneIsntRestored() async throws {
        let auth = withDependencies {
            $0.sessions.load = {
                Session(server: .onThisMac, token: "token", expiresAt: Date(timeIntervalSince1970: 1_000_060))
            }
            $0.continuousClock = TestClock()
            $0.date.now = now
        } operation: {
            AuthClient.live()
        }
        #expect(try await auth.restore() == nil)
        #expect(await auth.session() == nil)
    }

    /// One kept that ran out already isn't signed in with.
    @Test
    func aSessionThatRanOutIsntRestored() async throws {
        let auth = withDependencies {
            $0.sessions.load = {
                Session(server: .onThisMac, token: "old", expiresAt: Date(timeIntervalSince1970: 999_999))
            }
            $0.continuousClock = TestClock()
            $0.date.now = now
        } operation: {
            AuthClient.live()
        }
        #expect(try await auth.restore() == nil)
        #expect(await auth.session() == nil)
    }

    /// The server refusing the session, or them signing out, lets it go, and it's no longer kept.
    @Test
    func aRefusedSessionIsLetGoOf() async throws {
        let session = Session(server: .onThisMac, token: "token", expiresAt: now.addingTimeInterval(60))
        let cleared = LockIsolated(0)
        let auth = withDependencies {
            $0.sessions.load = { session }
            $0.sessions.clear = { cleared.withValue { $0 += 1 } }
            $0.continuousClock = TestClock()
            $0.date.now = now
        } operation: {
            Shared(.currentUser).withLock { $0 = Me(id: "account-ada", name: "ada") }
            return AuthClient.live()
        }
        _ = try await auth.restore()
        await auth.refused()
        #expect(await auth.session() == nil)
        #expect(cleared.value == 1)

        _ = try await auth.restore()
        try await auth.signOut()
        #expect(await auth.session() == nil)
        #expect(cleared.value == 2)
    }
}
