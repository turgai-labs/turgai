import Elementary
import Foundation
import TurgaiDesign

/// The design book, at /design/: the apps' design system, its values read from TurgaiDesign, and
/// its elements and the apps' screens as the screen tests record them, drawn by the apps' own code
/// from their state. The site writes it, but doesn't link it, list it in its sitemap, or let search
/// engines index it, until it's ready to be found.
enum DesignBook {
    static let path = "design/"

    /// The book written into `folder`: its page, with `styles`, and the recorded pictures beside it.
    static func write(to folder: URL, styles: String) throws {
        let shown = folder.appending(path: Recorded.path, directoryHint: .isDirectory)
        try FileManager.default.copyItem(at: Recorded.folder, to: shown)
        let page = BookPage(
            styles: styles, pictures: try Recorded.pictures(in: shown), screens: try Recorded.screens(in: shown))
        try page.render().write(to: folder.appending(path: "index.html"), atomically: true, encoding: .utf8)
    }
}

/// The pictures the screen tests record on an iPhone, as the book shows them.
enum Recorded {
    /// Where the tests keep them: beside this package's sources.
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Tests/ScreenTests/__Snapshots__", directoryHint: .isDirectory)
    /// Where the book keeps its copy, from its page.
    static let path = "pictures"

    /// Each picture the book shows, by name: its path from the page, in `shown`. One that isn't
    /// recorded stops the book being written.
    static func pictures(in shown: URL) throws -> [String: String] {
        var named: [String: (suite: String, file: String)] = [:]
        for role in TypeRole.all { named["type-\(role.id)"] = ("DesignSystemPictures", "types.\(role.id)-iphone") }
        for hue in SpaceHue.allCases { named["field-\(hue)"] = ("DesignSystemPictures", "fields.\(hue)-iphone") }
        named["stamps"] = ("DesignSystemPictures", "stamps.all-iphone")
        for size in WidgetSize.allCases {
            named["widget-\(size.rawValue)"] = ("DesignSystemPictures", "widgets.\(size.rawValue)-iphone")
            named["widget-\(size.rawValue)-measured"] = (
                "DesignSystemPictures", "widgets.\(size.rawValue)-measured-iphone"
            )
        }
        named["pill"] = ("DesignSystemPictures", "elements.pill-iphone")
        named["agent"] = ("DesignSystemPictures", "elements.agent-iphone")
        for screen in ["aSpacesColumn", "everySpace"] {
            named[screen] = ("SpaceScreenTests", "\(screen).iphone")
            named["\(screen)-measured"] = ("SpaceScreenTests", "\(screen).iphone-measured")
        }
        return try named.mapValues { picture in
            let path = "\(Recorded.path)/\(picture.suite)/\(picture.file).png"
            guard FileManager.default.fileExists(atPath: shown.deletingLastPathComponent().appending(path: path).path)
            else { throw NotRecorded(path: path) }
            return path
        }
    }
}

/// A screen the tests draw on an iPhone: what it's called, and its picture in each look it's drawn
/// in.
struct RecordedScreen {
    let title: String
    let looks: [ScreenLook]
}

/// A screen as it's looked at: how, and its picture's path from the page.
struct ScreenLook {
    let name: String
    let path: String
}

extension Recorded {
    /// How a screen is looked at, by its picture's name after the device: in the order they're shown.
    private static let looks = [
        ("", "As it is"), ("-measured", "Measured"), ("-dark", "Dark"), ("-large-text", "Large text"),
    ]

    /// Every screen the screen tests draw on an iPhone, by its test's name, in every look it's drawn
    /// in: a screen the tests draw is in the book without the book being told of it.
    static func screens(in shown: URL) throws -> [RecordedScreen] {
        let suite = "SpaceScreenTests"
        let files = Set(try FileManager.default.contentsOfDirectory(atPath: shown.appending(path: suite).path))
        let tests = Set(
            files.compactMap { $0.split(separator: ".iphone").first.map(String.init) }
                .filter { files.contains("\($0).iphone.png") })
        return tests.sorted().map { test in
            RecordedScreen(
                title: title(of: test),
                looks: looks.compactMap { suffix, name in
                    let file = "\(test).iphone\(suffix).png"
                    return files.contains(file) ? ScreenLook(name: name, path: "\(path)/\(suite)/\(file)") : nil
                })
        }
    }

