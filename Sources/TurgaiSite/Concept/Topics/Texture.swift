import Elementary
import Foundation

extension Topic {
    static var texture: Topic {
        let shelves = RealThing(
            name: "The 606 shelving system",
            teaches: "The frame stays plain. Colour comes only with what is placed on it.",
            fact: "Steel shelves powder-coated to a semi-gloss; the tracks are bare anodised aluminium (Vitsœ FAQ).",
            sources: [Link(title: "Vitsœ FAQ", url: URL(string: "https://vitsoe.com/faqs")!)],
            photo: Photo(
                file: "texture-606",
                credit: Credit(
                    author: "Vitsoe at English Wikipedia",
                    link: URL(string: "https://commons.wikimedia.org/wiki/File:606-Universal-Shelving-System.jpg"), licence: "CC BY-SA 3.0")))
        let highlighter = RealThing(
            name: "The highlighter",
            teaches: "It is see-through, so the words stay readable. Mark a lot, and nothing is marked.",
            fact:
                "Fluorescent ink absorbs ultraviolet and gives it back as visible light (West Texas A&M). A review of study techniques rated highlighting “low utility”: the less that is marked, the better (Dunlosky and others, 2013).",
            sources: [
                Link(
                    title: "West Texas A&M",
                    url: URL(string: "https://wtamu.edu/~cbaird/sq/2015/05/15/what-makes-a-fluorescent-highlighter-marker-so-bright/")!),
                Link(
                    title: "APS on Dunlosky et al.",
                    url: URL(string: "https://www.psychologicalscience.org/news/releases/which-study-strategies-make-the-grade.html")!),
            ],
            photo: Photo(file: "texture-highlighter", credit: Credit(author: "Wikimedia Commons", link: nil, licence: "licence not recorded")))

        return Topic(
            chapter: .texture,
            opening: "What can you feel through glass?",
            status: "draft 11",
            realThings: [shelves, highlighter],
            research: [
                Section(
                    label: "Textures on screens, and what each costs",
                    body: HTMLGroup {
                        div(.class("set")) { for swatch in Swatch.all { swatch } }
                        Foot(
                            "Each swatch is drawn live with the technique it names. How it feels and what it costs are from the sources under each. The photo behind the glass is the Bergferien one, its source not recorded."
                        )
                    })
            ],
            learnings: [
                Learning(lesson: "The frame stays plain; colour comes only with what is placed on it (the 606)."),
                Learning(lesson: "A highlight is see-through and marks one thing; mark a lot and nothing is marked (the highlighter)."),
                Learning(
                    lesson:
                        "A screen is always smooth glass, so texture reaches people through the eye and through vibration, nothing else (IEEE Spectrum)."
                ),
                Learning(
                    lesson:
                        "Every screen texture has a cost: glass makes words hard to read, soft raised hides what can be pressed, grain only works very faint."
                ),
            ],
            inTurgai: textureInTurgai,
            open: [
                Section(
                    label: "Not decided",
                    body: HTMLGroup {
                        ul(.class("ql plain")) {
                            li {
                                "Acrylic is parked. The reference is thick, glossy paint with raised edges and a dry, broken end; filters could not make it look real. If it comes back, it needs a 3D render (Blender) of a real stroke, or a licensed scan. Read for it: "
                                SourceNames(Acrylic.read)
                                "."
                            }
                            for line in [
                                "Whether the highlight also marks “now” in Patterns, or only words.",
                                "A yellow widget cannot carry a yellow highlight: which gives way.",
                                "Whether grain belongs anywhere at all, or only in the film and on posters.",
                                "The lock screen: a brand moment or a working screen.",
                                "Which exact vibrations the six cues are. Phones offer different sets; none has been tried on a device.",
                                "Whether a dragged thing gets a shadow, or nothing.",
                                "The Penguin cover’s paper, and the steppe and the sky: not researched yet.",
                            ] {
                                li { line }
                            }
                        }
                    })
            ],
            readings: ["Turgai brand and typography plan", "Turgai companion identity guide", "Turgai design tokens"]
        )
    }

