import BlinkWeb
import CryptoKit
import Elementary
import Foundation

/// The tech page, at /tech/: what Turgai is made of and how it works, told by one picture that changes as the page is
/// scrolled, then what it rests on and where it stands today. `scripts/ConceptMotion` draws the picture, by the same steps.
struct TechPage: HTMLDocument {
    let styles: String
    let skylarkPath: String
    let scenes: [TechScene]
    /// The pattern under the page's end, going by itself, for each theme.
    let patterns: [PartsTile]
    let logos: [TechLogo]
    let angles: GeometryAngles

    static let path = "tech/"
    /// Whether the site publishes it: its page, its links and its sitemap entry. Off, the build
    /// leaves all three out.
    static let isPublished = true
    static let title = "How Turgai works — a runtime of objects"
    static let description =
        "Turgai is a runtime where agents, their tools and the people using them work together. Every part of it is an object that looks after its own state, and carries on after a crash."

    var title: String { Self.title }
    var lang: String { "en" }

    var head: some HTML {
        meta(.name(.viewport), .content("width=device-width, initial-scale=1, viewport-fit=cover"))
        meta(.name(.description), .content(Self.description))
        meta(.init(name: "property", value: "og:title"), .content(Self.title))
        meta(.init(name: "property", value: "og:description"), .content(Self.description))
        meta(.init(name: "property", value: "og:url"), .content(PageTag.origin + "/" + Self.path))
        meta(.init(name: "property", value: "og:image"), .content("\(PageTag.origin)/\(Preview.file)"))
        link(.init(name: "rel", value: "canonical"), .href(PageTag.origin + "/" + Self.path))
        link(.href("../" + SitePath.skylark), .rel(.icon))
        link(
            .href("../favicon.png"), .rel(.icon), .init(name: "type", value: "image/png"),
            .init(name: "sizes", value: "96x96"))
        link(
            .href("../apple-touch-icon.png"), .init(name: "rel", value: "apple-touch-icon"),
            .init(name: "sizes", value: "180x180"))
        HTMLRaw("<style>\n\(styles)\n\(angles.css)\n\(TechStep.css)\n</style>")
    }

    var body: some HTML {
        header(.class("page-header tech-bar")) {
            a(.href("../"), .class("wordmark"), .init(name: "aria-label", value: "Turgai home")) {
                HTMLRaw(
                    "<svg class=\"mark-bird\" viewBox=\"0 0 1024 1024\" aria-hidden=\"true\"><path fill-rule=\"evenodd\" d=\"\(skylarkPath)\"/></svg>"
                )
                span(.class("wordmark-text")) { "turgai" }
            }
            SiteNav(current: .tech)
        }
        main {
            section(.class("section"), StoryPlayer.story(length: TechStep.length / 1000, pace: 0.45, way: .fading(beyond: 0.3, speed: 0.65))) {
                div(.class("picture"), .init(name: "aria-hidden", value: "true")) {
                    for scene in scenes { scene }
                    div(.class("veil")) {}
                }
                div(.class("steps")) { for step in TechStep.allCases { TechStepText(step: step) } }
            }
            TechEnding(patterns: patterns, logos: logos)
        }
        HTMLRaw("<script>\(StoryPlayer.script)</script>")
        // Has only the pieces of the story that can be seen in the page.
        HTMLRaw("<script>\(SceneScript.source)</script>")
    }

    /// The hash of the script that has only the story's seen pieces in the page, for the site's content security policy.
    static var sceneScriptHash: String {
        "sha256-" + Data(SHA256.hash(data: Data(SceneScript.source.utf8))).base64EncodedString()
    }
}

/// The story's steps, in order: what the picture shows, and for how long.
enum TechStep: CaseIterable {
    case runtime, objects, state, durable, weather, coach, making, talking, spaces, world

    var title: String {
        switch self {
        case .runtime: "This is Turgai, running."
        case .objects: "Every part of it is an object."
        case .state: "An object looks after its own state."
        case .durable: "And it’s durable."
        case .weather: "Weather, for example."
        case .coach: "Coach is an object too."
        case .making: "Coach can make objects."
        case .talking: "They talk the same way."
        case .spaces: "Each space is a world of its own."
        case .world: "One world among many."
        }
    }

    var says: String {
        switch self {
        case .runtime:
            "Turgai is a runtime. It’s where your agents, their tools and the people using them live and work together."
        case .objects:
            "An agent, a space, a conversation, a person, a shopping list. They look different, but they all work the same way."
        case .state:
            "Its state stays inside, and nothing outside can reach in and change it. Others send it a message, and it changes itself."
        case .durable:
            "Every change is saved as it happens. If the server crashes, what’s saved isn’t lost: the object comes back and carries on where it left off."
        case .weather:
            "It knows the temperature and the sky. Ask what it’s like now, and it looks again and answers."
        case .coach:
            "It knows how you train. Ask it to plan your week, and it answers, just as Weather does. Coach is an agent: a model writes its answers. You choose which model, and Coach still knows what you agreed."
        case .making:
            "Ask for something that isn’t there yet, and Coach writes it in Swift. Turgai checks the code before it runs. When a line is wrong, Coach is told why and fixes it. Now Workouts is an object, beside the others."
        case .talking:
            "Objects send each other messages, just as you do. It starts to rain, and Weather says so. Workouts follows Weather, so your run becomes a gym day, and nobody had to ask."
        case .spaces:
            "Objects live in spaces, and nothing reaches from one space into another. When Workouts wants something from outside, like booking the gym, it waits at the edge until you say yes."
        case .world:
            "Turgai runs alongside your app, your website and everything else you use. Each stays what it is, and messages pass between them."
        }
    }

