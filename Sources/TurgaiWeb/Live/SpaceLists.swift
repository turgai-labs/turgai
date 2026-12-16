import DistributedCluster
import TurgaiCalls
import TurgaiConversations
import TurgaiModels
import TurgaiPeople
import TurgaiSpaces

// A space's lists as one of its people sees them: what a page that shows one starts with, and
// shows again as it changes, as its topic tells it; the same as its route answers.

/// The people of `space`, each by name, with their groups, in order of name, as `person` sees them.
func people(of space: Space, for person: TurgaiPeople.UserID, named names: ParticipantNames) async throws
    -> [SpacePerson]
{
    var listed: [SpacePerson] = []
    for (someone, groups) in try await space.people(for: person) {
        listed.append(
            SpacePerson(
                id: someone.key, name: try await names.name(of: .person(Person(someone))),
                groups: groups.map(\.rawValue).sorted()))
    }
    return listed.sorted { $0.name < $1.name }
}

/// The bots of `space`, the main first, as `person`, who may use them, sees them: each with its
/// configuration, but its key.
func bots(of space: Space, for person: TurgaiPeople.UserID) async throws -> [SpaceBot] {
    try await space.bots(for: person).enumerated().map { SpaceBot($1, isMain: $0 == 0) }
}

/// The integrations of `space`, whose id is `id`, as `person`, who may configure them, sees them:
/// each with how it runs, and whether its token is kept.
func integrations(
    of space: Space, _ id: TurgaiSpaces.SpaceID, for person: TurgaiPeople.UserID, secrets: ChannelSecretStore,
    on system: ClusterSystem
) async throws -> [SpaceIntegration] {
    let scope = try await space.scope(of: person)
    var listed: [SpaceIntegration] = []
    for integration in try await space.integrations(for: person) {
        let status = try await CallChain.$current.withValue(.start(scope, in: nil)) {
            try await IntegrationRun.of(integration.id, in: id, on: system).status
        }
        listed.append(
            SpaceIntegration(
                integration, status: status, hasToken: try await secrets.hasToken(for: integration.id.rawValue)))
    }
    return listed
}

extension APIConversation {
    /// Who's in it as `outline` says, each by name: its bots first, then its people, each by name.
    func participants(in outline: ConversationOutline) async throws -> [ParticipantSummary] {
        var participants: [ParticipantSummary] = []
        for participant in outline.participants {
            participants.append(try await names.summary(of: participant))
        }
        return participants.sorted { ($0.kind == .agent ? 0 : 1, $0.name) < ($1.kind == .agent ? 0 : 1, $1.name) }
    }
}