    private static var textureInTurgai: [Section] {
        [
            Section(
                label: "The starting point",
                body: HTMLGroup {
                    p(.class("lead")) {
                        "“Keep textures and additional motifs sparse. Color, type, and geometry should be enough to express the attitude.”"
                    }
                    p(.class("foot")) {
                        "From the Turgai brand and typography plan. And from the research: a screen is always smooth glass. “It’s still glass, and it’s always going to feel kind of cold and kind of hard” (a surface-haptics researcher, "
                        a(.href("https://spectrum.ieee.org/touch-screens-with-feeling")) { "IEEE Spectrum" }
                        "). So texture reaches people through the eye and through vibration, nothing else."
                    }
                }),
            Section(
                label: "The principles texture has to serve",
                body: HTMLGroup {
                    Quotes([
                        ("“Show what matters now. Put the rest away, within reach.”", "It’s clear"),
                        ("“You always know where you are, and can get anywhere: by going there, or by asking for it.”", "It’s clear"),
                        ("“One thing leads. Give it room and make it bold.”", "It’s clear"),
                        ("“Say what a thing really does. A shopping list can stay a shopping list.”", "Ask for it. Keep it."),
                        ("“It comes to you when the decision is yours, and you can step in at any moment.”", "It works with you"),
                        ("“Keep what they shaped. One person’s looks like no one else’s.”", "It’s yours"),
                    ])
                    Foot(
                        "From Turgai’s design principles. The companion identity document adds: “preserve recognizable system cues” and keep “silent use” available (Turgai companion identity guide)."
                    )
                }),
            Section(label: "Highlight: what the highlighter teaches", body: HighlighterTeaches()),
            Section(label: "Highlight, on things", body: HighlightOnThings()),
            Section(label: "Glass, on the Board overlay", body: GlassOverlay()),
            Section(
                label: "Touch",
                body: HTMLGroup {
                    DataTable(head: ["Cue", "When", "How it feels", "Where", "Who can change it"], rows: Cue.all.map(\.row))
                    Foot(
                        "Each cue is tied to a state from Patterns, so the eye and the hand say the same thing. “How it feels” is a proposal; none has been tried on a device. Fixed cues follow Turgai companion identity guide: “preserve recognizable system cues”."
                    )
                }),
            Section(
                label: "The cues, drawn",
                body: HTMLGroup {
                    div(.class("set")) {
                        for cue in Cue.all {
                            Figure(title: cue.name, text: cue.pulses.isEmpty ? "Nothing at all." : "") {
                                div(.class("wv")) { Pulses(pulses: cue.pulses) }
                            }
                        }
                    }
                    Foot(
                        "Each cue as pulses over a third of a second: height is strength, width is length. Proposed; none has been felt on a device."
                    )
                }),
            Section(label: "Where a finger meets a thing", body: FingerMoments()),
            Section(
                label: "What this changes in what we build",
                body: Rules([
                    ("Flat", "Stays the default for every widget and page. The brand plan: colour, type and geometry should be enough."),
                    (
                        "Glass",
                        "Only for what lies over something: the Board, Apps and companion overlays, sheets. Always with the tint already in the design system, which keeps white words readable over anything. Never on a widget."
                    ),
                    (
                        "Highlight",
                        "A straight, see-through band of the palette yellow behind words, with the chisel’s slanted ends; each end of each stroke cut on its own, leaning either way. Only on words in a line of text, one per screen. A thing that leads is marked by its fill instead (Colour: the signal role)."
                    ),
                    (
                        "Glow",
                        "Dropped: it reads as neon. The one thing that leads does so by colour and size alone (Patterns). The focus ring’s glow in the design system goes too."
                    ),
                    ("Grain and overprint", "Not on working screens. At most on brand moments such as an opening screen."),
                    ("Soft raised", "Not used: it hides what can be pressed."),
                    (
                        "Touch",
                        "Six cues, tied to the pattern states. The system’s cues are fixed; the companion’s “done” may be the owner’s; silence is always possible."
                    ),
                ])),
        ]
    }
}