    /// A test's name as words: `aTasksPage`, "A tasks page".
    private static func title(of test: String) -> String {
        var words = ""
        for character in test {
            if character.isUppercase { words += " " + character.lowercased() } else { words.append(character) }
        }
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

/// A picture the book shows that the screen tests don't record.
struct NotRecorded: Error, CustomStringConvertible {
    let path: String
    var description: String { "\(path) isn't recorded: run the screen tests on an iPhone" }
}

/// The book's page: its foundations, written from the design system's values; its elements and the
/// apps' screens, as the tests record them.
struct BookPage: HTMLDocument {
    let styles: String
    let pictures: [String: String]
    let screens: [RecordedScreen]

    var title: String { "Turgai — Design" }
    var lang: String { "en" }
    var head: some HTML {
        meta(.name(.viewport), .content("width=device-width, initial-scale=1"))
        // Not linked, and not for search engines, until it is.
        meta(.name("robots"), .content("noindex"))
        link(.href("../" + SitePath.skylark), .rel(.icon))
        HTMLRaw("<style>\n\(styles)\n</style>")
    }

    var body: some HTML {
        Cover()
        ScreensSection(screens: screens)
        ColourSection()
        TypeSection(pictures: pictures)
        SpaceSection()
        GridSection(pictures: pictures)
        WidgetsSection(pictures: pictures)
        LayoutSection(pictures: pictures)
        ElementsSection(pictures: pictures)
    }
}

/// Every screen of the apps, as the screen tests draw it on an iPhone, in each look.
struct ScreensSection: HTML {
    let screens: [RecordedScreen]

    var body: some HTML {
        section(.class("sec")) {
            h2 { "Screens" }
            p(.class("sec-lede")) {
                "Every screen, drawn by the app's own code from its features' state, as the screen tests record it on an iPhone: as it is, with its measures, dark, and with large text. A screen the tests draw is here without the book being told of it. "
                "The tests' drawing leaves out glass, so a glass field or widget is missing in the light pictures; on the device it's there."
            }
            for screen in screens {
                h3 { screen.title }
                div(.class("samples")) {
                    for look in screen.looks {
                        figure {
                            img(.src(look.path), .alt("\(screen.title), \(look.name.lowercased())"))
                            figcaption { look.name }
                        }
                    }
                }
            }
        }
    }
}

/// What the book is, and what the design holds to.
struct Cover: HTML {
    var body: some HTML {
        section(.class("cover")) {
            h1 { "Turgai" }
            p(.class("lede")) {
                "The apps' design system: what every screen is made of, on iPhone, iPad and Mac. Written from the code: "
                "change a value in TurgaiDesign and the apps and this book change with it."
            }
            div(.class("principles")) {
                Principle(
                    title: "One margin", text: "Everything starts on the screen's margin and ends on its other one.")
                Principle(
                    title: "Rows on columns", text: "A mark, a text column, a right edge: every list hangs on them.")
                Principle(
                    title: "Lists on the ground",
                    text: "A list's rows sit on the screen itself, a hairline between them; its title close above it.")
                Principle(
                    title: "Rank by weight and place",
                    text: "Few sizes; weight, colour and position say what comes first.")
            }
        }
    }
}

struct Principle: HTML {
    let title: String
    let text: String

    var body: some HTML {
        div {
            b { title }
            text
        }
    }
}

/// Every colour, light and dark, with what it's for.
struct ColourSection: HTML {
    var body: some HTML {
        section(.class("sec")) {
            h2 { "Colour" }
            p(.class("sec-lede")) { "Each colour has a value in the light theme and one in the dark, and one job." }
            div(.class("swatches")) {
                for swatch in Palette.all { SwatchCard(swatch: swatch) }
            }
        }
    }
}

/// A colour: its light and dark values side by side, its name, its values, its job.
struct SwatchCard: HTML {
    let swatch: Swatch

    var body: some HTML {
        div(.class("swatch")) {
            div(.class("chips")) {
                div(.class("chip"), .style("background:\(hex(swatch.light))")) { "" }
                div(.class("chip"), .style("background:\(hex(swatch.dark))")) { "" }
            }
            b { swatch.name }
            span(.class("hex")) { "\(hex(swatch.light)) · \(hex(swatch.dark))" }
            p { swatch.use }
        }
    }
}

/// A part text plays: its name and how it's set, a sample as the apps set it, its job.
struct TypeRow: HTML {
    let role: TypeRole
    let picture: String

    var body: some HTML {
        div(.class("type-row")) {
            div {
                b { role.name }
                span { "\(role.styleName) · \(role.weightName)\(role.capitals ? " · Capitals" : "")" }
            }
            div(.class("type-sample")) { img(.src(picture), .alt(role.name)) }
            p { role.use }
        }
    }
}

/// Every part text plays, set as the apps set it.
struct TypeSection: HTML {
    let pictures: [String: String]

    var body: some HTML {
        section(.class("sec")) {
            h2 { "Typography" }
            p(.class("sec-lede")) {
                "The parts text plays, each set once on a platform text style, so it grows with the person's text size. A view says which part its text plays, never a size."
            }
            div(.class("type")) {
                for role in TypeRole.all { TypeRow(role: role, picture: pictures["type-\(role.id)"] ?? "") }
            }
        }
    }
}

/// Every step of space, and the relationship it means.
struct SpaceSection: HTML {
    var body: some HTML {
        section(.class("sec")) {
            h2 { "Space" }
            p(.class("sec-lede")) {
                "Each step means one relationship. Inside a group is always clearly less than around it."
            }
            div(.class("steps")) {
                for step in Spacing.steps {
                    div(.class("step")) {
                        div(.class("bar"), .style("width:\(Int(step.points) * 4)px")) { "" }
                        b { "\(step.name) · \(Int(step.points)) pt" }
                        p { step.use }
                    }
                }
            }
        }
    }
}

/// The grid: a grid's columns and cells, with its numbers worked out from the design system.
struct GridSection: HTML {
    let pictures: [String: String]

    var body: some HTML {
        section(.class("sec")) {
            h2 { "Grid" }
            p(.class("sec-lede")) { GridNumbers.lede }
            div(.class("samples")) {
                figure {
                    img(.src(pictures["aSpacesColumn"] ?? ""), .alt("A space's column"))
                    figcaption { "A space's column, as the app draws it, 402 points wide." }
                }
                figure {
                    img(.src(pictures["aSpacesColumn-measured"] ?? ""), .alt("A space's column, measured"))
                    figcaption { "Its measures: the margins, each block's padding, a line every 4 points." }
                }
            }
        }
    }
}

/// The grid's numbers, as the design system works them out.
enum GridNumbers {
    static var lede: String {
        let margin = Margin.onIPhone
        let narrow = WidgetCells(width: 375 - 2 * margin)
        let wide = WidgetCells(width: 402 - 2 * margin)
        let small = narrow.frame(of: .small)
        let medium = narrow.frame(of: .medium)
        return
            "4 columns, \(Int(WidgetCells.gutter)) pt gutters, a 4 pt baseline: every gap is 4, 8, 12, 16, 24 or 32. "
            + "The margin is the system's own, where its titles and bars sit: \(Int(margin)) pt on an iPhone. "
            + "On a 375 pt screen: \(points(narrow.cell)) pt cells, "
            + "Small \(points(small.width)) × \(points(small.height)), Medium \(points(medium.width)) × \(points(medium.height)). "
            + "On a 402 pt screen: \(points(wide.cell)) pt cells."
    }

    private static func points(_ value: CGFloat) -> String { String(format: "%.0f", value) }
}

/// The widget: its four sizes, each with the parts it shows.
struct WidgetsSection: HTML {
    let pictures: [String: String]

    var body: some HTML {
        section(.class("sec")) {
            h2 { "Widgets" }
            p(.class("sec-lede")) {
                "Every block on a grid is a widget: its head (icon, name in capitals, ›), then a headline or a value, then a quiet line; padded 16 all round, from its top. Sized in cells, never by what it holds."
            }
            div(.class("samples")) {
                for size in WidgetSize.allCases {
                    figure {
                        img(.src(pictures["widget-\(size.rawValue)"] ?? ""), .alt(size.rawValue))
                        figcaption { size.rawValue.capitalized }
                    }
                    figure {
                        img(
                            .src(pictures["widget-\(size.rawValue)-measured"] ?? ""), .alt("\(size.rawValue), measured")
                        )
                        figcaption { "\(size.rawValue.capitalized), its padding shaded" }
                    }
                }
            }
        }
    }
}

/// How a screen is arranged: the grid every screen hangs on, and its parts, as the apps draw them.
struct LayoutSection: HTML {
    let pictures: [String: String]

    var body: some HTML {
        section(.class("sec")) {
            h2 { "Layout" }
            p(.class("sec-lede")) {
                "Every screen hangs on the same lines. Arrangement comes first: what belongs together, what comes first; size and weight only after."
            }
            LayoutRules()
            div(.class("samples")) {
                figure {
                    img(.src(pictures["everySpace"] ?? ""), .alt("Every space"))
                    figcaption { "Every space, as the app lists them: rows with a mark's column." }
                }
                figure {
                    img(.src(pictures["everySpace-measured"] ?? ""), .alt("Every space, measured"))
                    figcaption { "Its measures." }
                }
            }
        }
    }
}

/// The grid's rules, each in a line.
struct LayoutRules: HTML {
    var body: some HTML {
        div(.class("rules")) {
            Principle(
                title: "One margin",
                text:
                    "The system's own, where its titles and bars sit. Titles, sections, lists and widgets all start and end on it."
            )
            Principle(
                title: "Three columns",
                text:
                    "A row has a mark's column, a text column and an end. Every row of a list keeps them in the same place."
            )
            Principle(
                title: "Lists on the ground",
                text:
                    "A list's rows sit on the screen, no card under them. Between them, a hairline from where the text starts to the margin."
            )
            Principle(
                title: "Titles belong below",
                text:
                    "A section's title sits on the margin, close over what it heads, and far from what's before."
            )
        }
    }
}

/// The elements, as the apps draw them.
struct ElementsSection: HTML {
    let pictures: [String: String]

    var body: some HTML {
        section(.class("sec")) {
            h2 { "Elements" }
            h3 { "The field" }
            p(.class("sec-lede")) { "Behind every screen, in the shown space's colour." }
            div(.class("fields")) {
                for hue in SpaceHue.allCases {
                    img(.src(pictures["field-\(hue)"] ?? ""), .alt("The field, \(hue)"))
                }
            }
            h3 { "Stamps" }
            p(.class("sec-lede")) { "A space's initial on its colour, filled while it's shown; a person's on yellow." }
            img(.src(pictures["stamps"] ?? ""), .alt("Stamps"))
            h3 { "The primary pill" }
            img(.src(pictures["pill"] ?? ""), .alt("The primary pill"))
            h3 { "The agent" }
            p(.class("sec-lede")) { "Its light, on the bar's glass. Glass drawn as a blur here." }
            div(.class("glass-stage"), .style("background-image:url(\(pictures["field-blue"] ?? ""))")) {
                div(.class("glass")) { img(.src(pictures["agent"] ?? ""), .alt("The agent's light")) }
            }
        }
    }
}

/// `value` as CSS writes a colour.
func hex(_ value: UInt32) -> String {
    let digits = String(value, radix: 16, uppercase: true)
    return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
}
