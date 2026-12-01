import SwiftParser
import SwiftSyntax
import SwiftSyntaxBuilder

/// An object's code as the Swift module it is: the module it imports, its runtime, and its own
/// file, all plain Swift. What's Turgai's is said in Swift here: the spec's objects as actors, the
/// objects reached by name as constants, and the runtime's macros as they expand, on the lines
/// they're written, so a line of the module's object file is the line of the code.
///
/// Turgai's Swift goes beyond Swift in one way: another object of a type the code doesn't declare
/// is an `Object`, and a method called on one is a message.
public struct ObjectModule: Sendable {
    /// A file of the module: its name, and its code.
    public struct File: Sendable, Hashable {
        public let name: String
        public let code: String
    }

    /// The file with the object's own code.
    public static let objectFile = "Object.swift"

    /// The label of the id every object is made with, `Type(id:)`, as a distributed actor is with
    /// its actor system: its own type's included, which has no other initializer.
    public static let idLabel = "id"

    public let files: [File]

    public init(_ script: Script) {
        files =
            Self.given(script.uses.interface, lasting: script.uses.lasting) + [
                File(name: Self.objectFile, code: Self.expanded(script.code, type: script.type))
            ]
    }

    /// The file the objects of `interface` are declared in, as code meets them.
    static let objectsFile = "Objects.swift"

    /// The files code is given with `interface`: its objects, with bodies Swift takes, those of the
    /// types in `lasting` named by their ids, and the runtime's own declarations.
    static func given(_ interface: ModuleInterface, lasting: Set<String>) -> [File] {
        let runtime = [
            "/// Another object, of a type this code doesn't declare: what's called on it is a message.",
            "typealias \(Uses.anyObject) = any Actor",
            "",
            "/// What an event's `announce(_:)` calls: the event, announced as its value.",
            "func \(RuntimeMacros.announce)(_ event: String, _ value: any Sendable) {}",
            "",
            "/// A stored property whose object the actor follows. The runtime follows it.",
            "@attached(accessor) macro \(RuntimeMacros.subscribed)() = #externalMacro(module: \"Objects\", type: \"SubscribedMacro\")",
            "",
            "/// A struct or enum in the actor whose values are its events. The runtime makes it `Codable` and",
            "/// gives the actor its `announce(_:)`.",
            "@attached(extension, conformances: Codable) macro \(RuntimeMacros.event)() = #externalMacro(module: \"Objects\", type: \"EventMacro\")",
        ]
        return [
            // Foundation's value types are the module's, as the objects' declarations use them.
            File(name: objectsFile, code: "import Foundation\n\n" + stubbed(interface.source, lasting: lasting)),
            File(name: "Runtime.swift", code: runtime.joined(separator: "\n") + "\n"),
        ]
    }

    /// The files the code is given: all but its own.
    public var given: [File] { files.filter { $0.name != Self.objectFile } }

    /// The spec's declarations with bodies Swift takes: each function and property without one is
    /// given one, which never runs, and its events are plain types.
    static func stubbed(_ source: String, lasting: Set<String>) -> String {
        Stubbing(lasting: lasting).rewrite(Parser.parse(source: source)).description
    }

    private final class Stubbing: SyntaxRewriter {
        /// The types whose objects last.
        let lasting: Set<String>

        init(lasting: Set<String>) {
            self.lasting = lasting
            super.init(viewMode: .sourceAccurate)
        }

        /// Another object's type is named by its id, `Type(id:)`, when its objects last: the only
        /// way code reaches one by name. One whose objects don't, code only gets from a call.
        override func visit(_ node: ActorDeclSyntax) -> DeclSyntax {
            guard var actor = super.visit(node).as(ActorDeclSyntax.self) else { return super.visit(node) }
            guard lasting.contains(actor.name.text),
                !actor.memberBlock.members.contains(where: { $0.decl.is(InitializerDeclSyntax.self) })
            else {
                return DeclSyntax(actor)
            }
            let named = MemberBlockItemSyntax(
                decl: DeclSyntax("\n    init(\(raw: ObjectModule.idLabel): String) { fatalError() }"))
            actor.memberBlock.members = MemberBlockItemListSyntax([named] + Array(actor.memberBlock.members))
            return DeclSyntax(actor)
        }

