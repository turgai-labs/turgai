import Elementary
import Foundation

extension Topic {
    static var adapting: Topic {
        get throws {
            let unsplash = { (author: String, page: String) in Credit(author: author, link: URL(string: page), licence: "Unsplash License") }
            let front = RealThing(
                name: "A front page",
                teaches: "The editor decides what matters today, before anything is composed. It gets the space it deserves.",
                fact:
                    "Above the fold “reflects a decision, on the part of the editors, that the article is one of the day’s most important” (Wikipedia: Above the fold).",
                sources: [Link(title: "Above the fold", url: URL(string: "https://en.wikipedia.org/wiki/Above_the_fold")!)],
                photo: Photo(
                    file: "adapting-ad-headline",
                    credit: unsplash("Behnam Norouzi", "https://unsplash.com/photos/a-close-up-of-a-newspaper-with-a-black-and-white-photo-ZR8SUdkezO0")))
            let cluster = RealThing(
                name: "A car’s instrument cluster",
                teaches: "A few gauges are always there, in one colour, told apart by form. Lights appear only when something needs you.",
                fact: "A tell-tale “lights only when a fault has already occurred” (Wikipedia: Tell-tale).", sources: [],
                photo: Photo(
                    file: "adapting-dashboard", credit: unsplash("McCarthy Beckan", "https://unsplash.com/photos/black-and-yellow-analog-speedometer-BKM4T2BLlFE")))
            let stadium = RealThing(
                name: "A stadium video board",
                teaches: "The moment takes the big area. The score and the time stay, smaller, in their place at the side.",
                fact:
                    "“Scoreboard in top left corner contains home/away team, goal count, time (optional) and period counter.” (LiveArena, scoreboard graphics).",
                sources: [],
                photo: Photo(
                    file: "adapting-stadium-board",
                    credit: unsplash("Ruben Mavarez", "https://unsplash.com/photos/airplane-flies-past-stadium-screen-during-soccer-game-4MNNnTI06KI")))
            let next = RealThing(
                name: "A NeXT computer",
                teaches: "Everything is built into every machine. So whoever composes for it can count on all of it.",
                fact:
                    "“it is the standard configuration - common to all users - that serves as the prime target for software developers.” Sound is “there for everyone, so developers have the opportunity to feature sound” (NeXT brochure, 1988).",
                sources: [],
                photo: Photo(
                    file: "adapting-next-system",
                    credit: Credit(
                        author: "Rama & Musée Bolo", link: URL(string: "https://commons.wikimedia.org/wiki/File:NEXT_Cube-IMG_7151.jpg"),
                        licence: "CC BY-SA 2.0 fr")))

            return Topic(
                chapter: .adapting,
                opening: "Your photo. Your morning.",
                status: "draft 3 · research · not approved",
                realThings: [front, cluster, stadium, next] + Poster.all.map(\.thing),
                learnings: [
                    Learning(lesson: "Someone decides what matters before anything is composed (the front page)."),
                    Learning(lesson: "What is always there stays quiet and is told apart by form; what needs you appears (the instrument cluster)."),
                    Learning(lesson: "The moment takes the big area, and the time stays in its own place (the stadium board)."),
                    Learning(lesson: "Whoever composes can only count on what every device is sure to have (the NeXT computer)."),
                    Learning(
                        lesson:
                            "A designer composes words and picture together: words on calm ground, type made one with the picture, the picture framed or changed for the words (the four posters)."
                    ),
                    Learning(
                        lesson:
                            "A poster designer places words around a picture. Could a companion do the same for your lock screen?"
                    ),
                ],
                inTurgai: try adaptingInTurgai,
                open: [
                    Section(
                        label: "What is wrong · open",
                        body: HTMLGroup {
                            p(.class("lead")) { "7 of 7 compositions read under 98 % of their letters as drawn. Not passing: none." }
                            Quotes(
                                [
                                    "These seven were composed by the model in this session, looking at each photo. Whether a model does it as well on the device, at runtime, is not tested.",
                                    "The colour is one rule (the strongest colour that reads, from the photo’s hues and their opposite). Whether these are the right colours is a question for Colour.",
                                    "How the model knows what matters to you is not designed here.",
                                    "What others see before you are recognised: the important thing, or only the time. Your call.",
                                    "How consistent it must be: the same thing on the same photo should come out the same.",
                                    "Tablet, PC and home device are not composed yet.",
                                    "The Board drawing is a sketch: the other things are empty cards.",
                                ], plain: true)
                        })
                ],
                readings: []
            )
        }
    }

