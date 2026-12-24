import Elementary
import Foundation
import ImageIO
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

/// Read just the PNG metadata while building the book. The browser can lay out
/// each figure before it requests the screenshot, including in hidden size panels.
struct RecordedPicture {
    let path: String
    let width: Int
    let height: Int

    init(_ file: String, in shown: URL) throws {
        path = "\(Recorded.path)/\(file)"
        let url = shown.appending(path: file)
        guard FileManager.default.fileExists(atPath: url.path) else { throw NotRecorded(path: path) }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path]) }
        self.width = width
        self.height = height
    }

    func image(alt: String) -> img {
        img(
            .src(path), .alt(alt),
            .init(name: "width", value: String(width)), .init(name: "height", value: String(height)),
            .init(name: "loading", value: "lazy"), .init(name: "decoding", value: "async"))
    }
}

/// The pictures the screen tests record on an iPhone, as the book shows them.
enum Recorded {
    /// Where the tests keep them: beside this package's sources.
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Tests/ScreenPictures/__Snapshots__", directoryHint: .isDirectory)
    /// Where the book keeps its copy, from its page.
    static let path = "pictures"
    /// The device the book's elements are shown as drawn on.
    static let mainDevice = "iphone-17"

    /// Each picture the book shows, by name: its path from the page, in `shown`. One that isn't
    /// recorded stops the book being written.
    static func pictures(in shown: URL) throws -> [String: RecordedPicture] {
        var named: [String: (suite: String, file: String)] = [:]
        for role in TypeRole.all {
            named["type-\(role.id)"] = ("DesignSystemPictures", "types.\(role.id)-\(mainDevice)")
        }
        for hue in SpaceHue.allCases { named["field-\(hue)"] = ("DesignSystemPictures", "fields.\(hue)-\(mainDevice)") }
        named["stamps"] = ("DesignSystemPictures", "stamps.all-\(mainDevice)")
        for size in WidgetSize.allCases {
            named["widget-\(size.rawValue)"] = ("DesignSystemPictures", "widgets.\(size.rawValue)-\(mainDevice)")
            named["widget-\(size.rawValue)-measured"] = (
                "DesignSystemPictures", "widgets.\(size.rawValue)-measured-\(mainDevice)"
            )
        }
        named["pill"] = ("DesignSystemPictures", "elements.pill-\(mainDevice)")
        named["loading"] = ("DesignSystemPictures", "screenStates.loading-\(mainDevice)")
        named["empty"] = ("DesignSystemPictures", "screenStates.empty-\(mainDevice)")
        named["error"] = ("DesignSystemPictures", "screenStates.error-\(mainDevice)")
        for screen in ["theSpaces", "aTask"] {
            named[screen] = ("SpaceScreenTests", "\(screen).narrow")
            named["\(screen)-measured"] = ("SpaceScreenTests", "\(screen).narrow-measured")
        }
        return try named.mapValues { picture in
            try RecordedPicture("\(picture.suite)/\(picture.file).png", in: shown)
        }
    }
}

/// A screen the tests draw: what it's called, and how it looks on each device it's drawn on.
struct RecordedScreen {
    let title: String
    let devices: [DeviceLooks]
}

/// A screen on one device: the device, and its picture in each look it's drawn in.
struct DeviceLooks {
    let device: String
    let looks: [ScreenLook]
}

/// A screen as it's looked at: how, and its picture's path from the page.
struct ScreenLook {
    let name: String
    let picture: RecordedPicture
}

extension Recorded {
    /// How a screen is looked at, by its picture's name after the device: in the order they're shown.
    fileprivate static let looks = [
        ("", "As it is"), ("-measured", "Measured"), ("-dark", "Dark"), ("-large-text", "Large text"),
    ]

    /// The window sizes screens are drawn at, by their pictures' names, in the order they're shown.
    private static let windows = [("narrow", "Narrow"), ("middle", "Middle"), ("wide", "Wide")]

    /// Every screen the screen tests draw, by its test's name, at each window size it's drawn at, and
    /// for a size drawn showing more than one thing, each, in every look: a screen the tests draw is
    /// in the book without the book being told of it. The spaces first.
    static func screens(in shown: URL) throws -> [RecordedScreen] {
        let suite = "SpaceScreenTests"
        let names = try FileManager.default.contentsOfDirectory(atPath: shown.appending(path: suite).path)
        let files = try Dictionary(uniqueKeysWithValues: names.filter { $0.hasSuffix(".png") }.map { name in
            (name, try RecordedPicture("\(suite)/\(name)", in: shown))
        })
        let tests = Set(files.keys.compactMap { file in file.split(separator: ".").first.map(String.init) })
        return tests.sorted { first, second in first == "theSpaces" || (second != "theSpaces" && first < second) }
            .compactMap { test in
                let sizes = windows.flatMap { window, name in drawn(test, at: window, named: name, in: files) }
                return sizes.isEmpty ? nil : RecordedScreen(title: title(of: test), devices: sizes)
            }
    }

