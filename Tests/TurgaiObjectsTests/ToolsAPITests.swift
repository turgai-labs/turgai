import DiscoverableActors
import DistributedCluster
import EventSourcing
import Foundation
import ScopedEffect
import Testing
import TurgaiCalls
import TurgaiConversations
import TurgaiPeople
import TurgaiSpaces

@testable import TurgaiObjects

/// What an echo is given.
@Describable
struct Words: Codable {
    var text: String
}

/// What an echo gives back: the words' bytes, and whom it echoed for.
@Describable
struct Echoed: Codable {
    var bytes: Data
    var heard: String
}

/// Object code calls the node's tools as its Swift says: run on the node, on behalf of whoever the
/// call is for, with the values their types are.
@Suite(.serialized)
struct ToolsAPITests {
    private let family = SpaceID()
    private var ann: CallScope { CallScope.member(UserID.ann, in: family) }

    /// A tool that gives back the bytes of what it's given, and whom it was called for.
    private let echo = ToolsAPI(tools: [
        ToolsAPI.Tool(
            name: "Echo", description: "Gives back what it's given.",
            functions: [
                ToolsAPI.Function(
                    name: "say", description: "Gives back the words' bytes.", input: Words.jsonSchema,
                    output: Echoed.jsonSchema
                ) { input, _ in
                    // It runs in the chain of the call its code is handling.
                    let words = try JSONDecoder().decode(Words.self, from: try JSONEncoder().encode(input))
                    let heard = CallChain.current?.scope.person?.name ?? "no one"
                    let echoed = Echoed(bytes: Data(words.text.utf8), heard: heard)
                    return try JSONDecoder().decode(JSONValue.self, from: try JSONEncoder().encode(echoed))
                }
            ])
    ])

    private let parrot = """
        actor Parrot {
            func repeatBack(text: String) async throws -> String {
                let echoed = try await Tools.Echo.say(Words(text: text))
                return "\\(echoed.bytes.count) bytes, for \\(echoed.heard)"
            }
        }
        """

    @Test(.timeLimit(.minutes(1)))
    func codeCallsANodesToolForWhoeverTheCallIsFor() async throws {
        let api = echo
        let uses = Uses(interface: Uses.interface(of: [], tools: api.tools), objects: [:], lasting: [])
        try await withClusterSystem(
            "tools", store: MemoryEventStore(), hostsVirtualActors: true, people: [ann],
            installing: { $0.plugins.install(plugin: ToolsAPIPlugin(api)) }
        ) { node in
            let objects = try await DynamicObjects.of(family.address, on: node)
            let ann = self.ann
            try await CallChain.asking(ann, in: nil) {
                let id = try await objects.create(
                    name: "Parrot", spec: .new(try Script(code: parrot, type: "Parrot", uses: uses)))
                let reply = try await objects.held(id).respond("repeatBack", arguments: ["text": "héllo"]).reply
                #expect(reply == .string("6 bytes, for \(UserID.ann.key)"))
            }
        }
    }

    /// A web the scope doesn't allow: each get is decided by its space, as the node's authority
    /// decides it, and refused, saying exactly what was refused.
    private let refusing = ToolsAPI(tools: [
        ToolsAPI.Tool(
            name: "Web", description: "Gets what's at a URL.",
            functions: [
                ToolsAPI.Function(
                    name: "get", description: "Gets what's at a URL.", input: Words.jsonSchema,
                    output: Echoed.jsonSchema
                ) { _, node in
                    let effect = try Http().send(
                        HttpRequest(method: .get, url: "https://example.com/forecast", headers: nil, body: nil))
                    return try await withEffect(
                        effect, authority: TurgaiAuthority(deciding: .bySpace(node)), called: Http.SendTool.command
                    ) { token in
                        // As the real one runs: its request is decided again as it's sent.
                        try await token.withChild(effect.request) { _ in JSONValue.null }
                    }
                }
            ])
    ])

    private static let forecast = Actions.http("https://example.com/forecast")

    private func reader(_ api: ToolsAPI, _ body: (ClusterSystem, DynamicObject) async throws -> Void) async throws {
        let uses = Uses(interface: Uses.interface(of: [], tools: api.tools), objects: [:], lasting: [])
        let code = """
            actor Reader {
                func read() async throws -> Int {
                    _ = try await Tools.Web.get(Words(text: "forecast"))
                    return 1
                }

                func watch() {
                    Task { _ = try await Tools.Web.get(Words(text: "forecast")) }
                }
            }
            """
        try await withClusterSystem(
            "tools", store: MemoryEventStore(), hostsVirtualActors: true, people: [ann],
            installing: { $0.plugins.install(plugin: ToolsAPIPlugin(api)) }
        ) { node in
            let objects = try await DynamicObjects.of(family.address, on: node)
            let id = try await CallChain.asking(ann, in: nil) {
                try await objects.create(name: "Reader", spec: .new(try Script(code: code, type: "Reader", uses: uses)))
            }
            let reader = try await CallChain.asking(ann, in: nil) { try await objects.held(id) }
            try await body(node, reader)
        }
    }

