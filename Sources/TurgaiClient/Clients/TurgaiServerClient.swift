import ComposableArchitecture
import Foundation
import TurgaiModels

/// A Turgai server's HTTP endpoints: its status at an address, the rest as whoever's signed in, at
/// their server. Signing in and out is ``AuthClient``'s.
@DependencyClient
package struct TurgaiServerClient: Sendable {
    /// Throws when the server doesn't answer.
    package var status: @Sendable (ServerAddress) async throws -> TurgaiServerStatus
    /// A new conversation, in the space `spaceID`, with its main bot.
    package var startConversation: @Sendable (_ spaceID: SpaceID) async throws -> Conversation
    /// Who's in the conversation of the space: its bot and its people.
    package var participants: @Sendable (SpaceID, ConversationID) async throws -> [ParticipantSummary]
    /// One of the agent's turns in the conversation of the space, step by step: the tools it called
    /// and what they gave back, read over HTTP as it's asked for.
    package var turn: @Sendable (SpaceID, ConversationID, TurnID) async throws -> TurnRecord
    /// Who's in a space, as the account's person sees them.
    package var people: @Sendable (_ spaceID: SpaceID) async throws -> [SpacePerson]
    /// The conversation of the space called `title` from now on.
    package var titleConversation: @Sendable (SpaceID, ConversationID, _ title: String) async throws -> Void
    /// A new space called `name`, the account's person its admin, and `bot` its first bot.
    package var makeSpace: @Sendable (_ name: String, _ bot: BotConfiguration) async throws -> SpaceSummary
    /// A space called `name` from now on.
    package var renameSpace: @Sendable (_ spaceID: SpaceID, _ name: String) async throws -> SpaceSummary
    /// A new invite to a space, working until it's used.
    package var makeInvite: @Sendable (_ spaceID: SpaceID) async throws -> SpaceInviteOffer
    /// The space `link` invites to, joined by the account's person.
    package var joinSpace: @Sendable (SpaceInviteLink) async throws -> SpaceSummary
    /// What a provider offers, asked with what's chosen so far for a bot's model.
    package var models: @Sendable (ModelsRequest) async throws -> ModelsAnswer
    /// A space's bots, the main first, as the account's person sees them.
    package var bots: @Sendable (SpaceID) async throws -> [SpaceBot]
    /// A bot added to a space.
    package var addBot: @Sendable (SpaceID, BotConfiguration) async throws -> SpaceBot
    /// A space's bot as it's configured from now on.
    package var changeBot: @Sendable (SpaceID, BotID, BotConfiguration) async throws -> SpaceBot
    /// A bot removed from a space.
    package var removeBot: @Sendable (SpaceID, BotID) async throws -> Void
    /// A bot its space's main one from now on.
    package var chooseMainBot: @Sendable (SpaceID, BotID) async throws -> Void
    /// A space's integrations, as the account's person, who may configure them, sees them.
    package var integrations: @Sendable (SpaceID) async throws -> [SpaceIntegration]
    /// An integration added to a space.
    package var addIntegration: @Sendable (SpaceID, IntegrationSettings) async throws -> Void
    /// A space's integration as it's set up from now on.
    package var changeIntegration: @Sendable (SpaceID, _ id: String, IntegrationSettings) async throws -> Void
    /// An integration removed from a space.
    package var removeIntegration: @Sendable (SpaceID, _ id: String) async throws -> Void
}

/// What the server refused, and why, as it said it.
package struct ServerRefusal: Error, Equatable {
    package let error: ChatError
}

/// An answer from the server the app can't read: a status it didn't expect, with no reason it can
/// read.
package enum ServerAnswer: Error, Equatable {
    case unreadable(status: Int?)
}

package enum AccountError: Error, Equatable {
    /// The server answered with its form again instead of a session.
    case rejected
    case unavailable(String)
}