/// Names of sources, each a link, joined by middle dots.
private struct SourceNames: HTML {
    let links: [Link]

    init(_ links: [Link]) { self.links = links }

    var body: some HTML {
        for (index, link) in links.enumerated() {
            if index > 0 { " · " }
            a(.href(link.url.absoluteString)) { link.title }
        }
    }
}

private enum Acrylic {
    static let read = [
        Link(
            title: "Opus",
            url: URL(string: "https://opusartsupplies.com/blogs/blog/whats-the-difference-between-heavy-body-and-fluid-opus-essential-acrylics")!),
        Link(title: "Acrylic gouache", url: URL(string: "https://www.dickblick.com/learning-resources/how-to/acrylic-gouache-vs-traditional-gouache/")!),
        Link(
            title: "Painters Online",
            url: URL(
                string:
                    "https://www.painters-online.co.uk/tips-techniques/acrylic/articles/practising-acrylic-brush-strokes-a-step-by-step-guide")!),
        Link(
            title: "Jackson’s dry brush",
            url: URL(string: "https://www.jacksonsart.com/blog/2025/06/19/dry-brush-painting-technique-for-oil-acrylic-watercolour-and-ink/")!),
        Link(title: "Procreate Handbook", url: URL(string: "https://help.procreate.com/procreate/handbook/brushes/brush-studio-settings")!),
        Link(title: "Apple PencilKit", url: URL(string: "https://developer.apple.com/documentation/pencilkit")!),
        Link(title: "Fons Heijnsbroek on Commons", url: URL(string: "https://commons.wikimedia.org/wiki/User:Fons_Heijnsbroek")!),
    ]
}

// MARK: - Textures on screens

/// A texture drawn live with the technique it names, with what it feels like and what it costs, from the sources named.
private struct Swatch: HTML {
    enum Kind: String { case flat, glass, soft, grain, over }

    let name: String
    let kind: Kind
    let feels: String
    let costs: String
    let sources: [Link]

    static let all = [
        Swatch(name: "Flat", kind: .flat, feels: "Plain and honest: a colour is a colour.", costs: "Can feel sterile.", sources: []),
        Swatch(
            name: "Glass and blur", kind: .glass, feels: "Light and deep; you still see what is behind.",
            costs: "Words get hard to read; Apple added a setting to reduce it.",
            sources: [
                Link(title: "MacRumors", url: URL(string: "https://www.macrumors.com/2025/09/17/ios-26-liquid-glass-critiques/")!),
                Link(
                    title: "RTÉ",
                    url: URL(string: "https://rte.ie/brainstorm/2026/0130/1555904-liquid-glass-apple-design-user-experience-ux-problems-issues/")!),
            ]),
        Swatch(
            name: "Soft raised", kind: .soft, feels: "Soft and pressed, like moulded plastic.", costs: "Buttons do not stand out enough to be seen.",
            sources: [
                Link(title: "Built In", url: URL(string: "https://builtin.com/design-ux/neumorphism-accessibility")!),
                Link(title: "Axess Lab", url: URL(string: "https://axesslab.com/neumorphism/")!),
            ]),
        Swatch(
            name: "Grain", kind: .grain, feels: "Warm and printed, less sterile.",
            costs: "“Warm” is designers’ opinion, not research. Only works very faint.",
            sources: [
                Link(title: "Baymard", url: URL(string: "https://baymard.com/blog/ui-subtle-textures")!),
                Link(title: "Figma", url: URL(string: "https://www.figma.com/resource-library/film-grain/")!),
            ]),
        Swatch(
            name: "Overprint", kind: .over, feels: "Handmade; inks overlap into new colours.", costs: "Small text suffers.",
            sources: [Link(title: "Dribbble", url: URL(string: "https://dribbble.com/stories/2020/03/02/intro-to-risograph")!)]),
    ]