    /// How tall it is where the picture follows the page, in hundredths of a screen: how long its words stay meanwhile. The picture is drawn
    /// for these: a second of `ObjectStory` for each screen, the last of them for the page to arrive at.
    var height: Int {
        switch self {
        case .runtime: 170
        case .objects: 155
        case .state: 160
        case .durable: 275
        case .weather: 164
        case .coach: 221
        case .making: 335
        case .talking: 230
        case .spaces: 390
        case .world: 330
        }
    }

    /// From where to where in the picture it's told, in the picture's seconds, where the page plays it by itself.
    var part: ClosedRange<Double> {
        switch self {
        // Nothing but the pattern moves until then.
        case .runtime: 0.65...0.65
        case .objects: 1.35...2.7
        case .state: 3.4...4.35
        case .durable: 4.45...6.95
        case .weather: 7.2...8.5
        case .coach: 8.84...11
        case .making: 11.09...14.35
        case .talking: 14.75...16.6
        case .spaces: 16.8...20.5
        case .world: 20.6...23.3
        }
    }

    /// How long the picture is, in its own milliseconds.
    static var length: Double { Double((allCases.reduce(0) { $0 + $1.height } - 100) * 10) }

    /// What the page itself does as the story starts, at the moments the picture is drawn for: the pattern comes nearer,
    /// then gives way to the picture's own, and the words' side clears.
    static var css: String {
        func at(_ milliseconds: Int) -> String {
            String(format: "%.3f%%", Double(milliseconds) / length * 100)
        }
        return """
            /* what follows the story does so through a property of its own: Safari moves an opacity or a scale that does
               by itself, apart from the page, and can leave it where the page no longer is */
            @property --here { syntax: "<number>"; inherits: false; initial-value: 1; }
            @property --big { syntax: "<number>"; inherits: false; initial-value: 1; }
            @keyframes nearer {
              0%, \(at(700)) { --big: calc(1 / var(--far)); animation-timing-function: ease-in-out; }
              \(at(1150)) { --big: 1; }
              \(at(1300)) { --big: 1; display: block; }
              \(at(1310)), 100% { --big: 1; display: none; }
            }
            @keyframes come { 0%, \(at(1150)) { --here: 0; } \(at(1300)), 100% { --here: 1; } }
            @keyframes clear { 0%, \(at(350)) { --here: 0; } \(at(700)), 100% { --here: 1; } }
            """
    }
}

private struct TechStepText: HTML {
    let step: TechStep

    var body: some HTML {
        div(.class("step"), .style("--height:\(step.height)svh"), StoryPlayer.shows(step.part)) {
            div(.class("held")) {
                div(.class("words")) {
                    if step == TechStep.allCases.first { h1 { step.title } } else { h2 { step.title } }
                    p { step.says }
                }
            }
        }
    }
}

/// Blink's pattern of parts as a page holds it, a tile, in one theme.
struct PartsTile {
    let theme: String
    let drawing: String

    /// The tile at some places of a grid, across and up or down.
    func tiles(at places: [(x: Int, y: Int)]) -> String {
        places.map { "<div class=\"tile in-\(theme)\" style=\"--x:\($0.x);--y:\($0.y)\">\(drawing)</div>" }.joined()
    }
}

/// The picture for a screen and a theme: the pattern, then the parts it's made of. The page shows the one that fits.
struct TechScene: HTML {
    let screen: String
    let pattern: PartsTile
    /// The pattern's parts once they stand still behind the story, and the story.
    let field: String
    let story: String

    static func all(_ patterns: [PartsTile], _ read: (String) throws -> String) rethrows -> [TechScene] {
        try ["wide", "phone"].flatMap { screen in
            try patterns.map { pattern in
                TechScene(
                    screen: screen, pattern: pattern, field: try read("field-\(screen)-\(pattern.theme)"),
                    story: try read("object-\(screen)-\(pattern.theme)"))
            }
        }
    }

    /// The tiles of the pattern in sight.
    private var places: [(x: Int, y: Int)] {
        (1...3).flatMap { y in (screen == "phone" ? 2...3 : 1...3).map { (x: $0, y: y) } }
    }

    var body: some HTML {
        div(.class("\(screen) \(pattern.theme)")) {
            HTMLRaw("<div class=\"alive\"><i>\(pattern.tiles(at: places))</i></div><div class=\"field\">\(field)</div>")
            div(.class("soft")) {}
            div(.class("wash")) {}
            HTMLRaw(story)
        }
    }
}