extension TurgaiServerClient: DependencyKey {
    package static let liveValue: TurgaiServerClient = {
        @Dependency(\.auth) var auth
        let statusSession = URLSession(configuration: .ephemeral)
        return TurgaiServerClient(
            status: { server in
                var request = URLRequest(url: server.url.appending(path: "api/v1/status"))
                request.timeoutInterval = 2
                let (data, _) = try await statusSession.data(for: request)
                return try JSONDecoder().decode(TurgaiServerStatus.self, from: data)
            },
            startConversation: { space in
                try await api(
                    "POST", "api/v1/conversations", body: CreateConversationRequest(spaceID: space), as: auth)
            },
            participants: { space, id in
                try await api(
                    "GET", "api/v1/spaces/\(space.rawValue)/conversations/\(id.rawValue)/participants", as: auth)
            },
            turn: { space, id, turn in
                try await api(
                    "GET",
                    "api/v1/spaces/\(space.rawValue)/conversations/\(id.rawValue)/turns/\(turn.rawValue.uuidString)",
                    as: auth)
            },
            people: { space in try await api("GET", "api/v1/spaces/\(space.rawValue)/people", as: auth) },
            titleConversation: { space, id, title in
                _ = try await request(
                    "PATCH", "api/v1/spaces/\(space.rawValue)/conversations/\(id.rawValue)",
                    body: TitleConversationRequest(title: title), as: auth)
            },
            makeSpace: { name, bot in
                try await api("POST", "api/v1/spaces", body: MakeSpaceRequest(name: name, bot: bot), as: auth)
            },
            renameSpace: { space, name in
                try await api(
                    "PATCH", "api/v1/spaces/\(space.rawValue)", body: RenameSpaceRequest(name: name), as: auth)
            },
            makeInvite: { space in
                try await api(
                    "POST", "api/v1/spaces/\(space.rawValue)/invites", body: MakeInviteRequest(validForDays: nil),
                    as: auth)
            },
            joinSpace: { link in
                try await api(
                    "POST", "api/v1/spaces/\(link.spaceID.rawValue)/join", body: JoinSpaceRequest(token: link.token),
                    as: auth)
            },
            models: { asked in try await api("POST", "api/v1/models", body: asked, as: auth) },
            bots: { space in try await api("GET", "api/v1/spaces/\(space.rawValue)/bots", as: auth) },
            addBot: { space, bot in
                try await api("POST", "api/v1/spaces/\(space.rawValue)/bots", body: bot, as: auth)
            },
            changeBot: { space, id, bot in
                try await api(
                    "PATCH", "api/v1/spaces/\(space.rawValue)/bots/\(id.rawValue)", body: bot, as: auth)
            },
            removeBot: { space, id in
                _ = try await request("DELETE", "api/v1/spaces/\(space.rawValue)/bots/\(id.rawValue)", as: auth)
            },
            chooseMainBot: { space, id in
                _ = try await request(
                    "PUT", "api/v1/spaces/\(space.rawValue)/bots/\(id.rawValue)/main", as: auth)
            },
            integrations: { space in
                try await api("GET", "api/v1/spaces/\(space.rawValue)/integrations", as: auth)
            },
            addIntegration: { space, settings in
                _ = try await request(
                    "POST", "api/v1/spaces/\(space.rawValue)/integrations", body: settings, as: auth)
            },
            changeIntegration: { space, id, settings in
                _ = try await request(
                    "PATCH", "api/v1/spaces/\(space.rawValue)/integrations/\(id)", body: settings, as: auth)
            },
            removeIntegration: { space, id in
                _ = try await request("DELETE", "api/v1/spaces/\(space.rawValue)/integrations/\(id)", as: auth)
            }
        )
    }()
}

/// The API's answer to `method` on `path`, asked as whoever `auth` says is signed in: refused unless
/// it succeeded.
private func api<Answer: Decodable>(
    _ method: String, _ path: String, body: (some Encodable)? = Optional<String>.none, as auth: AuthClient
) async throws -> Answer {
    try JSONDecoder().decode(Answer.self, from: try await request(method, path, body: body, as: auth))
}

/// What the API answers to `method` on `path`, asked as whoever `auth` says is signed in: refused
/// unless it succeeded, and with no one signed in. A session the server no longer takes is let go of.
private func request(
    _ method: String, _ path: String, body: (some Encodable)? = Optional<String>.none, as auth: AuthClient
) async throws -> Data {
    guard let account = await auth.session() else { throw NotSignedIn() }
    var request = account.request(path)
    request.httpMethod = method
    if let body {
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
    }
    let (data, response) = try await URLSession.shared.data(for: request)
    if (response as? HTTPURLResponse)?.statusCode == 401 {
        await auth.refused()
        throw NotSignedIn()
    }
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
        // A refusal the API explains says why; any other answer is one the app can't read.
        if let refused = try? JSONDecoder().decode(ChatError.self, from: data) { throw ServerRefusal(error: refused) }
        throw ServerAnswer.unreadable(status: (response as? HTTPURLResponse)?.statusCode)
    }
    return data
}

extension DependencyValues {
    package var server: TurgaiServerClient {
        get { self[TurgaiServerClient.self] }
        set { self[TurgaiServerClient.self] = newValue }
    }
}
