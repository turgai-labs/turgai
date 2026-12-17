import AttributedCalls
import DiscoverableActors
import DistributedCluster
import Foundation
import Hail
import TurgaiAgents
import TurgaiCalls
import TurgaiObjects
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#endif

// A profile's agent, as an object: it describes itself as `@Discoverable` would describe its own
// `respond(_:)` answering in text, `func respond(_ request: String) async throws -> String`, its
// schemas from those types. The agents
// Turgai lists are the ones asked as objects: one per profile, shared as made objects are, with a
// history of its own.
extension Agent: @retroactive DiscoverableActor {
    private static let objectType = "Agent"

    public distributed func describe() -> ObjectDescription {
        Self.describe()
    }

    /// What every agent is and takes, the same on every node running this code: whoever knows an
    /// object is an agent reads it here, and doesn't start the agent to ask.
    static func describe() -> ObjectDescription {
        let respond = "Ask the agent, and wait for its answer."
        return ObjectDescription(
            type: Agent.objectType,
            description: "An agent: ask it something, and it answers.",
            properties: [:],
            actions: [
                "respond": ObjectAction(
                    description: respond,
                    input: _DiscoverySupport.schema(
                        description: respond,
                        parameters: [
                            Discovery.parameter(
                                "request", description: "What you ask, in words.",
                                type: _DiscoverySupport.described(String.self))
                        ]),
                    output: Discovery.schema(for: _DiscoverySupport.described(String.self)),
                    safe: false,
                    idempotent: false,
                    effects: [.async, .throws])
            ],
            events: [:])
    }

    @discardableResult
    public distributed func invoke(
        _ action: String, arguments: DiscoverableActors.JSONValue, through type: String?
    ) async throws -> DiscoverableActors.JSONValue {
        // Sent through a protocol, `any …`, it's for any actor taking the action.
        if let type, !type.hasPrefix("any "), type != Self.objectType {
            throw DiscoveryError.notA(type, isA: Self.objectType)
        }
        switch action {
        case "respond":
            try _DiscoverySupport.validate(arguments, allowedKeys: ["request"])
            let request = try _DiscoverySupport.argument(
                String.self, "request", in: arguments, actorSystem: actorSystem)
            // A call that came from its own answer: it can't answer it until it has answered. The
            // call says the actors it came through; the last is this one, reached now.
            if let own = id.virtualActorID, Call.path.dropLast().contains(own) {
                throw AgentAskError.askedByItself(agentID.role)
            }
            do {
                let answer: String = try await respond(to: request)
                return try _DiscoverySupport.json(answer)
            } catch AgentRuntimeError.busy(let busy) {
                throw AgentAskError.busy(agentID.role, busy)
            }
        default:
            throw DiscoveryError.unknownAction(action)
        }
    }

    public distributed func read(property name: String) throws -> DiscoverableActors.JSONValue {
        throw DiscoveryError.unknownProperty(name)
    }

    public distributed func _subscribe(
        _ subscriber: _SubscriberID, to event: String, sendingTo receiver: ActorReference, demand: Int
    ) async throws {
        throw DiscoveryError.unknownEvent(event)
    }

    public distributed func _request(_ demand: Int, for subscriber: _SubscriberID) async throws {}

    public distributed func _unsubscribe(_ subscriber: _SubscriberID) async throws {}
}

/// Every agent is read by everyone and written by no one, until agents have makers: every call to
/// one is on someone's behalf.
extension Agent: AccessControlled {
    public distributed func access(for chain: CallChain) -> Access { .readByEveryone }
}

/// Why an agent asked as an object didn't answer.
public enum AgentAskError: Error, Sendable, Equatable, Codable, CustomStringConvertible {
    /// It was busy, with what it was doing: it does one thing at a time.
    case busy(Role, AgentStatus.Busy)
    /// The call came from its own answer: the agent asked is the one asking.
    case askedByItself(Role)

    public var description: String {
        switch self {
        case .busy(let role, .responding): "The \(role.rawValue) agent is busy answering."
        case .busy(let role, .compacting): "The \(role.rawValue) agent is busy compacting its history."
        case .askedByItself(let role): "The \(role.rawValue) agent is you: this call came from your own answer."
        }
    }
}

extension Agent {
    /// What Hail calls the bot `role` of `space`, asked as an object there: its own history, no
    /// conversation to reply in. The context ends with its role, as an object's id ends with its
    /// name.
    static func asked(_ role: Role, in space: SpaceID) -> AgentID {
        AgentID(role: role, contextID: AgentContextID("asked/\(space.rawValue.uuidString)/\(role.rawValue)"))
    }

    /// The space and role of the bot `agentID` is, asked as an object: none for another agent.
    public static func asked(_ agentID: AgentID) -> (space: SpaceID, role: Role)? {
        let parts = agentID.contextID.rawValue.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "asked", let space = UUID(uuidString: String(parts[1])), !parts[2].isEmpty
        else { return nil }
        return (SpaceID(rawValue: space), Role(String(parts[2])))
    }

    /// The bot `role` of `space`, asked as an object there, wherever and whenever it runs.
    public static func asked(_ role: Role, in space: SpaceID, on system: ClusterSystem) async throws -> Agent {
        // By its one id, where it is among its space's actors: the same that its agent id names.
        try await system.virtualActors.getActor(identifiedBy: AgentPlace.asked(role, in: space.address).id)
    }

    /// The id the bot `role` of `space` is known by, as an object and in call chains: one of its
    /// space's own, `/space/S/bot/B`.
    public static func objectID(of role: Role, in space: SpaceID) -> ObjectID {
        .virtual(.owned(by: space.address, "bot", role.rawValue))
    }

    /// The agents of `roles`, bots of `space`, asked as objects there, as their objects are listed:
    /// each checked in where made objects are, where code finds it by its name, and described as
    /// every agent is. None starts until it's asked.
    public static func offered(_ roles: [Role], in space: SpaceID, on system: ClusterSystem) async throws
        -> [ObjectEntry]
    {
        try await offered(roles.map { ($0, nil) }, in: space, on: system)
    }

    /// `bots` of `space`, as objects there: each listed with what it's called, so one is told from
    /// another.
    public static func offered(_ bots: [Bot], in space: SpaceID, on system: ClusterSystem) async throws
        -> [ObjectEntry]
    {
        try await offered(bots.map { (Role($0.id.role), $0.name.rawValue) }, in: space, on: system)
    }

    private static func offered(_ agents: [(role: Role, name: String?)], in space: SpaceID, on system: ClusterSystem)
        async throws -> [ObjectEntry]
    {
        var entries: [ObjectEntry] = []
        let description = describe()
        for (role, name) in agents {
            let agent = try await asked(role, in: space, on: system)
            let object = try DiscoverableObject.resolve(id: agent.id, using: system)
            await system.receptionist.checkIn(object, with: .virtualObjects(in: space.address))
            entries.append(
                ObjectEntry(
                    id: objectID(of: role, in: space), object: object, type: objectType,
                    description: name ?? description.description,
                    actions: description.actions.map { ObjectCatalog.signature($0.key, input: $0.value.input) }
                        .sorted(), events: description.events.keys.sorted(), conforms: description.conforms))
        }
        return entries
    }
}