    /// `test`'s pictures at `window`: as it is, then each thing it's drawn showing on top, as
    /// `narrow-conversation` names it.
    private static func drawn(_ test: String, at window: String, named name: String, in files: [String: RecordedPicture])
        -> [DeviceLooks]
    {
        let prefix = "\(test).\(window)-"
        let looked = Recorded.looks.dropFirst().map { $0.0 }
        let showing = Set(
            files.keys.compactMap { file -> String? in
                guard file.hasPrefix(prefix), file.hasSuffix(".png") else { return nil }
                var rest = "-" + file.dropFirst(prefix.count).dropLast(".png".count)
                if let look = looked.first(where: { rest.hasSuffix($0) }) { rest.removeLast(look.count) }
                return rest.isEmpty ? nil : String(rest.dropFirst())
            })
        return ([window] + showing.sorted().map { "\(window)-\($0)" }).compactMap { key in
            let looks = Recorded.looks.compactMap { suffix, look -> ScreenLook? in
                let file = "\(test).\(key)\(suffix).png"
                return files[file].map { ScreenLook(name: look, picture: $0) }
            }
            let label = key == window ? name : "\(name), \(key.dropFirst(window.count + 1)) on top"
            return looks.isEmpty ? nil : DeviceLooks(device: label, looks: looks)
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
    var description: String { "\(path) isn't recorded: run the screen host's picture tests" }
}

/// The book's page: its foundations, written from the design system's values; its elements and the
/// apps' screens, as the tests record them.
struct BookPage: HTMLDocument {
    let styles: String
    let pictures: [String: RecordedPicture]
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
        // The foundations, then what's made of them, then the app's screens, each a section of its own.
        ColourSection()
        TypeSection(pictures: pictures)
        SpaceSection()
        GridSection(pictures: pictures)
        WidgetsSection(pictures: pictures)
        LayoutSection(pictures: pictures)
        ElementsSection(pictures: pictures)
        for (index, screen) in screens.enumerated() { ScreenSection(screen: screen, number: index) }
    }
}

/// A screen of the app, a section of its own: its name, and a switch between the window sizes it's
/// drawn at, showing the chosen size's pictures, one for each look.
struct ScreenSection: HTML {
    let screen: RecordedScreen
    /// Which screen of the book it is: what its switch is told apart by.
    let number: Int

    var body: some HTML {
        section(.class("sec")) {
            h2 { screen.title }
            p(.class("sec-lede")) {
                "As the app shows it, drawn in an app window at each size the system gives one, which arranges it as it does for that size."
            }
            SizeSwitch(sizes: screen.devices, name: "screen-\(number)")
        }
    }
}

/// The window sizes as a switch, without a script: a radio button for each, the first chosen, their
/// labels as the switch's segments, and the chosen size's pictures shown, the others hidden.
struct SizeSwitch: HTML {
    let sizes: [DeviceLooks]
    let name: String

    var body: some HTML {
        div(.class("sizes")) {
            for index in sizes.indices { SizeChoice(name: name, index: index) }
            div(.class("seg")) {
                for (index, size) in sizes.enumerated() { label(.for("\(name)-\(index)")) { size.device } }
            }
            div(.class("panels")) {
                for size in sizes { SizeShots(size: size) }
            }
        }
    }
}

/// One size's radio button: the first chosen.
struct SizeChoice: HTML {
    let name: String
    let index: Int

    var body: some HTML {
        if index == 0 {
            input(.type(.radio), .name(name), .id("\(name)-\(index)"), .checked)
        } else {
            input(.type(.radio), .name(name), .id("\(name)-\(index)"))
        }
    }
}

/// One window size's pictures, a figure for each look: the look, and the size under it.
struct SizeShots: HTML {
    let size: DeviceLooks