    private static var adaptingInTurgai: [Section] {
        get throws {
            [
                Section(
                    label: "The question only Turgai has",
                    body: HTMLGroup {
                        p(.class("lead")) {
                            "Things are made at runtime and nobody arranges a screen. Any photo, any words, any moment. Who designs the screen? A template cannot; a designer is not there. The system has to be the designer: decide what matters, and compose it."
                        }
                        Quotes([
                            ("“Fix little, and fix it exactly: the sizes, the type, how things connect.”", "Opens the basics"),
                            ("“Leave everything else to the thing.”", "Opens the basics"),
                            ("“Let them change anything, by hand or by asking.”", "It’s yours"),
                        ])
                    }),
                Section(
                    label: "What only Turgai has",
                    body: HTMLGroup {
                        p(.class("lead")) {
                            "For these seven examples, a model placed the words after looking at each photo. We haven’t tested how well this works live on a device."
                        }
                        Foot(
                            "Other systems put any photo and any words into one template. The poster moves are from our reading of the 200 winners (Pictures)."
                        )
                    }),
                Section(label: "Turgai · it decides how much to say", body: try HowMuchToSay()),
                Section(label: "Turgai · it composes for the photo", body: try ForThePhoto()),
                Section(label: "Turgai · a template against a composition", body: try TemplateAgainstComposition()),
                Section(label: "Turgai · the home screen adapts too · proposed", body: BoardAdapts()),
                Section(
                    label: "Who does what",
                    body: Rules([
                        (
                            "The model composes",
                            "It decides what matters to this person now, picks the form, and places it on this photo: what to say, how big, where, in which colour."
                        ),
                        ("The measure checks", "Every composition is measured on its letters (Pictures). One that does not read is not shown."),
                        (
                            "The owner overrides",
                            "Always show this, never show this, move it, pick another: by hand or by asking. “Let them change anything.”"
                        ),
                        ("Quiet by default", "Most of the time nothing is important enough: the time and the photo."),
                        ("One lead", "One thing leads; the time steps down but never leaves."),
                        (
                            "The time has one place",
                            "When another thing leads, the time sits exactly where it is on the Board: top left, in the status bar’s place (26 from the side, 17 semibold). It never moves with the photo."
                        ),
                    ])),
            ]
        }
    }
}

/// A winning poster, and the move its designer made with the words and the picture.
private struct Poster {
    let file: String, designer: String, year: String, title: String, link: String
    let move: String, did: String

    static let all = [
        Poster(
            file: "adapting-poster-068", designer: "Viktor Briestensky", year: "2025", title: "Oooohhh",
            link: "https://100-beste-plakate.de/plakate/oooohhh/", move: "Words go where the picture is calm.",
            did: "Three small lines, each in a corner on the flat blue, around the face. None crosses it."),
        Poster(
            file: "adapting-poster-149", designer: "Neue Gestaltung", year: "2024", title: "Was ihr wollt, Staatstheater Mainz",
            link: "https://100-beste-plakate.de/plakate/staatstheater-mainz-was-ihr-wollt/", move: "Type and picture are one thing.",
            did: "The title is the necklace: the words are drawn into the portrait."),
        Poster(
            file: "adapting-poster-163", designer: "Nune Hovhannisyan", year: "2024", title: "7th Arab Film Festival Zurich",
            link: "https://100-beste-plakate.de/plakate/7th-arab-film-festival-zurich/", move: "The picture is framed to leave room.",
            did: "The scene sits in the window; the words take the empty asphalt below."),
        Poster(
            file: "adapting-poster-002", designer: "Domeisen, Horrolt, Klarer", year: "2025", title: "Dario Argento, Filmpodium Zürich",
            link: "https://100-beste-plakate.de/plakate/dario-argento-filmpodium-zuerich-2/", move: "The picture is changed for the words.",
            did: "The face is reduced to one red, so black type reads anywhere on it."),
    ]

