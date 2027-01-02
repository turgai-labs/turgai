import AttributedCalls
import DiscoverableActors
import DistributedCluster
import EventSourcing
import Foundation
import Hail
import ScopedEffect
import Testing
import TurgaiCalls
import TurgaiConversations
import TurgaiPeople
import VirtualActors

@testable import TurgaiObjects
@testable import TurgaiSpaces

/// What's asked of a space works the same when its actors run on different nodes: a page on
/// another node than its space and its requests. Whom a request is for and what it goes through
/// cross with the call; what's asked comes back at once; and whoever's work stopped is told across
/// nodes, however long the answer took, with no call held open meanwhile.
@Suite(.serialized)
struct RequestsAcrossNodesTests {
    private let family = SpaceID()
    private var ann: CallScope { CallScope.member(UserID.ann, in: family) }

    private static let forecast = "https://example.com/forecast?city=Berlin"

    /// Which node something ran on, and what it was: told as it happens.
    private struct Ran: Sendable, Equatable {
        let node: String
        let what: String
    }

    /// A web whose gets the space decides, and a tool that only says where it runs: each says
    /// which node it ran on.
    private func tools(telling ran: AsyncStream<Ran>.Continuation) -> ToolsAPI {
        let nothing = JSONValue.object(["bytes": .string(""), "heard": .string("")])
        return ToolsAPI(tools: [
            ToolsAPI.Tool(
                name: "Web", description: "Gets what's at a URL.",
                functions: [
                    ToolsAPI.Function(
                        name: "get", description: "Gets what's at a URL.", input: Words.jsonSchema,
                        output: Echoed.jsonSchema
                    ) { input, node in
                        let words = try JSONDecoder().decode(Words.self, from: try JSONEncoder().encode(input))
                        let effect = try Http().send(
                            HttpRequest(method: .get, url: words.text, headers: nil, body: nil))
                        return try await withEffect(
                        effect, authority: TurgaiAuthority(deciding: .bySpace(node)), called: Http.SendTool.command
                    ) { token in
                            // As the real one runs: its request is decided again as it's sent.
                            try await token.withChild(effect.request) { _ in
                                ran.yield(Ran(node: node.name, what: words.text))
                                return nothing
                            }
                        }
                    }
                ]),
            ToolsAPI.Tool(
                name: "Where", description: "Says where it runs.",
                functions: [
                    ToolsAPI.Function(
                        name: "am", description: "Says where it runs.", input: Words.jsonSchema,
                        output: Echoed.jsonSchema
                    ) { input, node in
                        let words = try JSONDecoder().decode(Words.self, from: try JSONEncoder().encode(input))
                        ran.yield(Ran(node: node.name, what: words.text))
                        return nothing
                    }
                ]),
        ])
    }

    private static func code(_ type: String) -> String {
        """
        actor \(type) {
            func whereAmI() async throws -> Int {
                _ = try await Tools.Where.am(Words(text: "\(type)"))
                return 1
            }

            func read(url: String) async throws -> Int {
                _ = try await Tools.Web.get(Words(text: url))
                return 1
            }

            func watch(url: String) {
                Task { _ = try await Tools.Web.get(Words(text: url)) }
            }
        }
        """
    }

    /// Two nodes that both run the space's actors. The space, its requests and its list of objects
    /// start on `first`, alone; then `second` joins, and pages are made until one runs there. The
    /// body gets both nodes, the space, and that page.
    private func pageOnAnotherNode(
        telling ran: AsyncStream<Ran>.Continuation, heard: AsyncStream<Ran>,
        _ body: (_ first: ClusterSystem, _ second: ClusterSystem, Space, DynamicObject) async throws -> Void
    ) async throws {
        let api = tools(telling: ran)
        let uses = Uses(interface: Uses.interface(of: [], tools: api.tools), objects: [:], lasting: [])
        let (ann, family) = (self.ann, self.family)
        let store = MemoryEventStore()
        let installing: @Sendable (inout ClusterSystemSettings) -> Void = {
            $0.plugins.install(plugin: ToolsAPIPlugin(api))
        }
        try await withClusterSystem(
            "first", store: store, hostsVirtualActors: true, people: [ann], installing: installing
        ) { first in
            // Running here before there's anywhere else to run.
            let space = try await Space.identified(by: family, on: first)
            #expect(try await space.waiting().isEmpty)
            let objects = try await DynamicObjects.of(family.address, on: first)
            _ = try await CallChain.asking(ann, in: nil) { try await objects.held() }
            try await withClusterSystem(
                "second", store: store, joining: first, hostsVirtualActors: true, people: [], installing: installing
            ) { second in
                var found: DynamicObject?
                var said = heard.makeAsyncIterator()
                for index in 0..<16 where found == nil {
                    let name = "Page\(index)"
                    let page = try await CallChain.asking(ann, in: nil) {
                        let id = try await objects.create(
                            name: name, spec: .new(try Script(code: Self.code(name), type: name, uses: uses)))
                        let page = try await objects.held(id)
                        _ = try await page.respond("whereAmI", arguments: [:])
                        return page
                    }
                    if await said.next()?.node == "second" { found = page }
                }
                let page = try #require(found, "none of sixteen pages ran on the second node")
                try await body(first, second, space, page)
            }
        }
    }