    var body: some HTML {
        figure {
            div(.class("sw \(kind.rawValue)")) {
                switch kind {
                case .flat, .grain: span { "A colour" }
                case .glass: span { "Behind it" }
                case .soft: span { "Press me" }
                case .over:
                    i(.style("left:30px;top:16px;background:\(Tokens.yellow500)")) {}
                    i(.style("left:80px;top:30px;background:\(Tokens.cobalt500)")) {}
                    span { "Overlap" }
                }
            }
            .attributes(.style("background-image:\(ConceptPath.imageSet("photo-garmisch", "jpg"))"), when: kind == .glass)
            figcaption {
                b { name }
                feels
                em { costs }
                i {
                    if sources.isEmpty { "brand plan" } else { SourceNames(sources) }
                }
            }
        }
    }
}

// MARK: - Highlight

/// A highlighter stroke made regular: straight edges, and the chisel's slanted ends, each end cut on its own. It may
/// lean either way, by its own amount, with its corners softened, as no two strokes by hand are alike.
enum HighlightStroke {
    /// The strokes' outlines, in the order they are laid down, drawn by a generator seeded so every build draws the same.
    static func outlines(_ count: Int, seed: UInt64) -> [String] {
        var random = Seeded(state: seed)
        return (0..<count).map { _ in outline(&random) }
    }

    private static func outline(_ random: inout Seeded) -> String {
        // how far the top of each end sits right of its bottom, in em
        func end() -> Double { (Bool.random(using: &random) ? 1 : -1) * Double.random(in: 0.12..<0.38, using: &random) }
        let (left, right) = (end(), end())
        let soften = Double.random(in: 0.05..<0.12, using: &random)
        let (topLeft, bottomLeft) = (max(left, 0), max(-left, 0))
        let (topRight, bottomRight) = (max(-right, 0), max(right, 0))
        func x(_ value: Double) -> String { String(format: "%.3fem", value) }
        func fromRight(_ value: Double) -> String { String(format: "calc(100%% - %.3fem)", value) }
        func y(_ part: Double) -> String { String(format: "%.1f%%", part * 100) }
        let points = [
            (x(topLeft + (bottomLeft - topLeft) * soften), y(soften)), (x(topLeft + soften), y(0)),
            (fromRight(topRight + soften), y(0)), (fromRight(topRight + (bottomRight - topRight) * soften), y(soften)),
            (fromRight(bottomRight + (topRight - bottomRight) * soften), y(1 - soften)), (fromRight(bottomRight + soften), y(1)),
            (x(bottomLeft + soften), y(1)), (x(bottomLeft + (topLeft - bottomLeft) * soften), y(1 - soften)),
        ]
        return "polygon(" + points.map { "\($0.0) \($0.1)" }.joined(separator: ", ") + ")"
    }

    /// SplitMix64: small, and the same on every machine.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}

/// Words behind a highlighter stroke.
private struct Highlighted: HTML {
    let words: String
    let outline: String

    var body: some HTML { span(.class("hl"), .style("--clip:\(outline)")) { words } }
}

private struct HighlighterTeaches: HTML {
    static let bands = zip([470.0, 420, 500, 380], HighlightStroke.outlines(4, seed: 5))

