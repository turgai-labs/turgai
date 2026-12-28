import BlinkWeb
import Elementary
import Foundation
import TurgaiBrand

/// The landing page. Everything moving on it is computed here and played by the browser:
/// CSS scroll-driven animations for the intro and the last page, and the story behind the chapters. Its one script plays
/// the story on while nobody scrolls.
/// Its structure comes from `Departure`; nothing here repeats its order.
struct LandingPage: HTMLDocument {
    let styles: String
    let field: Field
    /// The story behind the chapters, drawn for each screen and theme.
    let scenes: [StoryScene]
    let world: [StoryScene]
    let servers: [StoryScene]
    /// The pattern behind the story, going by itself, for each theme.
    let patterns: [PartsTile]
    let skylarkPath: String
    let angles: GeometryAngles
    let structuredData: String

    var title: String { PageTag.title }
    var lang: String { "en" }

    var head: some HTML {
        meta(.name(.viewport), .content("width=device-width, initial-scale=1, viewport-fit=cover"))
        for tag in PageTag.all { tag }
        link(.init(name: "rel", value: "canonical"), .href(PageTag.origin + "/"))
        link(
            .href("favicon.png"), .rel(.icon), .init(name: "type", value: "image/png"),
            .init(name: "sizes", value: "96x96"))
        link(.href(SitePath.skylark), .rel(.icon), .init(name: "type", value: "image/svg+xml"))
        link(
            .href("apple-touch-icon.png"), .init(name: "rel", value: "apple-touch-icon"),
            .init(name: "sizes", value: "180x180"))
        HTMLRaw("<script type=\"application/ld+json\">\(structuredData)</script>")
        style {
            for animation in HomeMotion.all { animation }
            for animation in FieldMotion.all { animation }
        }
        HTMLRaw("<style>\n\(styles)\n\(angles.css)\n\(Self.timelines)\n\(Arrow.css)\n</style>")
    }

    /// The sections name their view timelines; the field and the story follow them.
    static var timelines: String {
        """
        body { timeline-scope: \(Timeline.allCases.map(\.name).joined(separator: ", ")); }
        .s-closing, .s-closing .reveal { animation-timeline: \(Timeline.closing.name); }
        """
    }

    var body: some HTML {
        div(.class("night"), .init(name: "aria-hidden", value: "true")) {}
        HTMLRaw(field.html)

        // the big word in the sky only moves and shrinks into the logo, so it stays on the compositor
        span(.class("hero-word"), .init(name: "aria-hidden", value: "true")) { span(.class("hero-in"), .animated(HomeMotion.word)) { "turgai" } }
        for arrow in Arrow.all { arrow }
        SiteBar(skylarkPath: skylarkPath)

        main(.class("page")) {
            SkyIntro()

            Story(scenes: scenes, world: world, servers: servers, patterns: patterns)

            Finale()
        }
        HTMLRaw("<script>\(StoryPlayer.script)</script>")
    }
}

/// The landing page's top bar: the wordmark, then the page links. One look for the whole page.
struct SiteBar: HTML {
    let skylarkPath: String

    var body: some HTML {
        header(.class("page-header bar")) {
            a(.href("#\(Stop.sky.id)"), .class("wordmark mark"), .init(name: "aria-label", value: "Turgai home")) {
                HTMLRaw(
                    "<svg class=\"mark-bird\" viewBox=\"0 0 1024 1024\" aria-hidden=\"true\"><path fill-rule=\"evenodd\" d=\"\(skylarkPath)\"/></svg>"
                )
                span(.class("wordmark-text")) { "turgai" }
            }
            SiteNav(current: .home)
        }
    }
}

/// The tag saying Turgai is at an early stage, on the headline and on the last page.
struct EarlyStage: HTML {
    var body: some HTML {
        span(.class("early-stage")) { "Early alpha" }
    }
}

/// The words that matter on a page, under a stroke of the concept's highlighter.
struct Highlight: HTML {
    let text: String
    let seed: UInt64

    var body: some HTML {
        span(.class("hl"), .style("--clip:\(HighlightStroke.outlines(1, seed: seed)[0])")) { text }
    }
}

/// The site's pages, as the top bar lists them.
enum SitePage: CaseIterable {
    case home, tech, concept