    /// Reading through a page on another node than the space: asked at once, for her, through that
    /// page; allowed for good on the space's node, it runs on the page's.
    @Test(.timeLimit(.minutes(2)))
    func aPageOnAnotherNodeAsksAndRunsOnceAllowed() async throws {
        let (heard, ran) = AsyncStream.makeStream(of: Ran.self)
        try await pageOnAnotherNode(telling: ran, heard: heard) { first, _, space, page in
            let ann = self.ann
            let started = ContinuousClock.now
            let asked: Request.ID
            do {
                _ = try await CallChain.asking(ann, in: nil) {
                    try await page.respond("read", arguments: ["url": .string(Self.forecast)])
                }
                Issue.record("what no rule decides ran")
                return
            } catch let error as EffectAsked {
                asked = try #require(Request.ID(asked: error.question))
            }
            // At once: nothing waited for an answer.
            #expect(ContinuousClock.now - started < .seconds(3))
            let waiting = try await space.waiting()
            #expect(waiting.map(\.id) == [asked])
            #expect(waiting.first?.by == .person(UserID.ann.actor))
            #expect(waiting.first?.through == .object(try #require(page.id.virtualActorID?.spaceActor)))

            try await space.answer(asked, .always, by: .tester)
            _ = try await CallChain.asking(ann, in: nil) {
                try await page.respond("read", arguments: ["url": .string(Self.forecast)])
            }
            var said = heard.makeAsyncIterator()
            #expect(await said.next() == Ran(node: "second", what: Self.forecast))
            _ = first
        }
    }

    /// A page's own task on another node than the space waits there for the answer, with no call
    /// held open: answered after longer than a call between nodes may take, it's told across
    /// nodes, and goes on where it runs.
    @Test(.timeLimit(.minutes(2)))
    func aPagesOwnWorkOnAnotherNodeIsToldHoweverLongTheAnswerTook() async throws {
        let (heard, ran) = AsyncStream.makeStream(of: Ran.self)
        try await pageOnAnotherNode(telling: ran, heard: heard) { first, _, space, page in
            let ann = self.ann
            // The tester follows what's asked of the space, and is told as the page asks.
            let (asked, asking) = AsyncStream.makeStream(of: UserChange.self)
            let tester = try await User.identified(by: .tester, on: first)
            let connection = UserConnection(actorSystem: first) { asking.yield($0) }
            _ = try await tester.follow(.space(family.address, .requests), from: connection)
            try await space.join(.requests, by: .tester)

            _ = try await CallChain.asking(ann, in: nil) {
                try await page.respond("watch", arguments: ["url": .string(Self.forecast)])
            }
            var changes = asked.makeAsyncIterator()
            _ = await changes.next()
            let waiting = try await space.waiting()
            let itself = try #require(page.id.virtualActorID?.spaceActor)
            #expect(waiting.map(\.by) == [.actor(itself)])
            #expect(waiting.map(\.stopped) == [itself])

            // Longer than a call between nodes may take: nothing was holding one.
            try await Task.sleep(for: .seconds(7))
            try await space.answer(try #require(waiting.first).id, .once, by: .tester)
            var said = heard.makeAsyncIterator()
            #expect(await said.next() == Ran(node: "second", what: Self.forecast))
            try await tester.disconnect(connection)
        }
    }
}