        /// A protocol's requirements are declared, never given bodies.
        override func visit(_ node: ProtocolDeclSyntax) -> DeclSyntax {
            DeclSyntax(node)
        }

        /// An event is the type it's declared as.
        override func visit(_ node: StructDeclSyntax) -> DeclSyntax {
            guard var structure = super.visit(node).as(StructDeclSyntax.self) else { return super.visit(node) }
            structure.attributes = node.attributes.filter { !ObjectModule.isRuntimeMacro($0) }
            structure.leadingTrivia = node.leadingTrivia
            return DeclSyntax(structure)
        }

        override func visit(_ node: EnumDeclSyntax) -> DeclSyntax {
            guard var enumeration = super.visit(node).as(EnumDeclSyntax.self) else { return super.visit(node) }
            enumeration.attributes = node.attributes.filter { !ObjectModule.isRuntimeMacro($0) }
            enumeration.leadingTrivia = node.leadingTrivia
            return DeclSyntax(enumeration)
        }

        override func visit(_ node: FunctionDeclSyntax) -> DeclSyntax {
            var function = node
            function.attributes = node.attributes.filter { !ObjectModule.isRuntimeMacro($0) }
            // Its line and indent, which an attribute taken away took with it.
            function.leadingTrivia = node.leadingTrivia
            if function.body == nil {
                function.body = CodeBlockSyntax(
                    leftBrace: .leftBraceToken(leadingTrivia: .space), statements: ["fatalError()"],
                    rightBrace: .rightBraceToken())
            }
            return DeclSyntax(function)
        }

        override func visit(_ node: AccessorDeclSyntax) -> DeclSyntax {
            guard node.body == nil else { return DeclSyntax(node) }
            var accessor = node
            accessor.body = CodeBlockSyntax(
                leftBrace: .leftBraceToken(leadingTrivia: .space), statements: ["fatalError()"],
                rightBrace: .rightBraceToken(leadingTrivia: .space))
            return DeclSyntax(accessor)
        }
    }

    static func isRuntimeMacro(_ element: AttributeListSyntax.Element) -> Bool {
        guard let attribute = element.as(AttributeSyntax.self) else { return false }
        let name = attribute.attributeName.trimmedDescription
        return name == RuntimeMacros.event || name == RuntimeMacros.subscribed
    }

    /// The code with the runtime's macros expanded where they're written, keeping its lines and
    /// its attributes, which Swift checks as the macros the runtime declares: an `@Event` type is
    /// `Codable`, as its values are sent as data, and its actor announces a value of it with
    /// `announce(_:)`; a `@Subscribed` property stays as it's written.
    static func expanded(_ code: String, type: String? = nil) -> String {
        Expansion(code, type: type).code
    }

    /// The code with the runtime's macros expanded, as `expanded` has it, and where in it what the
    /// expansion wrote is.
    struct Expansion {
        /// The expanded code.
        let code: String
        /// Where what the expansion wrote is, by UTF-8 offset in `code`.
        let written: [Range<Int>]