    var label: String {
        switch self {
        case .home: "What it does"
        case .tech: "How it works"
        case .concept: "How it feels"
        }
    }

    /// How to reach this page from another one. Home links to the story's start, past the sky.
    func link(from page: SitePage) -> String {
        let root = page == .home ? "" : "../"
        return switch self {
        case .home: root + "#\(Departure.headline.next.id)"
        case .tech: root + TechPage.path
        case .concept: root + ConceptPage.path
        }
    }
}

/// The top bar's links: the current page marked, and GitHub as a small tilted sticker with its mark.
struct SiteNav: HTML {
    let current: SitePage

    var body: some HTML {
        nav(.class("app-nav-links"), .init(name: "aria-label", value: "Main")) {
            for page in SitePage.allCases where page != .tech || TechPage.isPublished {
                if page == current {
                    a(
                        .class("nav-link nav-link-active"), .href(page.link(from: current)),
                        .init(name: "aria-current", value: "page")
                    ) { page.label }
                } else {
                    a(.class("nav-link"), .href(page.link(from: current))) { page.label }
                }
            }
            a(.class("github"), .href(SiteLink.github), .init(name: "aria-label", value: "Turgai on GitHub")) {
                HTMLRaw(
                    "<svg viewBox=\"0 0 16 16\" aria-hidden=\"true\"><path d=\"M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27.68 0 1.36.09 2 .27 1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.013 8.013 0 0016 8c0-4.42-3.58-8-8-8z\"/></svg>"
                )
                span(.class("github-label")) { "GitHub" }
            }
        }
    }
}

/// Where the site links to outside it.
enum SiteLink {
    /// Turgai's code.
    static let github = "https://github.com/turgai-labs/turgai"
}

/// Where generated files live, relative to the site root. Pages, and the files crawlers, browsers and Cloudflare
/// expect at the root (robots.txt, sitemap.xml, _headers, the icons), sit at the root; media goes under assets/.
enum SitePath {
    static let assets = "assets/"
    static let video = assets + "video/"
    static let skylark = assets + "skylark.svg"
    /// A NeXTcube, on the tech page. Simon Claessen, CC BY-SA 2.0, resized.
    static let nextcube = assets + "nextcube.jpg"
    /// The same photo as AVIF, about a tenth of the size; browsers that can't show it fall back to the JPEG.
    static let nextcubeAVIF = assets + "nextcube.avif"
    /// The picture the film shows until it's played.
    static let filmPoster = assets + "film.jpg"
}

/// What search engines and link previews read about the page.
struct PageTag: HTML {
    /// Whether the tag is a standard `name` tag or an Open Graph `property` tag.
    enum Kind { case name, property }

    let kind: Kind
    let key: String
    let value: String
    var media: String? = nil

    /// Where the site lives; link previews need full addresses.
    static let origin = "https://turg.ai"
    static let title = "Turgai — an agent harness built on objects"
    static let description =
        "Turgai is an agent harness for adding AI agents to your product. Add tools, rules and features as you need them. Any model, wherever you run it."

    static let all: [PageTag] = [
        PageTag(kind: .name, key: "description", value: description),
        PageTag(kind: .name, key: "application-name", value: "Turgai"),
        PageTag(kind: .name, key: "theme-color", value: "#ffffff", media: "(prefers-color-scheme: light)"),
        PageTag(kind: .name, key: "theme-color", value: "#09151e", media: "(prefers-color-scheme: dark)"),
        PageTag(kind: .property, key: "og:type", value: "website"),
        PageTag(kind: .property, key: "og:site_name", value: "Turgai"),
        PageTag(kind: .property, key: "og:title", value: title),
        PageTag(kind: .property, key: "og:description", value: description),
        PageTag(kind: .property, key: "og:url", value: origin + "/"),
        PageTag(kind: .property, key: "og:image", value: "\(origin)/\(Preview.file)"),
        PageTag(kind: .property, key: "og:image:width", value: "\(Int(Preview.size.width))"),
        PageTag(kind: .property, key: "og:image:height", value: "\(Int(Preview.size.height))"),
        PageTag(kind: .property, key: "og:image:alt", value: "The word turgai over a blue sky with clouds"),
        PageTag(kind: .name, key: "twitter:image", value: "\(origin)/\(Preview.file)"),
        PageTag(kind: .name, key: "twitter:card", value: "summary_large_image"),
        PageTag(kind: .name, key: "twitter:title", value: title),
        PageTag(kind: .name, key: "twitter:description", value: description),
    ]