    var thing: RealThing {
        RealThing(
            name: "Poster · \(designer), \(year)", teaches: move, fact: did,
            sources: file.hasSuffix("068")
                ? [Link(title: "100 Beste Plakate 24 and 25, the winners", url: URL(string: "https://100-beste-plakate.de/")!)] : [],
            photo: Photo(file: file, credit: Credit(author: title, link: URL(string: link), licence: "100 Beste Plakate"), portrait: true))
    }
}

// MARK: - Compositions

/// A lock screen composed for its photo, as a designer would a poster: groups of words placed where the photo has
/// room, the figure filling its group's width, each group in the colour measured to read on that photo.
private struct Composition: HTML {
    /// Where a group sits: from the left or right, from the top or bottom, and how wide it is.
    struct Group {
        enum Item {
            /// The figure: Archivo 800 at 66 %, filling the group's width.
            case figure(String, gap: Double)
            /// Words in Geist bold, at a size.
            case words(String, size: Double, gap: Double)
            /// The time, as the status bar sets it: 17 semibold, tabular.
            case time(String)
        }

        var x: Double? = nil
        var right: Double? = nil
        var y: Double? = nil
        var bottom: Double? = nil
        let width: Double
        let items: [Item]
        let colour: String
    }

    static let (width, height, radius) = (375.0, 667.0, 39.0)
    static let locked = "contrast(.36) saturate(.6) brightness(1.27)"

    let photo: String
    let groups: [Group]
    /// Kept softened, not processed, where the photo has no calm ground.
    var soft = false
    /// Each figure's size, measured to fill its group.
    private let figureSizes: [String: Double]

    init(photo: String, groups: [Group], soft: Bool = false) throws {
        self.photo = photo
        self.groups = groups
        self.soft = soft
        var sizes: [String: Double] = [:]
        for group in groups {
            for case .figure(let text, _) in group.items {
                let advance = try TextFit.advance(of: text, in: .archivo, size: 1, weight: 800, stretch: 66)
                let spaces = Double(text.filter { $0 == " " }.count)
                sizes["\(group.width)|\(text)"] = group.width / (advance - 0.05 * Double(text.count) + 0.08 * spaces)
            }
        }
        figureSizes = sizes
    }

    /// A group of the time, where it sits on the Board: top left, in the status bar's place.
    static func time(_ colour: String) -> Group { Group(x: 26, y: 20.5, width: 90, items: [.time("16:42")], colour: colour) }

    var body: some HTML {
        div(.class("sc"), .style("width:\((Self.width * 0.7).rounded().cssNumber)px;height:\((Self.height * 0.7).rounded().cssNumber)px;border-radius:\((Self.radius * 0.7).rounded().cssNumber)px")) {
            div(.style("transform:scale(.7);transform-origin:0 0")) {
                div(.class("cp")) {
                    div(
                        .class("cp-ph"),
                        .style("background-image:\(ConceptPath.imageSet(photo, "jpg"))\(soft ? ";filter:\(Self.locked)" : "")")
                    ) {}
                    for group in groups { CompositionGroup(group: group, sizes: figureSizes) }
                }
            }
        }
    }
}

private struct CompositionGroup: HTML {
    let group: Composition.Group
    let sizes: [String: Double]

    var body: some HTML {
        let place =
            (group.x.map { "left:\($0.cssNumber)px;" } ?? "right:\((group.right ?? 0).cssNumber)px;text-align:right;")
            + (group.y.map { "top:\($0.cssNumber)px;" } ?? "bottom:\((group.bottom ?? 0).cssNumber)px;")
        div(.class("cp-g"), .style("color:\(group.colour);\(place)width:\(group.width.cssNumber)px")) {
            for item in group.items {
                switch item {
                case .figure(let text, let gap):
                    div(
                        .class("cp-fig"),
                        .style("font-size:\((sizes["\(group.width)|\(text)"] ?? 100).rounded(to: 2).cssNumber)px;margin-top:\(gap.cssNumber)px")
                    ) { text }
                case .words(let text, let size, let gap):
                    div(.class("cp-b"), .style("font-size:\(size.cssNumber)px;margin-top:\(gap.cssNumber)px")) { text }
                case .time(let text):
                    div(.class("cp-b cp-time")) { text }
                }
            }
        }
    }
}

