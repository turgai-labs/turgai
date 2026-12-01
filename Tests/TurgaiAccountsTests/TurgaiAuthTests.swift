import Foundation
import Testing

@testable import TurgaiAccounts

@Suite("Turgai authentication")
struct TurgaiAuthTests {
    @Test("first administrator uses a browser challenge and survives restart")
    func bootstrapAndPersistence() async throws {
        let accounts = AccountStorage.test
        let sessionSecret = SessionSecretStorage.test
        let auth = try await TurgaiAuth(accounts: accounts, sessionSecret: sessionSecret)
        let challenge = await auth.issueBootstrapChallenge()
        let account = try await auth.bootstrap(
            username: "admin",
            password: "correct horse battery staple",
            challenge: challenge,
            confirmation: challenge
        )

        #expect(account.role == .administrator)
        #expect(try await auth.hasAdmin())
        await #expect(throws: TurgaiAuthError.setupAlreadyCompleted) {
            try await auth.bootstrap(
                username: "second",
                password: "correct horse battery staple",
                challenge: challenge,
                confirmation: challenge
            )
        }

        let restarted = try await TurgaiAuth(accounts: accounts, sessionSecret: sessionSecret)
        let session = try await restarted.signIn(
            username: "admin",
            password: "correct horse battery staple"
        )
        let authenticatedAdmin = try await restarted.authenticate(session.token)
        #expect(authenticatedAdmin.username == "admin")
    }

    @Test("bootstrap challenges expire and are consumed")
    func bootstrapChallengeLifetime() async throws {
        let auth = try await TurgaiAuth(accounts: .test, sessionSecret: .test)
        let issuedAt = Date(timeIntervalSince1970: 1_000)
        let expiredChallenge = await auth.issueBootstrapChallenge(now: issuedAt)
        await #expect(throws: TurgaiAuthError.invalidSetupChallenge) {
            try await auth.bootstrap(
                username: "admin",
                password: "correct horse battery staple",
                challenge: expiredChallenge,
                confirmation: expiredChallenge,
                now: issuedAt.addingTimeInterval(TurgaiAuth.bootstrapChallengeLifetime + 1)
            )
        }

        let challenge = await auth.issueBootstrapChallenge()
        await #expect(throws: TurgaiAuthError.invalidUsername) {
            try await auth.bootstrap(
                username: "x",
                password: "correct horse battery staple",
                challenge: challenge,
                confirmation: challenge
            )
        }
        await #expect(throws: TurgaiAuthError.invalidSetupChallenge) {
            try await auth.bootstrap(
                username: "admin",
                password: "correct horse battery staple",
                challenge: challenge,
                confirmation: challenge
            )
        }
    }

    @Test("member registration is approved and can sign in immediately")
    func immediateRegistration() async throws {
        let auth = try await TurgaiAuth(accounts: .test, sessionSecret: .test)
        let account = try await auth.register(
            username: "member",
            password: "correct horse battery staple"
        )
        #expect(account.status == .approved)

        let session = try await auth.signIn(
            username: "member",
            password: "correct horse battery staple"
        )
        let authenticatedMember = try await auth.authenticate(session.token)
        #expect(authenticatedMember.username == "member")
    }

    @Test("a guest's token says who they are, and nothing else passes as one")
    func guestTokens() async throws {
        let auth = try await TurgaiAuth(accounts: .test, sessionSecret: .test)
        let (guest, token) = try await auth.newGuest()

        #expect(try await auth.guest(from: token) == guest)
        await #expect(throws: NotAGuestToken()) { try await auth.guest(from: token + "x") }
        await #expect(throws: NotAGuestToken()) { try await auth.guest(from: "a.b.c") }

        // Another Turgai's signature doesn't count here.
        let other = try await TurgaiAuth(accounts: .test, sessionSecret: .test)
        await #expect(throws: NotAGuestToken()) { try await other.guest(from: token) }

        // A session isn't a guest, and a guest isn't a session.
        _ = try await auth.register(username: "member", password: "correct horse battery staple")
        let session = try await auth.signIn(username: "member", password: "correct horse battery staple")
        await #expect(throws: NotAGuestToken()) { try await auth.guest(from: session.token) }
        await #expect(throws: TurgaiAuthError.invalidSession) { try await auth.authenticate(token) }
    }

    @Test("bad credentials and invalid setup challenges are rejected")
    func rejectsInvalidCredentials() async throws {
        let auth = try await TurgaiAuth(accounts: .test, sessionSecret: .test)
        let invalidChallenge = await auth.issueBootstrapChallenge()
        await #expect(throws: TurgaiAuthError.invalidSetupChallenge) {
            try await auth.bootstrap(
                username: "admin",
                password: "correct horse battery staple",
                challenge: invalidChallenge,
                confirmation: "wrong-challenge"
            )
        }
        let challenge = await auth.issueBootstrapChallenge()
        _ = try await auth.bootstrap(
            username: "admin",
            password: "correct horse battery staple",
            challenge: challenge,
            confirmation: challenge
        )
        await #expect(throws: TurgaiAuthError.invalidCredentials) {
            try await auth.signIn(username: "admin", password: "not the password")
        }
    }
}