    var body: some HTML {
        switch kind {
        case .name:
            if let media {
                meta(.init(name: "name", value: key), .content(value), .init(name: "media", value: media))
            } else {
                meta(.init(name: "name", value: key), .content(value))
            }
        case .property:
            meta(.init(name: "property", value: key), .content(value))
        }
    }
}

/// The chapters, going by over the side of the app's window that's out of focus, which plays what they say as they're
/// scrolled, over a field of parts.
struct Story: HTML {
    let scenes: [StoryScene]
    /// What's in front of the app and behind it, over the same ground.
    let world: [StoryScene]
    let servers: [StoryScene]
    let patterns: [PartsTile]

    /// The tiles it takes to fill a screen, from its middle.
    private static let places = (-1...1).flatMap { y in (-2...2).map { (x: $0, y: y) } }

    var body: some HTML {
        div(.class("story"), .follows(ScrollSection("story")), StoryPlayer.story(length: Chapter.length, pace: 0.26, way: .through)) {
            div(.class("behind")) {
                div(.class("parts"), .init(name: "aria-hidden", value: "true")) {
                    HTMLRaw(patterns.map { $0.tiles(at: Self.places) }.joined())
                }
                div(.class("world"), .init(name: "aria-hidden", value: "true")) {
                    for scene in servers { div(.class(scene.classes)) { HTMLRaw(scene.drawing) } }
                }
                div(.class("scenes"), .init(name: "role", value: "img"), .init(name: "aria-label", value: Self.shown)) {
                    for scene in scenes { div(.class(scene.classes)) { HTMLRaw(scene.drawing) } }
                }
                ConceptScreens()
                div(.class("world"), .init(name: "aria-hidden", value: "true")) {
                    for scene in world { div(.class(scene.classes)) { HTMLRaw(scene.drawing) } }
                }
                div(.class("blur near")) {}
                div(.class("blur far")) {}
            }
            div(.class("chapters")) {
                for chapter in Chapter.allCases { ChapterSection(chapter: chapter) }
            }
        }
    }

    /// What it shows, for who can't see it.
    private static let shown = """
        Someone asks Turgai to add a forecast using Open-Meteo. The weather object it makes leaves the reply and becomes a card in \
        Pages. It tells the workouts it’s foggy, and the run becomes a session at the gym. It opens as a page with the \
        week’s weather, then closes, and a menu lists the spaces: Personal, Family and Studio. The window gets small in front of three servers, where the \
        parts of the pattern behind it live. One stops, the workouts load for a moment, and are the same from another. Then \
        the window goes, the weather and the workouts are by themselves, the one still telling the other, and at last \
        they’re widgets on a concept’s phone, tablet and home device.
        """
}

/// The story as `scripts/ConceptMotion` draws it for a screen and a theme; the page shows the one that fits.
struct StoryScene {
    /// The classes it's shown by.
    let classes: String
    let drawing: String

    static func all(_ name: String, _ read: (String) throws -> String) rethrows -> [StoryScene] {
        try ["wide", "phone"].flatMap { screen in
            try ["light", "dark"].map { theme in
                StoryScene(classes: "scene-\(screen) scene-\(theme)", drawing: try read("\(name)-\(screen)-\(theme)"))
            }
        }
    }
}

/// What Turgai gives you in this chapter.
struct ChapterSection: HTML {
    let chapter: Chapter

    var body: some HTML {
        section(
            .class(chapter.words == .left ? "chapter words-left" : "chapter"), .id(Stop.chapter(chapter).id),
            StoryPlayer.shows(chapter.part)
        ) {
            div(.class("held")) {
                div(.class("said")) {
                    h2 { chapter.title }
                    p(.class("sub")) { chapter.says }
                    if chapter == Chapter.allCases.last {
                        p { a(.class("more"), .href(ConceptPage.path)) { SitePage.concept.label } }
                    }
                }
            }
        }
    }
}