private enum Compositions {
    static let name = "Train to Garmisch", line = "Platform 2 · leaves 17:02"

    static func leading(_ first: String, _ second: String) -> [Composition.Group] {
        [
            Composition.time(first),
            Composition.Group(
                x: 16, y: 69, width: 343,
                items: [.words(name, size: 34, gap: 0), .figure("32 min", gap: 16), .words(line, size: 24, gap: 24)], colour: second),
        ]
    }

    static func quiet() throws -> Composition {
        try Composition(photo: "lock-eibsee", groups: [Composition.Group(x: 16, y: 48, width: 343, items: [.figure("16:42", gap: 0)], colour: "#8C0453")])
    }

    static func know() throws -> Composition {
        try Composition(
            photo: "lock-eibsee",
            groups: [
                Composition.Group(
                    x: 16, y: 48, width: 343, items: [.figure("16:42", gap: 0), .words("Train 17:02", size: 34, gap: 24)], colour: "#8C0453")
            ])
    }

    static func important() throws -> Composition { try Composition(photo: "lock-eibsee", groups: leading("#8C0453", "#600237")) }
    static func valley() throws -> Composition { try Composition(photo: "lock-valley", groups: leading("#91FF50", "#1B3C05")) }

    static func sunset() throws -> Composition {
        try Composition(
            photo: "lock-munich-sunset",
            groups: [
                Composition.time("#FFD340"),
                Composition.Group(
                    x: 16, y: 69, width: 215,
                    items: [.words(name, size: 24, gap: 0), .figure("32 min", gap: 14), .words("Platform 2", size: 20, gap: 16)], colour: "#021A4D"),
            ])
    }

    static func ridge() throws -> Composition {
        try Composition(
            photo: "lock-zugspitze-ridge",
            groups: [
                Composition.time("#753B07"),
                Composition.Group(
                    x: 16, bottom: 40, width: 300, items: [.figure("32 min", gap: 0), .words("Train to Garmisch · platform 2", size: 20, gap: 18)],
                    colour: "#FFD340"),
            ])
    }

    static func street() throws -> Composition {
        try Composition(
            photo: "lock-frauenkirche-street",
            groups: [
                Composition.time(Tokens.ink800),
                Composition.Group(x: 56, y: 64, width: 250, items: [.words(name, size: 24, gap: 0), .figure("32 min", gap: 14)], colour: Tokens.ink800),
            ], soft: true)
    }
}

private struct HowMuchToSay: HTML {
    let screens: [(Composition, String, String)]

    init() throws {
        screens = [
            (try Compositions.quiet(), "Nothing needs you", "The time, in the sky, and the photo."),
            (try Compositions.know(), "Worth knowing", "One second level, big enough to read, still in the sky."),
            (try Compositions.important(), "Important", "The train leads. The time goes to where it is on the Board: the top left."),
        ]
    }

    var body: some HTML {
        p(.class("lead")) { "The same photo, three afternoons. What matters decides who leads: the time, or the thing." }
        div(.class("row")) { for (screen, title, text) in screens { Figure(title: title, text: text) { screen } } }
        Foot(
            "No fixed subtitle: a second level appears only when there is something worth knowing, at a size that reads (34 bold, not 24 regular). Colours are taken from the photo: its own hues and their opposite, at full strength, the strongest that reads."
        )
    }
}

private struct ForThePhoto: HTML {
    let screens: [(Composition, String, String)]

