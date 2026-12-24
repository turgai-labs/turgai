import Elementary
import Foundation

extension Topic {
    static var shape: Topic {
        let stop = RealThing(
            name: "A stop sign",
            teaches: "You know it by its outline alone. One outline, one meaning, for everybody.",
            fact:
                "Its “unique eight-sided shape” lets drivers facing the back of the sign know what it is. A 1920s report: “the shape of the sign will indicate what it will mean” (Wikipedia: Stop sign).",
            sources: [
                Link(title: "Stop sign", url: URL(string: "https://en.wikipedia.org/wiki/Stop_sign")!),
                Link(
                    title: "Vienna Convention on Road Signs and Signals",
                    url: URL(string: "https://en.wikipedia.org/wiki/Vienna_Convention_on_Road_Signs_and_Signals")!),
            ],
            photo: Photo(
                file: "shape-stop-sign",
                credit: Credit(
                    author: "Larkin Hammond", link: URL(string: "https://unsplash.com/photos/red-stop-sign-near-palm-tree-lcQa1OQ7Exg"),
                    licence: "Unsplash License")))

        return Topic(
            chapter: .shape,
            opening: "What do you recognise by shape alone?",
            status: "draft 2",
            realThings: [stop],
            learnings: [
                Learning(
                    lesson: "An outline can carry a meaning by itself, but only inside a tiny fixed code that everybody shares.", from: stop),
                Learning(
                    lesson:
                        "So form either stays neutral for every thing, or one reserved outline means one thing everywhere. Free shapes per thing would break both.",
                    from: stop),
            ],
            inTurgai: shapeInTurgai,
            open: [
                Section(
                    label: "What neither says yet",
                    body: Quotes(
                        [
                            "Angled cuts. The plan names them; nothing in the project has one.",
                            "Two sets of corners live side by side: the scale (2 to 24) and the named ones (11, 14, 19, 22, 29…). Whether to keep both.",
                            "Which form a thing takes, and whether its form is part of telling it apart.",
                            "A shape over a shape: the project has shadows for it; the plan does not mention them.",
                            "The asymmetry and the “occasional break in alignment” the plan asks for in compositions: where, if anywhere, on a working screen.",
                        ], plain: true)),
                Section(
                    label: "Looked for and not found",
                    body: Statements(
                        [
                            "A second real thing for Shape. The superellipse was removed: it did not teach anything clear.",
                            "The 606 shelving system’s parts and how they attach: not on the page read (it redirects to the maker’s article).",
                            "A photo of a stop sign from behind.",
                        ], regular: true)),
            ],
            readings: ["Turgai brand and typography plan", "Turgai design tokens", "Corner geometry", "Device specifications"]
        )
    }

    private static var shapeInTurgai: [Section] {
        [
            Section(
                label: "Design proposal",
                body: Proposals([
                    "Decide: form stays neutral for every thing, or one outline is reserved for one meaning everywhere (the angled cut is unused)."
                ])),
            Section(label: "The brand plan’s vocabulary", body: Vocabulary()),
            Section(
                label: "The brand plan on what geometry is for",
                body: HTMLGroup {
                    Quotes([
                        "“Geometry should frame a message, direct attention, or explain structure.”",
                        "“A bar can anchor a heading; a rectangle can give an action presence; a numbered shape can show a workflow sequence.”",
                        "“Decorative forms belong where there is room for them.”",
                        "“Keep textures and additional motifs sparse. Color, type, and geometry should be enough to express the attitude.”",
                        "“In product diagrams, use [points, lines, and arcs] to show actual objects, messages, and relationships. Keep decorative signals distinct from activity and status indicators.”",
                    ])
                    Foot("From the Turgai brand and typography plan.")
                }),
            Section(
                label: "The principles that shape has to serve",
                body: HTMLGroup {
                    Quotes([
                        ("“One thing leads. Give it room and make it bold.”", "It’s clear"),
                        (
                            "“Every thing is itself: its own name and its own state. You can tell things apart at a glance.”",
                            "Ask for it. Keep it."
                        ),
                        (
                            "“Every thing says what it can do, and they all connect the same way. So any thing can work with any other.”",
                            "Little things, big possibilities"
                        ),
                        ("“You can see how a thing stands without opening it.”", "It’s clear"),
                    ])
                    Foot("From Turgai’s design principles.")
                }),
            Section(
                label: "Corners we already have: the scale",
                body: HTMLGroup {
                    Corners(corners: [
                        (2, "radius-xxs"), (4, "radius-xs"), (8, "radius-sm"), (12, "radius-md"), (16, "radius-lg"), (24, "radius-xl"),
                    ])
                    Foot("From Turgai’s design tokens. Every corner is continuous (60 % smoothing), the same curve as the device’s body.")
                }),
            Section(
                label: "Corners we already have: by name",
                body: HTMLGroup {
                    Corners(corners: [
                        (10, "a mark"), (11, "a tile"), (14, "inside a card"), (19, "a card"), (22, "a banner"), (29, "a window"),
                        (39.15, "the screen"),
                    ])
                    Foot(
                        "From Turgai’s design tokens. The screen’s corner comes from the device (6.5 mm). The body has an 8.6 mm corner radius and the key has a 2.2 mm radius."
                    )
                }),
            Section(label: "Lines we already have", body: Lines()),
            Section(label: "Shadows we already have", body: Shadows()),
            Section(
                label: "What this changes in what we build",
                body: Rules([
                    ("A small vocabulary", "Rectangles, bars and circles (brand plan); angled cuts only where a use is found. Nothing else is drawn."),
                    ("One corner curve", "Every corner is continuous (60 % smoothing), the same curve as the device."),
                    (
                        "Corners from the scale",
                        "A thing’s corner comes from the existing scale or the named corners (a card 19, a window 29, the screen 39); a maker never picks a number."
                    ),
                    ("Round ends", "Buttons, chips, the search field and switches have round ends (half their height)."),
                    ("Lines", "1, 2 or 3 pt, in ink; shadows belong to Layers."),
                ])),
        ]
    }
}