extension Chapter {
    /// What it's about, in a word.
    var name: String {
        switch self {
        case .agents: "Agents"
        case .objects: "Objects"
        case .together: "Connections"
        case .pages: "Pages"
        case .spaces: "Spaces"
        case .lasting: "Durability"
        case .independent: "Objects on their own"
        case .extended: "The runtime"
        }
    }

    var title: String {
        switch self {
        case .agents: "Ask for what’s missing."
        case .objects: "Keep what it builds."
        case .together: "Build on what’s there."
        case .pages: "See it at a glance."
        case .spaces: "Set the rules."
        case .lasting: "Keep going."
        case .independent: "Objects work on their own."
        case .extended: "Turgai as a runtime."
        }
    }

    var says: String {
        switch self {
        case .agents:
            "Ask in the app, through the API or on Telegram. An agent can build what you need inside your product."
        case .objects:
            "The agent creates a live object. Its code is checked before it runs, and its state survives the conversation."
        case .together:
            "Objects can call each other and react to changes. When the weather turns foggy, your morning run becomes a gym session."
        case .pages:
            "A card shows what matters now. Open it for the full picture. Each object can have a page of its own."
        case .spaces:
            "Each space has its own people, agents and objects. You decide what they can do and what needs your approval."
        case .lasting:
            "If a server stops, objects can recover their saved state and continue where they left off."
        case .independent:
            "Once built, objects can keep running, responding to changes and working together without an agent."
        case .extended:
            "What if everything on your screen were a live object? Our design concept explores how Turgai could power a phone, a tablet or a home device."
        }
    }

}

/// The intro's sky, one per theme.
enum Sky: String, CaseIterable {
    case day, night

    var label: String {
        switch self {
        case .day: "Clouds drifting across a blue sky"
        case .night: "Clouds drifting across a starry night sky"
        }
    }

    /// The file name, without extension, of this sky in a format.
    func file(_ format: VideoFormat) -> String {
        let base =
            switch self {
            case .day: "sky"
            case .night: "sky-night"
            }
        return format.suffix.isEmpty ? base : "\(base)-\(format.suffix)"
    }
}

/// The formats each sky is encoded in, smallest first; a browser plays the first it can decode.
enum VideoFormat: CaseIterable {
    /// The smallest; Safari plays it only on chips with an AV1 decoder (A17 Pro, M3 and later).
    case av1
    /// About half of H.264; Safari plays it on practically every Apple device.
    case hevc
    /// The fallback every browser plays.
    case h264

    var suffix: String {
        switch self {
        case .av1: "av1"
        case .hevc: "hevc"
        case .h264: ""
        }
    }

    var type: String {
        switch self {
        case .av1: "video/mp4; codecs=\"av01.0.05M.08\""
        case .hevc: "video/mp4; codecs=\"hvc1\""
        case .h264: "video/mp4"
        }
    }
}

struct SkyVideo: HTML {
    let sky: Sky

    var body: some HTML {
        video(
            .class("sky sky-\(sky.rawValue)"), .init(name: "autoplay", value: nil), .init(name: "muted", value: nil),
            .init(name: "loop", value: nil), .init(name: "playsinline", value: nil),
            .init(name: "preload", value: "auto"), .init(name: "aria-label", value: sky.label)
        ) {
            for format in VideoFormat.allCases {
                source(.src("\(SitePath.video)\(sky.file(format)).mp4"), .init(name: "type", value: format.type))
            }
        }
    }
}

/// The arrow at the bottom of the screen that jumps to the next stop.
/// There is one per stop that has a next one, stacked in the same place; scroll shows only the current one.
struct Arrow: HTML {
    let from: Departure

    private init(from: Departure) {
        self.from = from
    }

    static var all: [Arrow] { Departure.allCases.map(Arrow.init) }

    /// The timeline the arrow follows, and when it shows, as a share of that timeline's range in percent.
    private var timing: (timeline: String, range: String, shown: ClosedRange<Double>) {
        switch from {
        case .sky: (Timeline.intro.name, "contain 0% exit 40%", 0...18)
        case .headline: (Timeline.intro.name, "contain 0% exit 40%", 64...88)
        }
    }