    var body: some HTML {
        Rules([
            ("Early 1960s", "Carter’s Ink sells the first highlighter, the Hi-Liter (Wikipedia, History Cambridge)."),
            (
                "1971",
                "The Stabilo Boss: a chisel tip gives 5 mm to cover a line and 2 mm to underline. Its flattened shape, not its ink, was patented (Stabilo, Plastics le Mag)."
            ),
            (
                "The ink",
                "See-through, so the words stay readable; it builds up where strokes overlap (Zebra). Fluorescent, so it gives back more light than the paper (West Texas A&M)."
            ),
            (
                "Does it help?",
                "A large review of study techniques rated highlighting “low utility”: in most situations it barely helps. The less text highlighted, the better; highlighting a lot pulls attention to separate facts (Dunlosky et al. 2013, via APS)."
            ),
        ])
        p(.class("foot")) {
            "Read: "
            SourceNames([
                Link(title: "Hi-Liter", url: URL(string: "https://en.wikipedia.org/wiki/Hi-Liter")!),
                Link(title: "Stabilo", url: URL(string: "https://www.stabilo.com/us/products/highlighting/")!),
                Link(title: "Zebra", url: URL(string: "https://zebrapen.com/the-ultimate-guide-to-mildliner-highlighters")!),
            ])
            "."
        }
        div(.class("set strokes")) {
            figure {
                ConceptImage(file: "texture-stroke", fallback: "png", classes: "stroke-photo")
                figcaption {
                    b { "A real stroke" }
                    a(.href("https://commons.wikimedia.org/wiki/File:Highlighter_pen_-photocopied_text-9Mar2009.jpg")) {
                        "Highlighter pen, photocopied text (2009)"
                    }
                    ", CC BY 2.0"
                }
            }
            Figure(
                title: "Ours: the stroke made regular",
                text:
                    "Straight edges and the chisel’s slanted ends kept. Each end is cut on its own: it may lean either way, by its own amount, with softened corners, as no two strokes by hand are alike."
            ) {
                div(.class("bands")) {
                    div {
                        for (width, outline) in Self.bands {
                            div(.style("width:\(width.cssNumber)px;clip-path:\(outline)")) {}
                        }
                    }
                }
            }
        }
    }
}

private struct HighlightOnThings: HTML {
    static let marks = HighlightStroke.outlines(7, seed: 11)

    var body: some HTML {
        let marks = Self.marks
        div(.class("set")) {
            Figure(title: "Five highlights", text: "Nothing leads.") {
                div(.class("hp")) {
                    "The train to Garmisch leaves at "
                    Highlighted(words: "17:02", outline: marks[0])
                    " from platform 2. Two seats are "
                    Highlighted(words: "booked", outline: marks[1])
                    ", by the window. The stay is "
                    Highlighted(words: "paid", outline: marks[2])
                    " for three nights, and "
                    Highlighted(words: "breakfast", outline: marks[3])
                    " is included. The companion will "
                    Highlighted(words: "tell you", outline: marks[4])
                    " if the train is late."
                }
            }
            Figure(title: "One", text: "The time is what matters now.") {
                div(.class("hp")) {
                    "The train to Garmisch leaves at "
                    Highlighted(words: "17:02", outline: marks[5])
                    " from platform 2. Two seats are booked, by the window. The stay is paid for three nights, and breakfast is included. The companion will tell you if the train is late."
                }
            }
            Figure(title: "On a widget", text: "The one word that matters, on a plain white thing.") {
                div(.class("ground")) {
                    div(.class("wd"), .style("background:\(Tokens.white)")) {
                        span(.class("lb")) { "TRAIN" }
                        b { Highlighted(words: "12 min", outline: marks[6]) }
                        small { "17:02 · platform 2" }
                    }
                }
            }
        }
        Foot(
            "Answers “One thing leads” and “Show what matters now” (It’s clear). The evidence says the same as the principle: a highlight works only when it is rare."
        )
    }
}

// MARK: - Glass

/// The Board's overlay on glass, over the brightest thing below, at a tint; white words on it, and how well they read.
private struct GlassOverlay: HTML {
    /// The overlay's tint, tokens.css's --bg-overlay without its strength.
    static let tint = (13.0, 20.0, 24.0)

