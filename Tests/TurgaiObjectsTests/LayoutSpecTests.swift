import Doppel
import Foundation
import Mosaic
import Testing

@testable import TurgaiObjects

/// A layout's styles as the writer is given them: Swift's own declarations, each optional value
/// `nil` when it's left out, so a layout written before them still is one.
@Suite("A layout's styles, in the spec")
struct PageStyleSpecTests {
    @Test("the spec declares the styles, and code with them and without them is Swift")
    func stylesAreDeclaredAndOptional() {
        let spec = Uses.declarations(of: [Layout.jsonSchema])
        #expect(
            spec.contains(
                "case text(id: String? = nil, words: String, style: TextStyle = .body, color: TextColor = .primary)"),
            "\(spec)")
        #expect(spec.contains("case button(id: String? = nil, label: String, kind: ButtonKind = .normal)"))
        #expect(
            spec.contains(
                "case column(id: String? = nil, items: [Inner], alignment: ColumnAlignment = .center, spacing: Double = 12)"
            ))
        #expect(spec.contains("enum TextStyle"))
        #expect(
            spec.contains(
                "case image(id: String? = nil, url: String, description: String, aspectRatio: AspectRatio = .original, fit: ImageFit = .fit, width: Double? = nil)"
            ),
            "\(spec)")
        let code = """
            actor Shown {
                func layout() -> Layout {
                    Layout(items: [
                        .text(id: "song", words: "Song", style: .title),
                        .row(items: [.button(label: "Play", kind: .prominent), .button(label: "Next")]),
                        .text(words: "from Music", color: .secondary),
                        Item.text(words: "plain"),
                        .image(url: "https://example.com/a.png", description: "A cover", aspectRatio: .square),
                    ])
                }
            }
            """
        let problems = SwiftCheck.problems(
            in: "Object.swift", of: [.init(name: "Objects.swift", code: spec), .init(name: "Object.swift", code: code)])
        #expect(problems.isEmpty, "\(problems)")
    }
}

extension PageStyleSpecTests {
    @Test("a layout's schema, as a model is given it, has the styles")
    func schemaHasTheStyles() throws {
        let schema = String(decoding: try JSONEncoder().encode(Layout.generationSchema), as: UTF8.self)
        #expect(schema.contains("TextStyle"), "\(schema)")
        #expect(schema.contains("prominent"))
    }
}

extension PageStyleSpecTests {
    @Test(
        "a picture is from the web, and says what it shows",
        arguments: [
            (
                "file:///Users/me/secret.png", "a cover",
                LayoutProblem.widget(.notAWebAddress("file:///Users/me/secret.png"))
            ),
            ("cover.jpg", "a cover", .widget(.notAWebAddress("cover.jpg"))),
            ("https://example.com/cover.jpg", " ", .widget(.noDescription)),
        ])
    func picturesAreFromTheWeb(url: String, description: String, problem: LayoutProblem) {
        #expect(throws: problem) { try Widget(Layout(items: [.image(url: url, description: description)])) }
    }
}

extension PageStyleSpecTests {
    @Test("a layout's items are named by their id, or by their kind and place, and its buttons by their labels")
    func itemsAreNamed() throws {
        let widget = try Widget(
            Layout(items: [
                .text(id: "title", words: "Menu"),
                .row(items: [.button(label: "Order"), .text(words: "or")]),
            ]))
        #expect(widget.widget(at: try #require(PiecePath("page/title"))) != nil)
        #expect(
            widget.widget(at: try #require(PiecePath("page/%23stack-2/Order")))
                == .button(try Button("Order", "Order")))
        #expect(widget.widget(at: try #require(PiecePath("page/%23stack-2/%23text-2"))) != nil)
        // Side by side, two buttons saying the same are one id twice; in rows of their own, each
        // is pressed as its own.
        #expect(throws: LayoutProblem.widget(.sameID("Order"))) {
            try Widget(Layout(items: [.button(label: "Order"), .button(label: "Order")]))
        }
        let rows = Layout(items: [
            .row(id: "milk", items: [.text(words: "Milk"), .button(id: "delete", label: "Delete")]),
            .row(id: "eggs", items: [.text(words: "Eggs"), .button(id: "delete", label: "Delete")]),
            .button(label: "Clear"),
        ])
        let delete = try rows.piece(at: try #require(PiecePath("page/eggs/delete")))
        let deleteButton = Widget.button(try Button("delete", "Delete"))
        #expect(delete?.place == [1, 1] && delete?.piece == deleteButton)
        #expect(try rows.piece(at: try #require(PiecePath("page/Clear")))?.place == [2])
        // Any piece is found by its path, what's only shown too; none where there's none.
        if case .text? = try rows.piece(at: try #require(PiecePath("page/milk/%23text-1")))?.piece {
        } else {
            Issue.record("the row's words weren't found")
        }
        #expect(try rows.piece(at: try #require(PiecePath("page/milk/nothing"))) == nil)
    }
}