    private var name: String { "go-\(from.stop.id)" }

    static var css: String {
        all.map { arrow in
            let timing = arrow.timing
            let fadeIn = max(timing.shown.lowerBound - 5, 0)
            let fadeOut = min(timing.shown.upperBound + 5, 100)
            let hidden = "--here: 0; visibility: hidden;"
            let visible = "--here: 1; visibility: visible;"
            let before = timing.shown.lowerBound == 0 ? "" : "0%, \(fadeIn)% { \(hidden) } "
            return
                ".\(arrow.name) { animation-name: \(arrow.name); animation-timeline: \(timing.timeline); animation-range: \(timing.range); }\n"
                + "@keyframes \(arrow.name) { \(before)\(timing.shown.lowerBound)%, \(timing.shown.upperBound)% { \(visible) } \(fadeOut)%, 100% { \(hidden) } }"
        }.joined(separator: "\n")
    }

    var body: some HTML {
        a(.class("go \(name)"), .href("#\(from.next.id)"), .init(name: "aria-label", value: "Next")) {
            span(.class("arrow"), .animated(HomeMotion.bob)) {
                HTMLRaw("<svg viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M5 9l7 7 7-7\"/></svg>")
            }
        }
    }
}

/// The brand's tilted geometry, picked once per build.
struct GeometryAngles {
    let primary: Double
    let secondary: Double
    let tertiary: Double

    static var random: GeometryAngles {
        GeometryAngles(primary: .random(in: -7...7), secondary: .random(in: -6...6), tertiary: .random(in: -5...5))
    }

    var css: String {
        String(format: ":root { --ga1: %.1fdeg; --ga2: %.1fdeg; --ga3: %.1fdeg; }", primary, secondary, tertiary)
    }

    /// A tilt of its own for one tag, leaning visibly one way or the other.
    static func tilt<Tag>() -> HTMLAttribute<Tag> {
        let degrees = Double.random(in: 2...6) * (Bool.random() ? 1 : -1)
        return .init(name: "style", value: String(format: "--tilt: %.1fdeg", degrees))
    }
}

