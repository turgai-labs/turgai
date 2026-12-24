import Elementary
import Foundation

extension Topic {
    static var layers: Topic {
        let shelves = RealThing(
            name: "The 606 on a wall",
            teaches: "Every shelf throws a short, soft shadow onto the wall below it. Deeper things throw more; the flat tracks throw almost none.",
            fact:
                "Where a thing meets the surface its shadow is darkest and sharpest; it fades and softens with distance (Wikipedia: Shadow). One light, from above.",
            sources: [
                Link(title: "Wikipedia: Shadow", url: URL(string: "https://en.wikipedia.org/wiki/Shadow")!),
                Link(title: "Wikipedia: Umbra", url: URL(string: "https://en.wikipedia.org/wiki/Penumbra")!),
                Link(title: "Illinois Physics", url: URL(string: "https://van.physics.illinois.edu/ask/listing/2068")!),
            ],
            photo: Photo(
                file: "texture-606",
                credit: Credit(
                    author: "Vitsoe at English Wikipedia",
                    link: URL(string: "https://commons.wikimedia.org/wiki/File:606-Universal-Shelving-System.jpg"), licence: "CC BY-SA 3.0")))

        return Topic(
            chapter: .layers,
            opening: "What comes to the front?",
            status: "draft 1",
            realThings: [shelves],
            learnings: [
                Learning(lesson: "A shadow says how high a thing stands: darkest and sharpest where it touches, softer with distance."),
                Learning(lesson: "All shadows come from one light."),
                Learning(lesson: "Deeper things throw more shadow; what lies flat throws almost none (the 606 on a wall)."),
            ],
            inTurgai: layersInTurgai,
            open: [
                Section(
                    label: "Not decided",
                    body: Quotes(
                        [
                            "Shadow at night: on the dark ground it barely shows; whether things there need an edge of light instead.",
                            "Whether the Board and the companion can be open together (side by side on a tablet).",
                            "Where notifications from apps sit: in layer 6, or only in the key.",
                            "The lock screen: a layer or a place.",
                        ], plain: true)),
                Section(label: "Looked for and not found", body: Statements(["A second real thing for Layers."], regular: true)),
            ],
            readings: ["Turgai companion identity guide", "Turgai design tokens"]
        )
    }

    private static var layersInTurgai: [Section] {
        [
            Section(
                label: "The question only Turgai has",
                body: HTMLGroup {
                    p(.class("lead")) {
                        "Things from any maker open over each other, and the companion can raise itself at any time. So no maker decides what lies on top: the system keeps a fixed order, and you can always see what is under what."
                    }
                    Quotes([
                        ("“Show what matters now. Put the rest away, within reach.”", "It’s clear"),
                        ("“You always know where you are, and can get anywhere.”", "It’s clear"),
                        ("“It comes to you when the decision is yours, and you can step in at any moment.”", "It works with you"),
                    ])
                    Foot(
                        "Approval prompts and the microphone’s state stay recognisable across every companion look; nothing may imitate them (Turgai companion identity document)."
                    )
                }),
            Section(label: "Shadow says the height", body: ShadowHeights()),
            Section(label: "Proposed: seven layers, bottom to top", body: SevenLayers()),
            Section(label: "Windows on tablet and PC", body: Windows()),
            Section(label: "On a tablet", body: OnATablet()),
            Section(
                label: "What this changes in what we build",
                body: Rules([
                    (
                        "A fixed order",
                        "Seven layers, the same on every device. A maker’s thing can only be on the wall, opened or lifted; it can never put itself higher."
                    ),
                    ("One of each", "One overlay at a time; one decision at a time. A second waits in the key."),
                    (
                        "Windows",
                        "Many at once on tablet and PC, all in layer 3: the one you are in is on top with the lifted shadow, the rest on the wall. A window never covers the bar, an overlay or a decision."
                    ),
                    (
                        "Shadow and glass say the height",
                        "Three shadow heights, one light from above, and glass for overlays: you can tell the layer without being told."
                    ),
                    ("The top is the system’s", "Signals that never change sit above everything, as the companion identity document asks."),
                ])),
        ]
    }
}

/// The three heights a thing can stand at, each a shadow in our ink from one light above: a sharp close one, a soft wide one.
enum ShadowHeight: CaseIterable {
    case onTheWall, lifted, above

    var css: String {
        let ink = "24,44,59"
        return switch self {
        case .onTheWall: "0 1px 1px rgba(\(ink),.10), 0 6px 10px -5px rgba(\(ink),.16)"
        case .lifted: "0 2px 3px rgba(\(ink),.10), 0 18px 26px -10px rgba(\(ink),.24)"
        case .above: "0 3px 6px rgba(\(ink),.10), 0 34px 54px -14px rgba(\(ink),.30)"
        }
    }

    var name: String {
        switch self {
        case .onTheWall: "On the wall"
        case .lifted: "Lifted"
        case .above: "Above"
        }
    }

    var meaning: String {
        switch self {
        case .onTheWall: "A thing in its place on the Board, like a shelf on the 606’s track."
        case .lifted: "Being moved by your finger or by the companion: it stands off the wall."
        case .above: "An overlay, a sheet, a decision: it lies over everything else."
        }
    }
}