        init(_ code: String, type: String?) {
            let edits = ObjectModule.edits(of: code, type: type)
            var bytes = Array(code.utf8)
            for edit in edits.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
                bytes.replaceSubrange(edit.range, with: Array(edit.text.utf8))
            }
            self.code = String(decoding: bytes, as: UTF8.self)
            // Each is an insertion: it lands after what those before it inserted.
            var shift = 0
            var written: [Range<Int>] = []
            for edit in edits.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
                let start = edit.range.lowerBound + shift
                written.append(start..<(start + edit.text.utf8.count))
                shift += edit.text.utf8.count - edit.range.count
            }
            self.written = written
        }

        /// Whether `line` and `column`, as the checker counts them from 1 in `code`, are in what the
        /// expansion wrote: a problem there is reported where the code wrote what it copies.
        func wrote(line: Int, column: Int) -> Bool {
            var start = 0
            var current = 1
            for byte in code.utf8 where current < line {
                start += 1
                if byte == UInt8(ascii: "\n") { current += 1 }
            }
            let offset = start + column - 1
            return written.contains { $0.contains(offset) }
        }
    }

    /// What expanding the runtime's macros in `code` inserts, and where.
    private static func edits(of code: String, type: String?) -> [(range: Range<Int>, text: String)] {
        let file = Parser.parse(source: code)
        var edits: [(range: Range<Int>, text: String)] = []
        if let actor = file.statements.lazy.compactMap({ $0.item.as(ActorDeclSyntax.self) }).first(where: {
            $0.name.text == type
        }) {
            var added: [String] = []
            // Its own actor is made with its id, as every object is, as a distributed actor is with
            // its actor system: `init(id:)`, there when it writes none, which leaves it no `init()`.
            if !actor.memberBlock.members.contains(where: { $0.decl.is(InitializerDeclSyntax.self) }) {
                added.append("init(\(idLabel): String) {}")
            }
            // Each event it declares, it announces: one `announce(_:)` for each.
            for event in events(in: actor) {
                added.append("func announce(_ event: \(event)) { \(RuntimeMacros.announce)(\"\(event)\", event) }")
            }
            // Each function the runtime calls with what comes to it, it calls through one of its
            // own, as a macro expanded in it would: one that's `private` is called all the same.
            for function in actor.memberBlock.members.compactMap({ $0.decl.as(FunctionDeclSyntax.self) })
            where RuntimeMacros.handles(function.name.text)
                && !function.modifiers.contains(where: {
                    [.keyword(.static), .keyword(.class)].contains($0.name.tokenKind)
                })
            {
                added.append(RuntimeMacros.forwarder(to: function))
            }
            // On the line the actor starts, so every line of its code stays where it is.
            let end = actor.memberBlock.leftBrace.endPositionBeforeTrailingTrivia.utf8Offset
            if !added.isEmpty { edits.append((end..<end, " " + added.joined(separator: "; ") + ";")) }
            // Each event is `Codable`, as a macro adds a conformance.
            for member in actor.memberBlock.members {
                let declared: (inheritance: InheritanceClauseSyntax?, after: Int, attributes: AttributeListSyntax)? =
                    if let structure = member.decl.as(StructDeclSyntax.self) {
                        (
                            structure.inheritanceClause,
                            (structure.genericParameterClause?.endPositionBeforeTrailingTrivia
                                ?? structure.name.endPositionBeforeTrailingTrivia).utf8Offset,
                            structure.attributes
                        )
                    } else if let enumeration = member.decl.as(EnumDeclSyntax.self) {
                        (
                            enumeration.inheritanceClause,
                            (enumeration.genericParameterClause?.endPositionBeforeTrailingTrivia
                                ?? enumeration.name.endPositionBeforeTrailingTrivia).utf8Offset,
                            enumeration.attributes
                        )
                    } else { nil }
                guard let declared, carries(declared.attributes) else { continue }
                if let inheritance = declared.inheritance {
                    let conforms = inheritance.inheritedTypes.map(\.type.trimmedDescription)
                    guard !conforms.contains("Codable") else { continue }
                    let end = inheritance.endPositionBeforeTrailingTrivia.utf8Offset
                    edits.append((end..<end, ", Codable"))
                } else {
                    edits.append((declared.after..<declared.after, ": Codable"))
                }
            }
        }
        return edits
    }

    /// The events `actor` declares: its structs and enums marked `@Event`, by name.
    static func events(in actor: ActorDeclSyntax) -> [String] {
        actor.memberBlock.members.compactMap { member -> String? in
            if let structure = member.decl.as(StructDeclSyntax.self), carries(structure.attributes) {
                return structure.name.text
            }
            if let enumeration = member.decl.as(EnumDeclSyntax.self), carries(enumeration.attributes) {
                return enumeration.name.text
            }
            return nil
        }
    }

    private static func carries(_ attributes: AttributeListSyntax) -> Bool {
        attributes.contains { $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription == RuntimeMacros.event }
    }
}