@main
struct TurgaiSite {
    static func main() async throws {
        let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appending(path: "Clients/Website", directoryHint: .isDirectory)
        let files = FileManager.default
        if files.fileExists(atPath: output.path) { try files.removeItem(at: output) }
        try files.createDirectory(at: output, withIntermediateDirectories: true)

        let skylark = try Skylark(svg: String(contentsOf: TurgaiBrandAssets.skylark, encoding: .utf8))
        // one set of tilts for the whole site, so both pages lean their stickers and flags the same way
        let angles = GeometryAngles.random
        let patterns = try ["light", "dark"].map {
            PartsTile(theme: $0, drawing: try String(contentsOf: resource("parts-\($0)", "html"), encoding: .utf8))
        }
        let page = LandingPage(
            // the shared brand stylesheet first, then what only the landing page needs
            styles: try siteStyles(root: "") + "\n" + String(contentsOf: resource("story-focus", "css"), encoding: .utf8) + "\n"
                + String(contentsOf: resource("website", "css"), encoding: .utf8),
            field: Field(birdPoints: skylark.points(atLeast: 130)),
            scenes: try StoryScene.all("story") { try String(contentsOf: resource($0, "svg"), encoding: .utf8) },
            world: try StoryScene.all("world") { try String(contentsOf: resource($0, "svg"), encoding: .utf8) },
            servers: try StoryScene.all("servers") { try String(contentsOf: resource($0, "svg"), encoding: .utf8) },
            patterns: patterns,
            skylarkPath: skylark.pathData,
            angles: angles,
            structuredData: try Discovery.structuredData()
        )
        try page.render().write(to: output.appending(path: "index.html"), atomically: true, encoding: .utf8)

        // the tech page: the same brand stylesheet, then its own
        let tech = TechPage(
            styles: try siteStyles(root: "../") + "\n"
                + String(contentsOf: resource("tech", "css"), encoding: .utf8),
            skylarkPath: skylark.pathData,
            scenes: try TechScene.all(patterns) { try String(contentsOf: resource($0, "html"), encoding: .utf8) },
            patterns: patterns,
            logos: try TechLogo.Name.allCases.map {
                TechLogo(name: $0, drawing: try String(contentsOf: resource($0.rawValue, "svg"), encoding: .utf8))
            },
            angles: angles
        )
        if TechPage.isPublished {
            let techFolder = output.appending(path: TechPage.path, directoryHint: .isDirectory)
            try files.createDirectory(at: techFolder, withIntermediateDirectories: true)
            try tech.render().write(to: techFolder.appending(path: "index.html"), atomically: true, encoding: .utf8)
        }

        // the concept: the same brand stylesheet, then the concept's own and each of its pages'
        try ConceptPage.write(
            to: output,
            styles: try siteStyles(root: "../") + "\n"
                + String(contentsOf: resource("concept", "css"), encoding: .utf8) + "\n"
                + ConceptPage.pages.map { try String(contentsOf: resource("concept-\($0.name.slug)", "css"), encoding: .utf8) }
                .joined(separator: "\n"),
            skylarkPath: skylark.pathData,
            angles: angles,
            resource: resource)

        // the design book: written, but not linked or listed, until it's ready to be found
        let book = output.appending(path: DesignBook.path, directoryHint: .isDirectory)
        try files.createDirectory(at: book, withIntermediateDirectories: true)
        let bookStyles = try String(contentsOf: resource("design", "css"), encoding: .utf8)
        try DesignBook.write(to: book, styles: bookStyles)

        try files.createDirectory(
            at: output.appending(path: SitePath.video, directoryHint: .isDirectory), withIntermediateDirectories: true)
        for sky in Sky.allCases {
            for format in VideoFormat.allCases {
                let name = sky.file(format)
                try files.copyItem(
                    at: resource(name, "mp4"), to: output.appending(path: "\(SitePath.video)\(name).mp4"))
            }
        }
        for name in Film.files {
            try files.copyItem(at: resource(name, "mp4"), to: output.appending(path: "\(SitePath.video)\(name).mp4"))
        }
        try files.copyItem(at: resource("film", "jpg"), to: output.appending(path: SitePath.filmPoster))
        for theme in ["light", "dark"] {
            for name in ["parts-\(theme)", "parts-\(theme)-still"] {
                try files.copyItem(at: resource(name, "svg"), to: output.appending(path: SitePath.assets + name + ".svg"))
            }
        }
        try files.copyItem(at: TurgaiBrandAssets.skylark, to: output.appending(path: SitePath.skylark))
        try files.copyItem(at: resource("nextcube", "jpg"), to: output.appending(path: SitePath.nextcube))
        try files.copyItem(at: resource("nextcube", "avif"), to: output.appending(path: SitePath.nextcubeAVIF))
        try skylark.writeIcon(size: 96, to: output.appending(path: "favicon.png"))
        try skylark.writeIcon(size: 180, to: output.appending(path: "apple-touch-icon.png"))
        try Discovery.writeFiles(to: output)
        try await Preview.render(sky: resource(Sky.day.file(.h264), "mp4"), to: output.appending(path: Preview.file))
        try """
        # the only scripts are the one that plays the stories of the home page and How it works, and the one that has only
        # the seen pieces of How it works' story in the page, each allowed by its hash. They're
        # allowed here, not in a rule for /:
        # Cloudflare applies rules in alphabetical order, so one for / comes before this one and can't replace its policy
        /*
          X-Content-Type-Options: nosniff
          Referrer-Policy: strict-origin-when-cross-origin
          Content-Security-Policy: default-src 'none'; script-src '\(StoryPlayer.scriptHash)' '\(TechPage.sceneScriptHash)'; style-src 'self' 'unsafe-inline'; img-src 'self'; media-src 'self'; font-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'
          X-Frame-Options: DENY

        # the concept page runs its one script, the titles and illustrations, allowed by its hash: no other script, anywhere
        /\(ConceptPage.path)*
          ! Content-Security-Policy
          Content-Security-Policy: default-src 'none'; script-src '\(ConceptPage.scriptHash)'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; media-src 'self'; font-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'

        """
        .write(to: output.appending(path: "_headers"), atomically: true, encoding: .utf8)
        // How Cloudflare serves the folder, deployed from it; neither file is served itself, nor the wrangler
        // that GitHub Actions installs into the folder to deploy it.
        try """
        {
          "name": "gentle-star-447a",
          "compatibility_date": "2026-10-06",
          "assets": {
            "directory": "."
          }
        }

        """
        .write(to: output.appending(path: "wrangler.jsonc"), atomically: true, encoding: .utf8)
        try "wrangler.jsonc\n.wrangler\n.assetsignore\nnode_modules\npackage.json\npackage-lock.json\n"
            .write(to: output.appending(path: ".assetsignore"), atomically: true, encoding: .utf8)
        print("Generated \(output.path)")
    }