private struct ShadowHeights: HTML {
    var body: some HTML {
        div(.class("set")) {
            for (index, height) in ShadowHeight.allCases.enumerated() {
                Figure(title: height.name, text: height.meaning) {
                    div(.class("wall")) {
                        div(.class("wd"), .style("box-shadow:\(height.css);transform:translateY(\(-4 * index)px)")) {
                            span(.class("lb")) { "TRAIN" }
                            b { "12 min" }
                            small { "17:02 · platform 2" }
                        }
                    }
                }
            }
        }
        p(.class("foot")) {
            "One light from above for everything; the shadow is our ink, not black. These three are the only heights; they mark layers 2, 4 and 5 to 7 below. Two shadows each, a close sharp one and a soft wide one, as screens copy a real light ("
            a(.href("https://joshwcomeau.com/css/designing-shadows/")) { "Josh Comeau, Designing shadows" }
            ")."
        }
    }
}

private struct SevenLayers: HTML {
    static let layers: [(name: String, says: String, fill: String)] = [
        ("7 · Signals that never change", "Approval, payment, the microphone. Nothing can cover them, and nothing can look like them.", Tokens.signal500),
        ("6 · Yours to decide", "What the companion brings for your decision. Only one at a time.", Tokens.yellow500),
        ("5 · Overlays", "Board, Apps, the companion: over the app, glass with our tint, the app still visible behind.", Tokens.ink700),
        ("4 · Lifted", "A thing being moved: the lifted shadow.", Tokens.white),
        (
            "3 · Windows",
            "On tablet and PC every app and opened thing is a window; windows stack among themselves, the one you are in on top. On the phone one fills the screen.",
            Tokens.cobalt500
        ),
        ("2 · On the wall", "Things in their place on the Board: the wall shadow.", Tokens.white),
        ("1 · The ground", "The paper or the night; the wallpaper on tablet and PC.", Tokens.paper300),
    ]

    /// The layers as plates seen from the side, the ground at the bottom.
    static var plates: String {
        let drawn = layers.reversed().enumerated().map { index, layer -> String in
            let opacity = layer.fill == Tokens.paper300 ? "1" : ".92"
            return
                "<g transform=\"translate(60 \(440 - index * 58))\"><path d=\"M0 40 L180 0 L360 40 L180 80 Z\" fill=\"\(layer.fill)\" stroke=\"\(Tokens.ink800)\" stroke-opacity=\".25\" fill-opacity=\"\(opacity)\"/><text x=\"380\" y=\"46\" font-family=\"Geist B\" font-weight=\"700\" font-size=\"15\" fill=\"\(Tokens.ink800)\">\(layer.name)</text></g>"
        }.joined()
        return "<svg width=\"700\" height=\"540\" viewBox=\"0 0 700 540\">\(drawn)</svg>"
    }

    var body: some HTML {
        div(.class("set stack")) {
            figure { HTMLRaw(Self.plates) }
            div(.class("aff")) {
                for layer in Self.layers {
                    h3 { layer.name }
                    p { layer.says }
                }
            }
        }
        Foot(
            "The shadows are the three heights above; the glass tint is the one in the design system (7.5 : 1 for white words over anything). The order is the proposal."
        )
    }
}

private struct Windows: HTML {
    static let windows: [(name: String, x: Int, y: Int, width: Int, height: Int)] = [
        ("Notes", 40, 56, 250, 190), ("Trains", 190, 90, 260, 200), ("Photos", 110, 140, 240, 170),
    ]

    /// A desktop with three windows, the one you are in on top.
    struct Desktop: HTML {
        let active: String

        var body: some HTML {
            div(.class("desk")) {
                div(.class("bar")) { "Board  Apps" }
                let order = Windows.windows.filter { $0.name != active } + Windows.windows.filter { $0.name == active }
                for (level, window) in order.enumerated() {
                    let on = window.name == active
                    div(
                        .class(on ? "win on" : "win"),
                        .style(
                            "left:\(window.x)px;top:\(window.y)px;width:\(window.width)px;height:\(window.height)px;z-index:\(level + 1);box-shadow:\((on ? ShadowHeight.lifted : .onTheWall).css)"
                        )
                    ) {
                        div(.class("title")) { window.name }
                        div(.class("line")) {}
                        div(.class("line thin")) {}
                    }
                }
            }
        }
    }

    var body: some HTML {
        div(.class("set")) {
            Figure(title: "Three windows", text: "The one you are in is on top, with the lifted shadow; the others sit lower and quieter.") {
                Desktop(active: "Trains")
            }
            Figure(title: "Click another", text: "It comes to the top. Windows never rise above the bar or the overlays.") { Desktop(active: "Notes") }
        }
        Foot(
            "From Navigation: on tablet and PC open things are regular windows, with a switcher to move between them; wallpaper behind everything. The window shadows are the proposal."
        )
    }
}

private struct OnATablet: HTML {
    /// The tablet with an app open, then the Board over it, then a decision over both.
    struct Screen: HTML {
        let layers: Int

        var body: some HTML {
            div(.class("tab")) {
                div(.class("app")) {
                    div(.class("line")) {}
                    div(.class("line thin")) {}
                }
                div(.class("bar")) { "Board  Apps" }
                if layers >= 1 { div(.class("overlay")) { "Board" } }
                if layers >= 2 {
                    div(.class("decision"), .style("box-shadow:\(ShadowHeight.above.css)")) {
                        "Pay €186?"
                        div(.class("pay")) { "Pay" }
                    }
                }
            }
        }
    }

    var body: some HTML {
        div(.class("set")) {
            Figure(title: "An app, opened", text: "Layer 3, under the bar.") { Screen(layers: 0) }
            Figure(title: "The Board comes over", text: "Layer 5: glass, the app still seen behind.") { Screen(layers: 1) }
            Figure(title: "Something is yours to decide", text: "Layer 6, over the overlay, with the highest shadow.") { Screen(layers: 2) }
        }
    }
}
