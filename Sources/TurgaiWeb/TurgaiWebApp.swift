import DistributedCluster
import Elementary
import EventSourcing
import Hail
import Hummingbird
import HummingbirdElementary
import NIOCore
import ServiceLifecycle
import TurgaiAccounts
import TurgaiAgents
import TurgaiPeople
import TurgaiPersistence
import TurgaiSpaces

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

public struct TurgaiWebConfiguration: Sendable {
    public let storage: TurgaiStorageConfiguration?
    public let complete: Bool

    public var isReady: Bool {
        complete && storage != nil
    }

    public static func load(directory: URL) throws -> Self {
        let stateURL = directory.appendingPathComponent("setup.json")
        // No file is a setup not started; one that's there and doesn't read is said.
        let state =
            FileManager.default.fileExists(atPath: stateURL.path)
            ? try JSONDecoder().decode(TurgaiSetupStore.State.self, from: Data(contentsOf: stateURL))
            : TurgaiSetupStore.State()
        return Self(storage: state.storage, complete: state.complete)
    }

    private init(storage: TurgaiStorageConfiguration?, complete: Bool) {
        self.storage = storage
        self.complete = complete
    }
}

/// The configured localhost dashboard and application UI: built once Turgai's cluster runs, on it.
public struct TurgaiMainWebApp: Sendable {
    static let sessionCookieName = "turgai_auth"
    static let bootstrapChallengeCookieName = "turgai_bootstrap"

    let directory: URL
    let auth: TurgaiAuth
    let setup: TurgaiSetupStore
    let agentCredentials: AgentCredentialStore
    let requestLimits: RequestLimitStore
    let channelSecrets: ChannelSecretStore
    let system: ClusterSystem
    /// Who's the same human as whom.
    let linking: PersonLinking
    let apiConfiguration: APIConfiguration

    public init(
        auth: TurgaiAuth,
        directory: URL,
        agentCredentials: AgentCredentialStore,
        requestLimits: RequestLimitStore,
        channelSecrets: ChannelSecretStore,
        setup: TurgaiSetupStore,
        system: ClusterSystem,
        linking: PersonLinking,
        apiConfiguration: APIConfiguration = .init()
    ) throws {
        self.directory = directory
        self.auth = auth
        self.setup = setup
        self.agentCredentials = agentCredentials
        self.requestLimits = requestLimits
        self.channelSecrets = channelSecrets
        self.system = system
        self.linking = linking
        self.apiConfiguration = apiConfiguration
    }
}