    /// White words on the tint over a white area underneath: the worst case.
    static func contrast(_ strength: Double) -> Double {
        func linear(_ channel: Double) -> Double {
            let c = channel / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let under = [tint.0, tint.1, tint.2].map { $0 * strength + 255 * (1 - strength) }
        let luminance = 0.2126 * linear(under[0]) + 0.7152 * linear(under[1]) + 0.0722 * linear(under[2])
        return 1.05 / (luminance + 0.05)
    }

    var body: some HTML {
        div(.class("set glass")) {
            for (strength, name) in [(0.2, "Clear glass"), (0.45, "Half tint"), (0.72, "The tint we already have")] {
                Figure(
                    title: name,
                    text: "White words on this tint, over the brightest thing below: \(String(format: "%.1f", Self.contrast(strength))) : 1 (4.5 : 1 needed)"
                ) {
                    div(.class("glass-scr")) {
                        div(.class("app"), .style("background-image:\(ConceptPath.imageSet("photo-garmisch", "jpg"))")) {}
                        div(.class("pan"), .style("background:rgba(13,20,24,\(strength.cssNumber))")) {
                            h4 { "Board" }
                            p { "Rest for 3 days" }
                            p { "Train in 12 min" }
                            small { "Changed by the companion · 16:40" }
                        }
                    }
                }
            }
        }
        Foot(
            "The panel uses the glass blur already in the design system. Only the tint changes. Answers “put the rest away, within reach” and “you always know where you are”: the app stays visible behind. The photo behind the glass is the Bergferien one, its source not recorded."
        )
    }
}

// MARK: - Touch

/// A touch cue: when it comes, how it feels, where, who may change it, and its pulses.
private struct Cue {
    /// One pulse: when it starts and how long it lasts, in milliseconds, and how strong it is, from 0 to 1.
    typealias Pulse = (start: Double, length: Double, strength: Double)

    let name: String, when: String, feels: String, place: String, changedBy: String
    let pulses: [Pulse]

    var row: [String] { [name, when, feels, place, changedBy] }

    static let all = [
        Cue(
            name: "A press", when: "Something you pressed took it.", feels: "Light, once.", place: "Every button, every thing you tap.",
            changedBy: "Fixed", pulses: [(40, 14, 0.55)]),
        Cue(
            name: "A step", when: "A value moved one step.", feels: "A tick per step.", place: "Scrolling through times, amounts, a row of marks.",
            changedBy: "Fixed", pulses: (0..<6).map { (40 + 45 * Double($0), 8, 0.3) }),
        Cue(
            name: "Done", when: "The companion finished what you asked.", feels: "Light, once.",
            place: "Patterns: “work under way” reaching the end.", changedBy: "The owner’s companion may give it its own", pulses: [(40, 70, 0.4)]),
        Cue(
            name: "Yours to decide", when: "It comes to you, and the decision is yours.", feels: "Firm, twice.",
            place: "Patterns: “waiting for you”. Nothing else may feel like this.", changedBy: "Fixed", pulses: [(40, 30, 1), (150, 30, 1)]),
        Cue(
            name: "Approval", when: "A payment, a fingerprint, a permission.", feels: "Its own; the same in every companion look.",
            place: "Approvals and authentication.", changedBy: "Fixed: “stay recognizable across packs”",
            pulses: [(40, 16, 0.7), (100, 16, 0.7), (170, 90, 0.8)]),
        Cue(
            name: "Silence", when: "The owner wants none.", feels: "Nothing; the eye and the words still say it all.", place: "Everything above.",
            changedBy: "The owner’s choice", pulses: []),
    ]
}

/// A cue as pulses over a third of a second: height is strength, width is length.
private struct Pulses: HTML {
    let pulses: [Cue.Pulse]
    var width = 320.0
    var height = 70.0