/// What Turgai runs with, by its logo.
struct TechLogo: HTML {
    enum Name: String, CaseIterable {
        case ollama, openai, anthropic, googlegemini, telegram, linux

        var label: String {
            switch self {
            case .ollama: "Ollama"
            case .openai: "OpenAI"
            case .anthropic: "Anthropic"
            case .googlegemini: "Gemini"
            case .telegram: "Telegram"
            case .linux: "Linux"
            }
        }
    }

    let name: Name
    let drawing: String

    var body: some HTML {
        li {
            HTMLRaw(drawing)
            span { name.label }
        }
    }
}

/// The page's end, over the pattern again: where the idea is from, what Turgai is built on, and what runs today.
private struct TechEnding: HTML {
    let patterns: [PartsTile]
    let logos: [TechLogo]

    /// Up its left side, and along its bottom.
    private static let places = (0..<6).flatMap { y in (0..<(y == 0 ? 6 : 2)).map { (x: $0, y: y) } }

    var body: some HTML {
        section(.class("ending")) {
            div(.class("ground"), .init(name: "aria-hidden", value: "true")) {
                HTMLRaw(patterns.map { $0.tiles(at: Self.places) }.joined())
            }
            div(.class("part")) {
                h2 { "An old idea that fits models well" }
                div {
                    p {
                        "Objects that keep their own state and send each other messages are older than language models. NeXT built a whole computer around them, and in 1990 Tim Berners-Lee used one to write the first web browser and server in about two months. A model can now put objects together the way those developers did, from a plain request."
                    }
                    HTMLRaw(Self.photo)
                }
            }
            div(.class("part")) {
                h2 { "What it’s built on" }
                ul {
                    li(.class("swift")) {
                        HTMLRaw(Self.swift)
                        strong { "Swift." }
                        " The language itself checks many of the rules: messages are values, and an object’s state stays out of reach."
                    }
                    li {
                        strong { "Distributed actors." }
                        " Each object is one. It has a stable name, wakes when a message arrives, and is called the same way on this machine or another."
                    }
                    li {
                        strong { "Hail." }
                        " Our layer for agents: which model answers, which tools it may use, and what needs a yes first."
                    }
                }
            }
            div(.class("part")) {
                h2 { "What runs today" }
                div {
                    ul { for fact in Self.today { li { fact } } }
                    p(.class("early")) { "Turgai is early, and its APIs and storage still change without notice." }
                    ul(.class("logos")) { for logo in logos { logo } }
                    p(.class("fine")) {
                        "Swift and the Swift logo are trademarks of Apple Inc. The other logos belong to their owners."
                    }
                }
            }
            footer {
                span { "Turgai · Apache 2.0 · early alpha" }
                span { "Turgai means skylark." }
            }
        }
    }

    private static let today = [
        "Turgai runs on your own Mac or Linux server, and we don’t operate a service in between.",
        "Agents write objects in Swift, and Turgai checks the code before it runs.",
        "Every object keeps its own journal and comes back after a restart.",
        "Models from Apple, Ollama, OpenAI, Anthropic and Gemini.",
        "Ways in: the web, a Mac app, Telegram and an API.",
    ]

    private static let photo = """
        <figure class="photo"><picture><source srcset="../\(SitePath.nextcubeAVIF)" type="image/avif"><img src="../\(SitePath.nextcube)" alt="A black NeXTcube computer with its keyboard and mouse" width="1280" height="854" loading="lazy"></picture><figcaption>A NeXTcube, the computer NeXT built around objects. Photo: <a href="https://commons.wikimedia.org/wiki/File:Nextcube_1_(26281984242).jpg">Simon Claessen</a>, <a href="https://creativecommons.org/licenses/by-sa/2.0/">CC BY-SA 2.0</a>, resized.</figcaption></figure>
        """

    private static let swift =
        "<svg viewBox=\"0 0 16 16\" aria-hidden=\"true\"><path fill=\"#f05138\" transform=\"matrix(.351937 0 0 .351937 -1.96558 -2.00601)\" d=\"m46.955 36.578c-.002-.002-.003-.003-.005-.005.066-.223.134-.445.191-.673 2.46-9.799-3.543-21.384-13.701-27.484 4.452 6.035 6.42 13.344 4.671 19.735-.156.571-.343 1.118-.55 1.65-.225-.148-.509-.316-.889-.526 0 0-10.104-6.238-21.055-17.273-.288-.29 5.839 8.757 12.793 16.104-3.276-1.839-12.406-8.482-18.186-13.772.71 1.185 1.555 2.325 2.483 3.423 4.827 6.121 11.121 13.673 18.662 19.473-5.298 3.242-12.785 3.494-20.239.003-1.844-.864-3.577-1.907-5.182-3.091 3.156 5.047 8.015 9.401 13.93 11.943 7.054 3.032 14.068 2.826 19.292.05l-.004.006c.024-.015.054-.031.079-.047.214-.115.427-.232.636-.356 2.51-1.303 7.467-2.625 10.129 2.553.651 1.267 2.036-5.448-3.055-11.713z\"/></svg>"
}
