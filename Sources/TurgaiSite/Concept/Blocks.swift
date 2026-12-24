import Elementary

// The pieces the concept's pages share. A page's own drawings live with the page.

/// Lines said big and bold, each with where it's from under it.
struct Quotes: HTML {
    let items: [(line: String, from: String?)]
    /// Set in the regular weight: for questions and lists, not quotes.
    var plain = false

    init(_ items: [(line: String, from: String?)], plain: Bool = false) {
        self.items = items
        self.plain = plain
    }

    init(_ lines: [String], plain: Bool = false) {
        self.init(lines.map { ($0, nil) }, plain: plain)
    }

    var body: some HTML {
        ul(.class(plain ? "ql plain" : "ql")) {
            for item in items {
                li {
                    item.line
                    if let from = item.from { span { from } }
                }
            }
        }
    }
}

/// Short rules: a name, and what it means.
struct Rules: HTML {
    let items: [(name: String, says: String)]

    init(_ items: [(name: String, says: String)]) { self.items = items }

    var body: some HTML {
        div(.class("aff")) {
            for item in items {
                h3 { item.name }
                p { item.says }
            }
        }
    }
}

/// A list of statements, bold, at reading size.
struct Statements: HTML {
    let lines: [String]
    var regular = false

    init(_ lines: [String], regular: Bool = false) {
        self.lines = lines
        self.regular = regular
    }

    var body: some HTML {
        ul(.class(regular ? "st-l st-regular" : "st-l")) { for line in lines { li { line } } }
    }
}

/// What the references change, before anyone has said yes to it.
struct Proposals: HTML {
    let lines: [String]

    init(_ lines: [String]) { self.lines = lines }

    var body: some HTML {
        Statements(lines)
    }
}

/// The small line under a section saying where its content comes from.
struct Foot: HTML {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some HTML { p(.class("foot")) { text } }
}

/// A colour as its token names it, drawn in itself.
struct TokenSwatch: HTML {
    let token: String
    let colour: String
    var note: String? = nil

    var body: some HTML {
        div(.class("s"), .style("background:\(colour);color:\(Tokens.text(on: colour))")) {
            token
            small { note.map { "\(colour) · \($0)" } ?? colour }
        }
    }
}

/// Several pieces as one body.
struct HTMLGroup<Content: HTML>: HTML {
    let content: Content

    init(@HTMLBuilder _ content: () -> Content) { self.content = content() }

    var body: some HTML { content }
}

extension Double {
    /// The number as CSS writes it: at most three decimals, no trailing zeros.
    var cssNumber: String {
        let rounded = (self * 1000).rounded() / 1000
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }
}

/// Drawings side by side, each with its caption.
struct Figures<Content: HTML>: HTML {
    let content: Content

    init(@HTMLBuilder _ content: () -> Content) { self.content = content() }

    var body: some HTML { div(.class("set")) { content } }
}

/// A drawing with its caption: what it is, what it shows, and a note under that.
struct Figure<Content: HTML>: HTML {
    let title: String
    let text: String
    var note: String? = nil
    let content: Content

    init(title: String, text: String, note: String? = nil, @HTMLBuilder _ content: () -> Content) {
        self.title = title
        self.text = text
        self.note = note
        self.content = content()
    }

    var body: some HTML {
        figure {
            content
            figcaption {
                b { title }
                text
                if let note { i { note } }
            }
        }
    }
}

/// A picture across the page, with its caption.
struct WideFigure: HTML {
    let file: String
    let title: String
    let text: String

    var body: some HTML {
        figure(.class("wide")) {
            ConceptImage(file: file)
            figcaption {
                b { title }
                text
            }
        }
    }
}

/// Facts in rows and columns.
struct DataTable: HTML {
    let head: [String]
    let rows: [[String]]

    var body: some HTML {
        table(.class("data")) {
            tr { for cell in head { th { cell } } }
            for row in rows { tr { for cell in row { td { cell } } } }
        }
    }
}

/// Two columns side by side, each under its small heading.
struct Columns<Content: HTML>: HTML {
    let content: Content

    init(@HTMLBuilder _ content: () -> Content) { self.content = content() }

    var body: some HTML { div(.class("cols")) { content } }
}

/// One column: a small heading, then what's under it.
struct Column<Content: HTML>: HTML {
    let heading: String
    let content: Content

    init(_ heading: String, @HTMLBuilder _ content: () -> Content) {
        self.heading = heading
        self.content = content()
    }

    var body: some HTML {
        div {
            span(.class("src")) { heading }
            content
        }
    }
}

/// What a source found: the source, the finding in a few words, and what it says.
struct Finding: HTML {
    let source: String
    let finding: String
    let says: String

    var body: some HTML {
        div {
            span(.class("src")) { source }
            p(.class("lead lead-tight")) { finding }
            p(.class("st-fact")) { says }
        }
    }
}