    var body: some HTML {
        let middle = height / 2
        let line =
            "<line x1=\"0\" y1=\"\(middle.cssNumber)\" x2=\"\(width.cssNumber)\" y2=\"\(middle.cssNumber)\" stroke=\"\(Tokens.ink800)\" stroke-opacity=\".25\"/>"
        let bars = pulses.map { pulse -> String in
            let x = pulse.start * width / 320
            let barWidth = max(pulse.length * width / 320, 3)
            let reach = pulse.strength * (middle - 4)
            return
                "<rect x=\"\(x.cssNumber)\" y=\"\((middle - reach).cssNumber)\" width=\"\(barWidth.cssNumber)\" height=\"\((2 * reach).cssNumber)\" rx=\"\((min(barWidth, 2 * reach) / 2).cssNumber)\" fill=\"\(Tokens.ink800)\"/>"
        }.joined()
        HTMLRaw("<svg width=\"\(width.cssNumber)\" height=\"\(height.cssNumber)\">\(line)\(bars)</svg>")
    }
}

/// A thing at true size, where a finger meets it, and below it the cue it gives.
private struct FingerMoment<Thing: HTML>: HTML {
    let title: String
    let text: String
    /// Where the finger is, on the thing; none when the cue comes without a touch.
    let finger: (x: Double, y: Double)?
    let cue: Cue
    let thing: Thing

    init(_ title: String, _ text: String, finger: (x: Double, y: Double)?, cue: Int, @HTMLBuilder thing: () -> Thing) {
        self.title = title
        self.text = text
        self.finger = finger
        self.cue = Cue.all[cue]
        self.thing = thing()
    }

    var body: some HTML {
        Figure(title: title, text: text) {
            div(.class("mo")) {
                thing
                if let finger { i(.class("tp"), .style("left:\(finger.x.cssNumber)px;top:\(finger.y.cssNumber)px")) {} }
            }
            div(.class("wv sm")) { Pulses(pulses: cue.pulses, width: 343, height: 44) }
        }
    }
}

private struct FingerMoments: HTML {
    var body: some HTML {
        div(.class("set")) {
            FingerMoment("A press", "You tap the train. One light pulse as it opens.", finger: (128, 128), cue: 0) {
                div(.class("wd"), .style("background:\(Tokens.white);width:165.5px")) {
                    span(.class("lb")) { "TRAIN" }
                    b { "12 min" }
                    small { "17:02 · platform 2" }
                }
            }
            FingerMoment("A step", "You move through the times. A tick at each one.", finger: (110, 82), cue: 1) {
                div(.class("wd picker"), .style("background:\(Tokens.white)")) {
                    div { "17:02" }
                    div(.class("now")) { "17:32" }
                    div { "18:02" }
                }
            }
            FingerMoment("Done", "Nothing under your finger: it comes when the work ends.", finger: nil, cue: 2) {
                div(.class("wd"), .style("background:\(Tokens.white)")) {
                    span(.class("lb")) { "TRIP TO GARMISCH" }
                    b { "Booked" }
                    small { "5 of 5 · the 17:02, two seats" }
                    div(.class("pt")) { for _ in 0..<5 { i(.class("dot f")) {} } }
                }
            }
            FingerMoment("Yours to decide", "Two firm pulses, and the ring on the screen. Only for this.", finger: nil, cue: 3) {
                div(.class("wd"), .style("background:\(Tokens.white)")) {
                    span(.class("lb")) { "TRIP TO GARMISCH" }
                    b { "Pay €186?" }
                    small { "Step 4 of 5" }
                    div(.class("pt")) {
                        for _ in 0..<3 { i(.class("dot f")) {} }
                        i(.class("dot ring")) { i {} }
                        i(.class("dot o")) {}
                    }
                }
            }
        }
        Foot(
            "Four moments on real things at true size. The ring is where the finger is. Below each, the cue it gives. “Done” and “yours to decide” come without a touch: the thing reaches you."
        )
    }
}