/// A shape drawn as an SVG path.
private struct Shape: HTML {
    let width: Double
    let height: Double
    let path: String
    let fill: String

    var body: some HTML {
        HTMLRaw(
            "<svg width=\"\(width.cssNumber)\" height=\"\(height.cssNumber)\" viewBox=\"0 0 \(width.cssNumber) \(height.cssNumber)\" aria-hidden=\"true\"><path d=\"\(path)\" fill=\"\(fill)\"/></svg>"
        )
    }
}

/// The four forms the brand plan names.
private struct Vocabulary: HTML {
    var body: some HTML {
        p(.class("lead")) {
            "“Use a small vocabulary of rectangles, bars, circles, and occasional angled cuts. Repeating a few forms gives the identity a recognizable rhythm.”"
        }
        div(.class("set")) {
            Figure(title: "Rectangle", text: "") {
                Shape(width: 170, height: 110, path: SmoothCorners.path(width: 170, height: 110, radius: 0), fill: "currentColor")
            }
            Figure(title: "Bar", text: "") {
                Shape(width: 170, height: 16, path: SmoothCorners.path(width: 170, height: 16, radius: 0), fill: Tokens.yellow500)
            }
            Figure(title: "Circle", text: "") {
                Shape(width: 110, height: 110, path: SmoothCorners.path(width: 110, height: 110, radius: 55), fill: Tokens.cobalt500)
            }
            Figure(title: "Angled cut", text: "occasional") {
                Shape(width: 150, height: 110, path: "M0 0H150V70L110 110H0Z", fill: "currentColor")
            }
        }
        Foot("From the Turgai brand and typography plan. The drawings only show the four forms it names.")
    }
}

/// Corners, each on a square, with its size and name. The screen's is drawn on a bigger square, as it is bigger.
private struct Corners: HTML {
    let corners: [(radius: Double, name: String)]

    var body: some HTML {
        div(.class("set")) {
            for corner in corners {
                let side = corner.radius > 30 ? 132.0 : 96.0
                Figure(title: "\(corner.radius.cssNumber) pt", text: corner.name) {
                    Shape(width: side, height: side, path: SmoothCorners.path(width: side, height: side, radius: corner.radius), fill: "currentColor")
                }
            }
        }
    }
}

private struct Lines: HTML {
    var body: some HTML {
        div(.class("set lines")) {
            for (weight, name) in [(1, "stroke-thin"), (2, "stroke"), (3, "stroke-bold")] {
                Figure(title: "\(weight) pt", text: name) { div(.class("ln"), .style("height:\(weight)px")) {} }
            }
        }
        Foot("From Turgai’s design tokens.")
    }
}

private struct Shadows: HTML {
    static let shadows = [
        ("shadow-card", "0 1px 2px rgba(24, 44, 59, .08), 0 0 0 1px rgba(24, 44, 59, .04)"),
        ("shadow-sheet", "0 -6px 24px rgba(0, 0, 0, .32)"),
        ("shadow-overlay", "0 12px 32px rgba(0, 0, 0, .35)"),
    ]

    var body: some HTML {
        div(.class("set")) {
            for (name, shadow) in Self.shadows {
                Figure(title: name, text: "") { div(.class("shd"), .style("box-shadow:\(shadow)")) {} }
            }
        }
        Foot("The dark theme’s shadows for a card, a sheet and an overlay, shown on a light background.")
    }
}
