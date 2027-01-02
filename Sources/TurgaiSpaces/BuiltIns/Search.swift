import DiscoverableActors
import DistributedCluster
import Hail
import TurgaiCalls
import TurgaiObjects
import VirtualActors

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Searches the web and reads pages.
@Discoverable
@VirtualActor
public distributed actor Search {
    // The one of a space's objects that reaches any site, through the search its node is configured
    // with. Whoever may use it searches through it; what a space never allows someone at a site, it
    // doesn't read for them.
    public typealias ActorSystem = ClusterSystem

    /// As much of a result, or of a page, as is given: the rest is left out.
    static let maximumResults = 5
    static let maximumSnippet = 2_000
    static let maximumPage = 12_000

    public static func actorID(for space: SpaceAddress) -> VirtualActorID {
        .owned(by: space, "builtin", "search")
    }

    /// `space`'s search, wherever and whenever it runs.
    public static func of(_ space: SpaceID, on actorSystem: ClusterSystem) async throws -> Search {
        try await actorSystem.virtualActors.getActor(identifiedBy: actorID(for: space.address))
    }

    /// The rules every space has for it: through it, the web is searched, and any site is sent
    /// to. They're what it is, so no one is asked; a rule that never allows someone a site still
    /// counts before them.
    static func rules(in space: SpaceAddress) -> [Rule] {
        guard let itself = actorID(for: space).spaceActor else { return [] }
        return [SearchWebEffect.asked, Http.SendTool.command].map {
            Rule(Grant($0), for: .everyone, through: .object(itself), allows: true)
        }
    }

    /// Its space's, as its id says: the space that owns it.
    public init(actorSystem: ActorSystem, id: VirtualActorID) async throws {
        self.actorSystem = actorSystem
        _ = try SpaceID(of: id)
    }

    /// It holds nothing: idle, it stops, and a call starts it again.
    public func shouldDeactivate() async -> Bool { true }

    /// Searches the web.
    /// - Parameter query: What to search for.
    @DiscoverableAction(safe: true, idempotent: true)
    public distributed func web(query: String) async throws -> WebSearchFound {
        let effect = try SearchWebEffect(query: query, backend: try backend())
        let found = try await withEffect(effect, authority: await authority()) { token in
            try await SearchWebEffect.run(in: token)
        }
        return WebSearchFound(
            query: found.query,
            results: found.results.prefix(Self.maximumResults).map {
                WebSearchResult(title: $0.title, url: $0.url, snippet: String($0.snippet.prefix(Self.maximumSnippet)))
            })
    }

    /// Reads a page of the web: its title and what it says, as text.
    /// - Parameter url: The page's http(s) URL, as a search result gives it.
    @DiscoverableAction(safe: true, idempotent: true)
    public distributed func page(url: String) async throws -> WebPage {
        let effect = try WebReadEffect(url: url, backend: try backend())
        // Asked for as a request sent to where the page is, as the HTTP tool's is.
        let page = try await withEffect(effect, authority: await authority(), called: Http.SendTool.command) { token in
            try await WebReadEffect.run(in: token)
        }
        return WebPage(url: page.url, title: page.title, text: String(page.text.prefix(Self.maximumPage)))
    }

    private func backend() throws -> WebSearchBackend {
        guard let backend = actorSystem.searchBackend else { throw SearchError.notConfigured }
        return backend
    }

    /// What decides every effect on the node it runs on, on behalf of whoever the call is for.
    private func authority() async -> any Authority {
        await actorSystem.agentRuntime.authority(actorSystem)
    }
}

/// Read by everyone and written by no one, as any built-in object.
extension Search: AccessControlled {
    /// Everyone in its space may use it, and no one from another.
    public distributed func access(for chain: CallChain) -> Access {
        .readByEveryone
    }
}

/// Gives a node the search its ``Search`` objects go through.
public struct SearchPlugin: Plugin {
    static let pluginKey: Key = "$turgaiSearch"

    public let backend: WebSearchBackend

    public init(_ backend: WebSearchBackend) {
        self.backend = backend
    }

    public var key: Key { Self.pluginKey }

    public func start(_ system: ClusterSystem) async throws {}

    public func stop(_ system: ClusterSystem) async {}
}

extension ClusterSystem {
    /// What this node searches the web through: none when it's configured with none.
    public var searchBackend: WebSearchBackend? {
        settings.plugins[SearchPlugin.pluginKey]?.backend
    }
}