    /// The public site follows the concept palette without changing the app’s shared stylesheet.
    private static func siteStyles(root: String) throws -> String {
        let brand = try String(contentsOf: TurgaiBrandAssets.stylesheet, encoding: .utf8)
        let site = try String(contentsOf: resource("site", "css"), encoding: .utf8)
        return brand + "\n" + site.replacingOccurrences(of: "@assets/", with: root + SitePath.assets)
    }

    private static func resource(_ name: String, _ ext: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: ext) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return url
    }
}

/// The landing page's opening: the sky, and what Turgai is.
private struct SkyIntro: HTML {
    var body: some HTML {
        section(.class("intro"), .id(Stop.sky.id)) {
            // two small snap points, not the whole intro: a snap area taller than the screen scrolls freely inside
            span(.class("snap"), .init(name: "aria-hidden", value: "true")) {}
            span(.class("snap end"), .id(Stop.headline.id), .init(name: "aria-hidden", value: "true")) {}
            div(.class("stage")) {
                // one video per theme; CSS shows the one that matches, so switching theme needs no reload
                for sky in Sky.allCases { SkyVideo(sky: sky) }
                div(.class("veil")) {}
                div(.class("sky-copy")) {
                    div(.class("sky-words")) {
                        p(.class("sign")) {
                            "An agent harness built on objects"
                            EarlyStage()
                        }
                        h1 {
                            "Turgai extends "
                            Highlight(text: "your product.", seed: 5)
                        }
                        p(.class("sub")) {
                            "Give your product an AI agent. Let it build new features, connect them and keep them running."
                        }
                    }
                    // the room left under the words, which the film fills
                    div(.class("film-room")) { Film() }
                }
            }
        }
    }
}

/// The film that tells what Turgai is, in a minute and a half, beside the words it's for. The page has only its picture:
/// nothing of the film loads until it's played, and then only as far as it's watched.
private struct Film: HTML {
    /// Its files, the smaller first: a browser plays the first it can.
    private static let formats: [(file: String, format: VideoFormat)] = [("film-hevc", .hevc), ("film", .h264)]
    static let files = formats.map(\.file)

    var body: some HTML {
        video(
            .class("film"), .init(name: "controls", value: nil), .init(name: "playsinline", value: nil),
            .init(name: "preload", value: "none"), .init(name: "poster", value: SitePath.filmPoster),
            .init(name: "aria-label", value: "Turgai in a minute and a half: a film")
        ) {
            for (file, format) in Self.formats {
                source(.src("\(SitePath.video)\(file).mp4"), .init(name: "type", value: format.type))
            }
        }
    }
}

/// The landing page's end: the promise, and the way in.
private struct Finale: HTML {
    var body: some HTML {
        section(
            .class("finale"), .id(Stop.closing.id),
            .init(name: "style", value: "view-timeline-name: \(Timeline.closing.name)")
        ) {
            div(.class("finale-main")) {
                EarlyStage()
                p(.class("big")) {
                    "Small bird."
                    br()
                    Highlight(text: "Big possibilities.", seed: 11)
                }
                div(.class("close")) {
                    p(.class("belief")) { "Build with the models you choose. Run Turgai where you choose." }
                    p { "Turgai is in early alpha. Tell us what you’re building." }
                    div(.class("cta")) {
                        a(.class("action leads"), .href(SiteLink.github)) { "View on GitHub" }
                        a(.class("action"), .href("mailto:hello@turg.ai")) { "Write to us" }
                    }
                }
            }
            footer {
                span { "Turgai · Apache 2.0 · early alpha" }
                span { "Turgai means skylark. Video: Pexels." }
            }
        }
    }
}