    /// What its code asks for on someone's behalf, which no rule decides, comes back to its caller
    /// at once as asked of whoever decides, with the request that waits: nothing waits here, and
    /// the code isn't failing for it.
    @Test(.timeLimit(.minutes(1)))
    func whatsAskedComesBackAtOnceAndIsntTheCodeFailing() async throws {
        try await reader(refusing) { _, reader in
            let ann = self.ann
            do {
                _ = try await CallChain.asking(ann, in: nil) {
                    try await reader.respond("read", arguments: [:])
                }
                Issue.record("a get no rule decides read anyway")
            } catch let asked as EffectAsked {
                #expect(asked.question.words.contains("\(Self.forecast)") && Request.ID(asked: asked.question) != nil)
            }
            #expect(
                try await CallChain.asking(ann, in: nil) { try await reader.health } == .working)
        }
    }

    /// An object's own task is the object's: what it needed, it asks its space for, as itself, not
    /// as whoever made it.
    @Test(.timeLimit(.minutes(1)))
    func anObjectsOwnTaskAsksItsSpaceAsItself() async throws {
        try await reader(refusing) { node, reader in
            let ann = self.ann
            _ = try await CallChain.asking(ann, in: nil) {
                try await reader.respond("watch", arguments: [:])
            }
            let group = try await Space.identified(by: family, on: node)
            var waiting: [Request.Asked] = []
            for _ in 0..<100 where waiting.isEmpty {
                waiting = try await group.waiting()
                if waiting.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
            }
            #expect(waiting.map(\.actions) == [[Self.forecast]])
            let itself = try Party(DynamicObject.actorID(for: ObjectIdentity(rawValue: "reader"), in: family.address))
            #expect(waiting.map(\.by) == [itself])
        }
    }

    /// Where each call to a tool happened, as its chain said.
    private actor Places {
        private(set) var seen: [String] = []
        func add(_ place: String) { seen.append(place) }
    }

    private static let chatC = ConversationID(
        channel: ChannelID("test"), externalAddress: ExternalConversationAddress("c"))
    private static let chatD = ConversationID(
        channel: ChannelID("test"), externalAddress: ExternalConversationAddress("d"))

    /// A call happens where whoever called it is; what an object does itself happens where it
    /// was made.
    @Test(.timeLimit(.minutes(1)))
    func aCallHappensWhereItsCallerIsAndAnObjectsOwnTaskWhereItWasMade() async throws {
        let places = Places()
        let here = ToolsAPI(tools: [
            ToolsAPI.Tool(
                name: "Here", description: "Where it happens.",
                functions: [
                    ToolsAPI.Function(
                        name: "now", description: "Where it happens.", input: Words.jsonSchema,
                        output: Echoed.jsonSchema
                    ) { _, _ in
                        let place = CallChain.current?.place?.name ?? "nowhere"
                        await places.add(place)
                        let echoed = Echoed(bytes: Data(), heard: place)
                        return try JSONDecoder().decode(JSONValue.self, from: try JSONEncoder().encode(echoed))
                    }
                ])
        ])
        let uses = Uses(interface: Uses.interface(of: [], tools: here.tools), objects: [:], lasting: [])
        let code = """
            actor Watcher {
                func here() async throws -> String {
                    try await Tools.Here.now(Words(text: "")).heard
                }

                func watch() {
                    Task { _ = try await Tools.Here.now(Words(text: "")) }
                }
            }
            """
        try await withClusterSystem(
            "tools", store: MemoryEventStore(), hostsVirtualActors: true, people: [ann],
            installing: { $0.plugins.install(plugin: ToolsAPIPlugin(here)) }
        ) { node in
            let objects = try await DynamicObjects.of(family.address, on: node)
            let ann = self.ann
            // Made in chat C.
            let id = try await CallChain.asking(ann, in: Self.chatC.address(in: ann.space)) {
                try await objects.create(
                    name: "Watcher", spec: .new(try Script(code: code, type: "Watcher", uses: uses)))
            }
            let watcher = try await CallChain.asking(ann, in: Self.chatC.address(in: ann.space)) {
                try await objects.held(id)
            }
            // Called from chat D: the call happens in D.
            let reply = try await CallChain.asking(ann, in: Self.chatD.address(in: ann.space)) {
                try await watcher.respond("here", arguments: [:]).reply
            }
            #expect(reply == .string(Self.chatD.stableKey))
            // Its own task, started from D, happens where it was made: C.
            _ = try await CallChain.asking(ann, in: Self.chatD.address(in: ann.space)) {
                try await watcher.respond("watch", arguments: [:])
            }
            for _ in 0..<100 where await places.seen.count < 2 { try await Task.sleep(for: .milliseconds(50)) }
            #expect(await places.seen == [Self.chatD.stableKey, Self.chatC.stableKey])
        }
    }

    /// A function no tool has isn't Swift the code can be written with.
    @Test func aFunctionNoToolHasIsntCode() async throws {
        let uses = Uses(interface: Uses.interface(of: [], tools: echo.tools), objects: [:], lasting: [])
        let shouting = parrot.replacingOccurrences(of: "Tools.Echo.say", with: "Tools.Echo.shout")
        #expect(!(await ScriptInstance.problems(in: try Script(code: shouting, type: "Parrot", uses: uses))).isEmpty)
        #expect(await ScriptInstance.problems(in: try Script(code: parrot, type: "Parrot", uses: uses)).isEmpty)
    }
}