    init() throws {
        screens = [
            (try Compositions.valley(), "An empty sky", "A wide empty sky: the train takes it at full width."),
            (try Compositions.sunset(), "A spire in the sky", "The spire cuts the sky: the train stays left of it and says less."),
            (try Compositions.ridge(), "A mountain at the top", "The mountain fills the top: the train goes down onto the dark forest."),
            (
                try Compositions.street(), "A gap between walls",
                "No calm ground anywhere: the train is sized to the gap of sky, and the photo stays softened under it."
            ),
        ]
    }

    var body: some HTML {
        p(.class("lead")) { "The same train on four photos. Each is placed for that picture; none is a template." }
        div(.class("row")) { for (screen, title, text) in screens { Figure(title: title, text: text) { screen } } }
        p(.class("foot")) {
            "Placed by the model looking at each photo at the phone’s crop; then measured on the letters at 3 : 1. The last photo has no calm ground, so it stays softened (States: not processed) under the words. "
            OwnerPhotos()
        }
    }
}

private struct TemplateAgainstComposition: HTML {
    let template: LockScreen
    let composed: Composition

    init() throws {
        template = try LockScreen(
            device: .phone, backdrop: LockScreen.Backdrop(file: "lock-munich-sunset", ink: "#1B150A", clockInk: "#1B150A"),
            lead: .clock("16:42", stretch: 72), lines: ["Wednesday 25 November", "Train in 32 min · rest day"], shownWidth: 262.5)
        composed = try Compositions.sunset()
    }

    var body: some HTML {
        p(.class("lead")) {
            "The same photo and the same train. Left, the fixed layout: clock, then a thin line across the roofs. Right, composed."
        }
        div(.class("row")) {
            Figure(title: "Template", text: "Both read by the measure; this one puts the news in the smallest type, on the busiest part.") { template }
            Figure(title: "Composed", text: "The news leads, beside the spire; the time steps aside.") { composed }
        }
    }
}

// MARK: - The Board

/// The Board, sketched: the train among the owner's things, at the size its moment gives it.
private struct BoardSketch: HTML {
    let rows: Int
    let line: String
    let leads: Bool

    static let others = [("Workout", "3 of 7", 4, 2), ("Shopping", "4 left", 2, 2), ("Battery", "82 %", 2, 2), ("Calendar", "Dinner 19:30", 4, 1)]

    var body: some HTML {
        div(.class("sc"), .style("width:263px;height:467px;border-radius:27px")) {
            div(.style("transform:scale(.7);transform-origin:0 0")) {
                div(.class("bd")) {
                    div(.class("bd-nav")) {
                        "Board"
                        span { "Apps" }
                    }
                    div(.class("bd-g")) {
                        if leads {
                            div(.class("bd-c lead"), .style("grid-column:span 4;grid-row:span \(rows)")) {
                                "Train to Garmisch"
                                div(.class("n")) { "32 min" }
                                line
                            }
                        } else {
                            div(.class("bd-c"), .style("grid-column:span 4;grid-row:span \(rows)")) {
                                "Train to Garmisch"
                                small { line }
                            }
                        }
                        for (name, value, width, height) in Self.others {
                            div(.class("bd-c"), .style("grid-column:span \(width);grid-row:span \(height)")) {
                                name
                                small { value }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct BoardAdapts: HTML {
    var body: some HTML {
        p(.class("lead")) { "The same judgement on the Board: the thing that matters grows, and gives the room back after." }
        div(.class("row")) {
            Figure(title: "Nothing needs you", text: "The train is a line among your things.") { BoardSketch(rows: 1, line: "17:02", leads: false) }
            Figure(title: "Worth knowing", text: "It grows one size and counts down.") {
                BoardSketch(rows: 2, line: "1 h 12 min · platform 2", leads: false)
            }
            Figure(title: "Important", text: "It takes the top of the Board, in the signal colours; the rest wait below.") {
                BoardSketch(rows: 4, line: "Platform 2 · leaves 17:02", leads: true)
            }
        }
        Foot(
            "Sizes from the grid (Slim 4×1, M 4×2, L 4×4). Proposed: the train stays where you put it and only grows; the others keep their order and move down. Whether it may also move up from lower on the Board is open."
        )
    }
}
