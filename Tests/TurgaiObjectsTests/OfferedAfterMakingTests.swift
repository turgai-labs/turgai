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

            _ = try await withEffect(
                MakeObjectEffect(session: session, objectName: "Coffee", task: "Counts cups of coffee."),
                authority: TurgaiAuthority()
            ) { try await MakeObjectEffect.run(in: $0) }
            // Written, not made yet: nothing new to choose from.
            #expect(try await session.yourObjects().map(\.description) == ["tea"])
            let change = try await withEffect(
                WriteObjectCodeEffect(session: session, target: .unmade("coffee"), code: "actor Coffee {\n    var cups = 0\n}"),
                authority: TurgaiAuthority()
            ) { try await WriteObjectCodeEffect.run(in: $0) }
            let made = try await session.answer(change, under: [])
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
            #expect(await session.page(linking: "tea") == ToolPageAddress(rawValue: "objects"))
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

    /// Making an object lands on its code page: its code so far, what its code can use by name,
    /// and tools to show one of those in full and to write its code. Code that doesn't build makes
    /// nothing, says what's wrong, and is kept to change; once it builds, the object is made.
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
            let writing = try await CreateObjectTool(session: session).runOutput(
                input: CreateObjectTool.Input(name: "Coffee", description: "Counts cups of coffee."),
                authority: TurgaiAuthority())
            // What isn't done, as the turn's answer is held back for it.
            #expect(await session.unfinished() == ["coffee isn't made yet: it has no code. Open it with edit_object to write its code."])
            // Being written, it's changed as any object is.
            #expect(try Self.choices(of: "edit_object", in: writing.offered) == ["coffee", "tea"])

            let page = try await session.open(ToolPageAddress(rawValue: "code:coffee"))
            let text = page.output.textRepresentation
            #expect(text.contains("actor Coffee {}"))
            // The objects here, each by the type and id code reaches it by.
            #expect(text.contains("Objects here:\n- `Tea`, id \"tea\""), "\(text)")
            #expect(
                page.links.map(\.name) == [
                    "explain_declaration", "read_code", "write_code", "edit_code", "edit_object", "create_object",
                ])

            let explain = try #require(
                page.links.first { $0.name == "explain_declaration" } as? ExplainDeclarationTool)
            let tea = try await explain.runOutput(
                input: GeneratedContent(properties: ["declaration": "Tea"]), authority: TurgaiAuthority())
            #expect(tea.result.textRepresentation.contains("Tea(id:"))

            let write = try #require(page.links.first { $0.name == "write_code" } as? WriteCodeTool)
            let edit = try #require(page.links.first { $0.name == "edit_code" } as? EditCodeTool)
            // Code that doesn't build makes nothing, and is kept: what happened, not a failure.
            let notMade = try await write.runOutput(
                input: WriteCodeTool.Input(code: "actor Coffee {\n    var cups = nothing\n}"),
                authority: TurgaiAuthority())
            #expect(notMade.result.textRepresentation.hasPrefix("coffee isn't made yet: it doesn't build:"))
            #expect(try await session.yourObjects().map(\.description) == ["tea"])
            #expect(await session.unfinished() == ["coffee isn't made yet: its code doesn't build. Open it with edit_object to fix its code."])
            #expect(
                try await session.open(ToolPageAddress(rawValue: "code:coffee")).output.textRepresentation.contains(
                    "var cups = nothing"))
            // Not made yet, it's written whole again, as often as it takes.
            let again = try await write.runOutput(
                input: WriteCodeTool.Input(code: "actor Coffee {\n    var cups = nada\n}"), authority: TurgaiAuthority())
            #expect(again.result.textRepresentation.hasPrefix("coffee isn't made yet: it doesn't build:"))
            #expect(
                try await session.open(ToolPageAddress(rawValue: "code:coffee")).links.map(\.name).contains("write_code"))
            // A quote that isn't there shows the code as it is.
            let missing = await #expect(throws: CodeChangeRefused.self) {
                _ = try await edit.runOutput(
                    input: GeneratedContent(properties: ["old_string": "actor Coffee {}", "new_string": "x"]),
                    authority: TurgaiAuthority())
            }
            // As an editor shows it: the place most like what was quoted.
            #expect(String(describing: missing).contains("The closest:\nactor Coffee {"), "\(String(describing: missing))")
            // Made again by name, it's gone back to, with its code as it was written.
            _ = try await withEffect(
                MakeObjectEffect(session: session, objectName: "Coffee", task: "Counts cups of coffee."),
                authority: TurgaiAuthority()
            ) { try await MakeObjectEffect.run(in: $0) }
            #expect(
                try await session.open(ToolPageAddress(rawValue: "code:coffee")).output.textRepresentation.contains(
                    "var cups = nada"))
            // Changed so it builds, it's made.
            let made = try await edit.runOutput(
                input: GeneratedContent(properties: ["old_string": "var cups = nada", "new_string": "var cups = 0"]),
                authority: TurgaiAuthority())
            #expect(made.result.textRepresentation.hasPrefix("Made coffee"), "\(made.result.textRepresentation)")
            #expect(try await session.yourObjects().map(\.description) == ["coffee", "tea"])
            #expect(await session.unfinished().isEmpty)
            // Made, it's changed piece by piece: written whole again, it's refused.
            let rewritten = await #expect(throws: CodeChangeRefused.self) {
                _ = try await write.runOutput(
                    input: WriteCodeTool.Input(code: "actor Coffee {\n    var cups = 9\n}"), authority: TurgaiAuthority())
            }
            #expect(String(describing: rewritten).contains("coffee has code: edit_code changes it."))
            // The page's tools, from before it was made, change the object it now is.
            let saved = try await edit.runOutput(
                input: GeneratedContent(properties: ["old_string": "var cups = 0", "new_string": "var cups = 1"]),
                authority: TurgaiAuthority())
            #expect(saved.result.textRepresentation.hasPrefix("Saved coffee"), "\(saved.result.textRepresentation)")
            // With the place it changed, as it is now, and no more.
            #expect(saved.result.textRepresentation.contains("    var cups = 1"))
            if case .page = saved.next { Issue.record("It went to another page") }
            // A change that doesn't build is held, unsaved, until one does.
            let notSaved = try await edit.runOutput(
                input: GeneratedContent(properties: ["old_string": "var cups = 1", "new_string": "var cups = nothing"]),
                authority: TurgaiAuthority())
            #expect(notSaved.result.textRepresentation.hasPrefix("coffee isn't saved yet: it doesn't build:"))
            #expect(await session.unfinished() == ["coffee isn't saved yet: its change doesn't build. Open it with edit_object to fix it."])
            // Changed by someone else meanwhile, it isn't saved over: the change starts again from it.
            let coffee = try #require(try await objects.object(named: "coffee"))
            try await objects.update(coffee, source: try Script(code: "actor Coffee {\n    var cups = 7\n}", type: "Coffee"))
            let overwritten = await #expect(throws: CodeChangeRefused.self) {
                _ = try await edit.runOutput(
                    input: GeneratedContent(properties: ["old_string": "var cups = nothing", "new_string": "var cups = 2"]),
                    authority: TurgaiAuthority())
            }
            #expect(String(describing: overwritten).contains("coffee isn't saved: its code was changed since this change began"))
            #expect(await session.unfinished().isEmpty)
        }
    }

    /// Code pages nest as function calls do: changing or making another object from a code page
    /// opens its code page on top, and once its code is saved, or it's made, it goes back to the one
    /// below.
    @Test(.timeLimit(.minutes(1)))
    func codePagesNest() async throws {
        let store = MemoryEventStore()
        try await withClusterSystem("code-pages-nest", store: store, hostsVirtualActors: true) { node in
            let objects = try await DynamicObjects.of(AsAPerson.person.space, on: node)
            for name in ["Tea", "Coffee"] {
                _ = try await objects.create(
                    name: name, spec: .new(try Script(code: "actor \(name) {\n    var cups = 0\n}", type: name)))
            }
            let session = ObjectSession(
                in: try SpaceID(AsAPerson.person.space),
                objects: try await DynamicObjects.of(AsAPerson.person.space, on: node), actorSystem: node)
            var turn = AgentSession(authority: TurgaiAuthority())
            turn.offer(TurnTools(tools: try await ObjectTools(session: session).offered(), pages: session))
            func call(_ id: String, _ name: String, _ arguments: GeneratedContent) async throws -> ToolResult {
                let result = try await turn.execute(ToolCall(id: id, name: name, arguments: arguments)).result
                #expect(result.failureKind == nil, "\(name) answered \(result.output.textRepresentation)")
                return result
            }

            let coffee = try await call("1", "edit_object", GeneratedContent(properties: ["object": "coffee"]))
            #expect(coffee.landed?.rawValue == "code:coffee")
            let tea = try await call("2", "edit_object", GeneratedContent(properties: ["object": "tea"]))
            #expect(tea.landed?.rawValue == "code:coffee > tea")
            #expect(tea.ended.isEmpty)

            // One whose page is open, below or this one, is gone back to.
            let back = try await call("2b", "edit_object", GeneratedContent(properties: ["object": "coffee"]))
            #expect(back.landed?.rawValue == "code:coffee")
            // Tea's page stays open to go back to: nothing ends while the turn goes on.
            #expect(back.ended.isEmpty)
            let self_ = try await call("2c", "edit_object", GeneratedContent(properties: ["object": "coffee"]))
            #expect(self_.landed?.rawValue == "code:coffee")
            _ = try await call("2d", "edit_object", GeneratedContent(properties: ["object": "tea"]))

            // Saved once it builds, it goes back to the page below.
            let savedTea = try await call(
                "3", "edit_code", GeneratedContent(properties: ["old_string": "var cups = 0", "new_string": "var cups = 1"]))
            #expect(savedTea.landed?.rawValue == "code:coffee")
            #expect(savedTea.ended.map(\.rawValue) == ["code:coffee > tea"])
            #expect(savedTea.output.textRepresentation.contains("Back on coffee's code page"))

            // One made from it too.
            let milk = try await call(
                "4", "create_object", GeneratedContent(properties: ["name": "Milk", "description": "Milk left."]))
            #expect(milk.landed?.rawValue == "code:coffee > milk")
            // Made again from its own page, it stays the one page.
            let again = try await call(
                "4b", "create_object", GeneratedContent(properties: ["name": "Milk", "description": "Milk left."]))
            #expect(again.landed?.rawValue == "code:coffee > milk")
            let madeMilk = try await call(
                "5", "write_code", GeneratedContent(properties: ["code": "actor Milk {\n    var litres = 1\n}"]))
            #expect(madeMilk.output.textRepresentation.hasPrefix("Made milk"))
            #expect(madeMilk.landed?.rawValue == "code:coffee")

            let savedCoffee = try await call(
                "6", "edit_code",
                GeneratedContent(properties: ["old_string": "cups = 0", "new_string": "cups = 2", "replace_all": true]))
            #expect(savedCoffee.output.textRepresentation.hasPrefix("Saved coffee"))
            // It stays on its own code page.
            #expect(savedCoffee.landed == nil)
            #expect(savedCoffee.ended.isEmpty)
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
