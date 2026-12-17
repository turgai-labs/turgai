import AnyLanguageModel
import DiscoverableActors
import DistributedCluster
import Foundation
import Hail
import Testing

@testable import TurgaiObjects
@testable import TurgaiPeople
@testable import TurgaiSpaces

/// Making an object offers the root's tools again, with it among the objects they choose from, in
/// the result of making it: the turn that made it can change it, share it and remove it.
@Suite(.asAPerson)
struct OfferedAfterMakingTests {
    @Test(.timeLimit(.minutes(1)))
    func makingAnObjectOffersItAtTheRoot() async throws {
        let store = MemoryEventStore()
        try await withClusterSystem("offered", store: store, hostsVirtualActors: true) { node in
            let objects = try await DynamicObjects.of(AsAPerson.person.space, on: node)
            _ = try await objects.create(
                name: "Tea", spec: .new(try Script(code: "actor Tea {\n    var cups = 0\n}", type: "Tea")))
            let session = ObjectSession(
                in: try SpaceID(AsAPerson.person.space),
                objects: try await DynamicObjects.of(AsAPerson.person.space, on: node), actorSystem: node)
            let offered = try await ObjectTools(session: session).offered()
            #expect(try Self.choices(of: "edit_object", in: offered) == ["tea"])

            let made = try await withEffect(
                MakeObjectEffect(session: session, objectName: "Coffee", task: "Counts cups of coffee."),
                authority: TurgaiAuthority()
            ) { try await MakeObjectEffect.run(in: $0) }
            for tool in ["edit_object", "share_object", "remove_object"] {
                #expect(try Self.choices(of: tool, in: made.offered) == ["coffee", "tea"], "\(tool)")
            }
            #expect(!made.offered.map(\.name).contains("use_object"))
        }
    }

    /// An object's action isn't among the tools a turn starts with, and is called by its name all
    /// the same: its object's page opens, and it's called there. A name no object has is no tool.
    @Test(.timeLimit(.minutes(1)))
    func anObjectsActionIsCalledByNameWithoutBeingShown() async throws {
        let store = MemoryEventStore()
        try await withClusterSystem("by-name", store: store, hostsVirtualActors: true) { node in
            let objects = try await DynamicObjects.of(AsAPerson.person.space, on: node)
            _ = try await objects.create(
                name: "Tea",
                spec: .new(
                    try Script(
                        code: "actor Tea {\n    var cups = 0\n\n    func addCup() {\n        cups += 1\n    }\n}",
                        type: "Tea")))
            let session = ObjectSession(
                in: try SpaceID(AsAPerson.person.space),
                objects: try await DynamicObjects.of(AsAPerson.person.space, on: node), actorSystem: node)
            // What it's called is what its object's page calls it.
            let page = try await session.open(ToolPageAddress(rawValue: "tea"))
            let action = try #require(page.links.map(\.name).first { $0.hasPrefix("tea_") }, "it links \(page.links.map(\.name))")
            #expect(await session.page(linking: action) == ToolPageAddress(rawValue: "tea"))
            #expect(await session.page(linking: "object_tea") == ToolPageAddress(rawValue: "objects"))
            #expect(await session.page(linking: "coffee_pour") == nil)

            var turn = AgentSession(authority: TurgaiAuthority())
            turn.offer(TurnTools(tools: try await ObjectTools(session: session).offered(), pages: session))
            #expect(!turn.schemas().map(\.name).contains(action))
            let called = try await turn.execute(
                ToolCall(id: "1", name: action, arguments: GeneratedContent(properties: [:])))
            #expect(called.result.failureKind == nil, "it answered \(called.result.output.textRepresentation)")
            // Its page is open: what its object does is shown from now on.
            #expect(turn.schemas().map(\.name).contains(action))
            let missing = try await turn.execute(
                ToolCall(id: "2", name: "coffee_pour", arguments: GeneratedContent(properties: [:])))
            #expect(missing.result.failureKind != nil)
        }
    }

    /// Making an object lands on its code page: its code now, what its code can use by name, and
    /// tools to show one of those in full and to save code. Code that's wrong isn't saved, and
    /// what's wrong comes back; code that's right is saved, and runs.
    @Test(.timeLimit(.minutes(1)))
    func makingAnObjectOpensItsCodePage() async throws {
        let store = MemoryEventStore()
        try await withClusterSystem("code-page", store: store, hostsVirtualActors: true) { node in
            let objects = try await DynamicObjects.of(AsAPerson.person.space, on: node)
            _ = try await objects.create(
                name: "Tea", spec: .new(try Script(code: "actor Tea {\n    var cups = 0\n}", type: "Tea")))
            let session = ObjectSession(
                in: try SpaceID(AsAPerson.person.space),
                objects: try await DynamicObjects.of(AsAPerson.person.space, on: node), actorSystem: node)
            _ = try await withEffect(
                MakeObjectEffect(session: session, objectName: "Coffee", task: "Counts cups of coffee."),
                authority: TurgaiAuthority()
            ) { try await MakeObjectEffect.run(in: $0) }

            let page = try await session.open(ToolPageAddress(rawValue: "code:coffee"))
            let text = page.output.textRepresentation
            #expect(text.contains("actor Coffee {}"))
            #expect(text.contains("- `Tea`"))
            #expect(page.links.map(\.name) == ["explain_declaration", "save_code"])

            let explain = try #require(
                page.links.first { $0.name == "explain_declaration" } as? ExplainDeclarationTool)
            let tea = try await explain.runOutput(
                input: GeneratedContent(properties: ["declaration": "Tea"]), authority: TurgaiAuthority())
            #expect(tea.result.textRepresentation.contains("Tea(id:"))

            let save = try #require(page.links.first { $0.name == "save_code" } as? SaveCodeTool)
            await #expect(throws: ObjectToolError.self) {
                _ = try await save.runOutput(
                    input: SaveCodeTool.Input(code: "actor Coffee {\n    var cups = nothing\n}"),
                    authority: TurgaiAuthority())
            }
            #expect(
                try await session.open(ToolPageAddress(rawValue: "code:coffee")).output.textRepresentation.contains(
                    "actor Coffee {}"))
            let saved = try await save.runOutput(
                input: SaveCodeTool.Input(code: "actor Coffee {\n    var cups = 0\n}"), authority: TurgaiAuthority())
            #expect(saved.result.textRepresentation.hasPrefix("Saved coffee"))
        }
    }

    /// The objects the tool `name` among `tools` chooses from, as its schema offers them.
    private static func choices(of name: String, in tools: [any HailCore.Tool]) throws -> [String] {
        guard let tool = tools.first(where: { $0.name == name }) else { return [] }
        typealias Value = DiscoverableActors.JSONValue
        var schema = try JSONDecoder().decode(Value.self, from: try JSONEncoder().encode(tool.schema.parameters))
        // Written as a reference to its one definition.
        if case .string(let reference)? = schema["$ref"],
            let defined = schema["$defs"]?[String(reference.dropFirst("#/$defs/".count))]
        {
            schema = defined
        }
        let object: Value? = schema["properties"]?["object"]
        if let listed: [Value] = object?["enum"]?.arrayValue {
            return listed.compactMap { (value: Value) -> String? in value.stringValue }.sorted()
        }
        let options: [Value] = object?["anyOf"]?.arrayValue ?? []
        return options.compactMap { (option: Value) -> String? in option["const"]?.stringValue }.sorted()
    }
}