    var body: some HTML {
        div(.class("flow")) {
            for look in size.looks {
                figure(.class("shot")) {
                    look.picture.image(alt: "\(size.device), \(look.name.lowercased())")
                    figcaption {
                        b { look.name }
                        span { size.device }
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
    let picture: RecordedPicture?

    var body: some HTML {
        div(.class("type-row")) {
            div {
                b { role.name }
                span { "\(role.styleName) · \(role.weightName)\(role.capitals ? " · Capitals" : "")" }
            }
            div(.class("type-sample")) { picture?.image(alt: role.name) }
            p { role.use }
        }
    }
}

/// Every part text plays, set as the apps set it.
struct TypeSection: HTML {
    let pictures: [String: RecordedPicture]

    var body: some HTML {
        section(.class("sec")) {
            h2 { "Typography" }
            p(.class("sec-lede")) {
                "The parts text plays, each set once on a platform text style, so it grows with the person's text size. A view says which part its text plays, never a size."
            }
            div(.class("type")) {
                for role in TypeRole.all { TypeRow(role: role, picture: pictures["type-\(role.id)"]) }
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
                for step in Spacing.steps { SpaceStepRow(step: step) }
            }
        }
    }
}

/// A step of space: drawn to scale, its name and size, and what it's for.
struct SpaceStepRow: HTML {
    let step: SpaceStep

    var body: some HTML {
        div(.class("step")) {
            div(.class("bar"), .style("width:\(Int(step.points) * 4)px")) { "" }
            b { "\(step.name) · \(Int(step.points)) pt" }
            p { step.use }
        }
    }
}

/// The grid: a grid's columns and cells, with its numbers worked out from the design system.
struct GridSection: HTML {
    let pictures: [String: RecordedPicture]

    var body: some HTML {
        section(.class("sec")) {
            h2 { "Grid" }
            p(.class("sec-lede")) { GridNumbers.lede }
            div(.class("samples")) {
                figure {
                    pictures["theSpaces"]?.image(alt: "The spaces")
                    figcaption { "The spaces, as the app shows them in a window 402 points wide." }
                }
                figure {
                    pictures["theSpaces-measured"]?.image(alt: "The spaces, measured")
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
    let pictures: [String: RecordedPicture]

    var body: some HTML {
        section(.class("sec")) {
            h2 { "Widgets" }
            p(.class("sec-lede")) {
                "Every block on a grid is a widget: its head (icon, name in capitals, ›), then a headline or a value, then a quiet line; padded 16 all round, from its top. Sized in cells, never by what it holds."
            }
            div(.class("samples")) {
                for size in WidgetSize.allCases { WidgetFigures(size: size, pictures: pictures) }
            }
        }
    }
}

/// A widget of one size: as it is, and its padding shaded.
struct WidgetFigures: HTML {
    let size: WidgetSize
    let pictures: [String: RecordedPicture]

    var body: some HTML {
        figure {
            pictures["widget-\(size.rawValue)"]?.image(alt: size.rawValue)
            figcaption { size.rawValue.capitalized }
        }
        figure {
            pictures["widget-\(size.rawValue)-measured"]?.image(alt: "\(size.rawValue), measured")
            figcaption { "\(size.rawValue.capitalized), its padding shaded" }
        }
    }
}

/// How a screen is arranged: the grid every screen hangs on, and its parts, as the apps draw them.
struct LayoutSection: HTML {
    let pictures: [String: RecordedPicture]

    var body: some HTML {
        section(.class("sec")) {
            h2 { "Layout" }
            p(.class("sec-lede")) {
                "Every screen hangs on the same lines. Arrangement comes first: what belongs together, what comes first; size and weight only after."
            }
            LayoutRules()
            div(.class("samples")) {
                figure {
                    pictures["aTask"]?.image(alt: "A task's page")
                    figcaption { "A task's page: its title, a line under it, its facts as a list, what can be done." }
                }
                figure {
                    pictures["aTask-measured"]?.image(alt: "A task's page, measured")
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
    let pictures: [String: RecordedPicture]

    var body: some HTML {
        section(.class("sec")) {
            h2 { "Elements" }
            h3 { "The field" }
            p(.class("sec-lede")) { "Behind every screen, in the shown space's colour." }
            div(.class("fields")) {
                for hue in SpaceHue.allCases {
                    pictures["field-\(hue)"]?.image(alt: "The field, \(hue)")
                }
            }
            h3 { "Stamps" }
            p(.class("sec-lede")) { "A space's initial on its colour, filled while it's shown; a person's on yellow." }
            pictures["stamps"]?.image(alt: "Stamps")
            h3 { "The primary pill" }
            pictures["pill"]?.image(alt: "The primary pill")
            h3 { "Nothing to show" }
            p(.class("sec-lede")) {
                "Where something would be shown: waiting for it, nothing there yet, or what can't be shown and why, in the server's words."
            }
            div(.class("fields")) {
                pictures["loading"]?.image(alt: "Waiting for it")
                pictures["empty"]?.image(alt: "Nothing there yet")
                pictures["error"]?.image(alt: "What can't be shown, and why")
            }
        }
    }
}

/// `value` as CSS writes a colour.
func hex(_ value: UInt32) -> String {
    let digits = String(value, radix: 16, uppercase: true)
    return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
}
