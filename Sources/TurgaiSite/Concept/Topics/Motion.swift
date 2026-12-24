import BlinkWeb
import Elementary
import Foundation

extension Topic {
    static var motion: Topic {
        let unsplash = { (author: String, page: String) in Credit(author: author, link: URL(string: page), licence: "Unsplash License") }
        let wikipedia = { (title: String, page: String) in Link(title: title, url: URL(string: "https://en.wikipedia.org/wiki/\(page)")!) }
        let drops = RealThing(
            name: "Drops of water",
            teaches: "Two drops become one whole drop, with no seam. What a drop forgets is which part was which.",
            fact:
                "Coalescence is “the process by which two or more droplets, bubbles, or particles merge during contact”. A free drop takes the shape with “the minimum surface area for a given volume” (Wikipedia: Coalescence, Surface tension).",
            sources: [wikipedia("Coalescence (physics)", "Coalescence_(physics)"), wikipedia("Surface tension", "Surface_tension")],
            photo: Photo(
                file: "motion-drops",
                credit: unsplash("Dmitry Tomashek", "https://unsplash.com/photos/rain-drops-on-a-window-with-a-blue-sky-in-the-background-WwgxLGLq1kk")))
        let closer = RealThing(
            name: "A door closer",
            teaches: "It comes back to its place as fast as it can without overshooting. No slam, no bounce.",
            fact:
                "Closers “use oil-filled hydraulic dampers to limit closing speed”. At critical damping a system “returns to equilibrium in the minimum amount of time” (Wikipedia: Door closer, Damping).",
            sources: [wikipedia("Door closer", "Door_closer"), wikipedia("Damping", "Damping")],
            photo: Photo(
                file: "motion-door-closer",
                credit: unsplash("Vidar Nordli-Mathisen", "https://unsplash.com/photos/white-wooden-door-with-silver-door-lever-hMsHf0gdMow")))

        return Topic(
            chapter: .motion,
            opening: "See what changed.",
            status: "draft 1",
            realThings: [drops, closer],
            research: [
                Section(
                    label: "What the research says",
                    body: HTMLGroup {
                        Rules([
                            (
                                "How long",
                                "Most interface motion should take 100 to 500 ms; simple feedback about 100 ms, a larger change 200 to 300 ms; animations are more often too long than too short (Nielsen Norman Group)."
                            ),
                            (
                                "Interruptible",
                                "A fluid interface follows the finger at once and can be caught and redirected mid-way (Apple, Designing Fluid Interfaces, 2018)."
                            ),
                            (
                                "Less motion",
                                "People can ask for less motion; a page should then cut movement to what carries meaning (WCAG 2.3.3, prefers-reduced-motion)."
                            ),
                        ])
                        p(.class("foot")) {
                            "Read: "
                            a(.href("https://www.nngroup.com/articles/animation-duration/")) { "NN/g: animation duration" }
                            " · "
                            a(.href("https://developer.apple.com/videos/play/wwdc2018/803/")) { "Apple: Designing Fluid Interfaces" }
                            " · "
                            a(.href("https://www.w3.org/WAI/WCAG21/Understanding/animation-from-interactions.html")) { "W3C: WCAG 2.3.3" }
                            "."
                        }
                    })
            ],
            learnings: [
                Learning(lesson: "A merge or a split ends in whole forms with no seam; the motion shows one thing.", from: drops),
                Learning(lesson: "A drop forgets what it was made of; a thing must not. The names stay even when the form is one.", from: drops),
                Learning(lesson: "A thing returns to its place as fast as it can without overshooting: no bounce.", from: closer),
                Learning(lesson: "How long a move takes follows how far it goes.", from: closer),
                Learning(lesson: "A change is noticed when it is seen happening, in place (States: the split-flap board)."),
            ],
            inTurgai: motionInTurgai,
            open: [
                Section(
                    label: "Not decided",
                    body: Quotes(
                        [
                            "What colour a thing takes when two things of different colours merge.",
                            "Whether every merge is shown, or only the ones the owner makes.",
                            "Springs or fixed curves: Apple’s fluid interfaces use springs; whether durations become spring settings.",
                            "Whether the film’s rhythm (144 BPM) should inform any timing. Not proposed; noted only.",
                            "Motion on the PC with a mouse: the same, or shorter.",
                        ], plain: true)),
                Section(
                    label: "Looked for and not found",
                    body: Statements(
                        [
                            "When people see one movement as causing another (Michotte’s experiments): the page read is a biography and does not give the conditions. Nothing is claimed."
                        ], regular: true)),
            ],
            readings: []
        )
    }

    private static var motionInTurgai: [Section] {
        [
            Section(
                label: "Design proposal",
                body: Proposals([
                    "Motions are damped springs that never overshoot; the three durations become typical values.",
                    "A merged thing keeps the names of its parts, so it can be split again.",
                ])),
            Section(
                label: "The question only Turgai has",
                body: HTMLGroup {
                    p(.class("lead")) {
                        "Things are made, joined, split and changed while you watch, often by the companion and not by you. Motion is how you see what happened and where a thing came from, so it has to mean the same thing every time, whoever moved it."
                    }
                    Quotes([
                        ("“It does the work, and you can see it working.”", "It works with you"),
                        ("“It comes to you when the decision is yours, and you can step in at any moment.”", "It works with you"),
                        ("“What it did stays on the thing, and can be undone.”", "It works with you"),
                        ("“You always know where you are, and can get anywhere.”", "It’s clear"),
                    ])
                }),
            Section(label: "Fluid: a thing behaves like a drop", body: Fluid()),
            Section(label: "Six motions", body: SixMotions()),
            Section(
                label: "Proposed: three durations",
                body: HTMLGroup {
                    div(.class("tm")) {
                        for duration in Duration.allCases {
                            b { duration.rawValue }
                            span { i(.style("width:\((duration.milliseconds / 5).cssNumber)px")) {} }
                            p { "\(Int(duration.milliseconds)) ms · \(duration.use)" }
                        }
                    }
                    Foot("The 100 to 500 ms range is researched; the three values inside it are the proposal.")
                }),
            Section(
                label: "What this changes in what we build",
                body: Rules([
                    ("Three durations", "150, 250 and 400 ms, all inside the researched 100 to 500. A maker chooses short, medium or long, never a number."),
                    (
                        "Where from, where to",
                        "Everything moves from where it came from and back there: a new thing from the key, an opened thing from its place, an overlay from its edge of the bar."
                    ),
                    ("Always interruptible", "Any motion can be caught by a finger and redirected or stopped (You can step in at any moment)."),
                    ("Less motion", "When the owner asks for less, things fade instead of moving; the edge stops rippling and a word says “working”."),
                    (
                        "The companion moves things the same way",
                        "Its changes use the same motions as yours, so you can tell what changed, not who drew it."
                    ),
                ])),
        ]
    }
}

/// How long a motion takes: one of three, never a number.
private enum Duration: String, CaseIterable {
    case short, medium, long

    var milliseconds: Double {
        switch self {
        case .short: 150
        case .medium: 250
        case .long: 400
        }
    }

    var use: String {
        switch self {
        case .short: "feedback: a press, a lift"
        case .medium: "a thing opens, an overlay comes over"
        case .long: "a thing forms, things merge or split"
        }
    }
}

// MARK: - Fluid

/// A shape in a still frame, on a 320 × 170 canvas: a drop, or a thing with rounded corners, by its centre.
private enum Blob {
    case drop(x: Double, y: Double, radius: Double)
    case thing(x: Double, y: Double, width: Double, height: Double, radius: Double)

    func svg(_ colour: String) -> String {
        switch self {
        case .drop(let x, let y, let radius):
            "<circle cx=\"\(x.cssNumber)\" cy=\"\(y.cssNumber)\" r=\"\(radius.cssNumber)\" fill=\"\(colour)\"/>"
        case .thing(let x, let y, let width, let height, let radius):
            String(
                format: "<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" rx=\"%.1f\" fill=\"%@\"/>", x - width / 2, y - height / 2, width,
                height, radius, colour)
        }
    }
}

/// Things at half their real size: a square S, a wide M, their corner.
private enum Half {
    static let square = 82.75, wide = 171.5, corner = 9.5

    static func square(at x: Double) -> Blob { .thing(x: x, y: 85, width: square, height: square, radius: corner) }
    static func wide(_ width: Double = wide, _ height: Double = square) -> Blob { .thing(x: 160, y: 85, width: width, height: height, radius: corner) }
}

private struct Fluid: HTML {
    static let rows: [(name: String, says: String, colour: String, frames: [[Blob]])] = [
        (
            "Forms", "What you ask for becomes a thing that stays.", Tokens.yellow500,
            [
                [.drop(x: 160, y: 85, radius: 9)], [.drop(x: 160, y: 85, radius: 20)],
                [.thing(x: 160, y: 85, width: 56, height: 56, radius: 20)], [Half.square(at: 160)],
            ]
        ),
        (
            "Merges", "Together they do what none does alone.", Tokens.cobalt500,
            [
                [Half.square(at: 70), Half.square(at: 250)], [Half.square(at: 116), Half.square(at: 204)],
                [Half.square(at: 130), Half.square(at: 190)], [Half.wide()],
            ]
        ),
        (
            "Splits", "What you have grows with what you need.", Tokens.cobalt500,
            [
                [Half.wide()], [Half.square(at: 130), Half.square(at: 190)], [Half.square(at: 116), Half.square(at: 204)],
                [Half.square(at: 70), Half.square(at: 250)],
            ]
        ),
        (
            "Settles", "It does the work, and you can see it working.", Tokens.yellow500,
            [[Half.wide(188.6, 71.2)], [Half.wide(163, 88.5)], [Half.wide(175, 80.3)], [Half.wide()]]
        ),
    ]

    var body: some HTML {
        // the edge of flowing shapes: blurred, then cut sharp
        HTMLRaw(
            "<svg width=\"0\" height=\"0\" style=\"position:absolute\" aria-hidden=\"true\"><defs><filter id=\"goo\" x=\"-20%\" y=\"-40%\" width=\"140%\" height=\"180%\"><feGaussianBlur in=\"SourceGraphic\" stdDeviation=\"9\" result=\"b\"/><feColorMatrix in=\"b\" values=\"1 0 0 0 0  0 1 0 0 0  0 0 1 0 0  0 0 0 24 -11\"/></filter></defs></svg>"
        )
        for row in Self.rows {
            div(.class("fl")) {
                div {
                    b { row.name }
                    p { "“\(row.says)”" }
                }
                div(.class("frames")) {
                    for frame in row.frames {
                        HTMLRaw(
                            "<svg width=\"200\" height=\"106\" viewBox=\"0 0 320 170\"><g filter=\"url(#goo)\">\(frame.map { $0.svg(row.colour) }.joined())</g></svg>"
                        )
                    }
                }
            }
        }
        p(.class("foot")) {
            "Moved here from Texture. Still frames, left to right; real widget sizes at half scale. Edges drawn the way flowing shapes are on screens: blurred, then cut sharp ("
            a(.href("https://en.wikipedia.org/wiki/Metaballs")) { "metaballs" }
            "). Drops merge through a bridge that grows quickly; the same surface tension pulls them apart ("
            a(.href("https://people.maths.bris.ac.uk/~majge/annurev-fluid-121021-044919.pdf")) { "Eggers et al." }
            ")."
        }
    }
}

// MARK: - Six motions

/// A motion, shown as a live loop on a small ground: what moves, from where to where.
private struct Move: HTML {
    enum Kind { case forms, opens, comesOver, lifts, merges, works }

    let name: String
    let text: String
    let kind: Kind
    let duration: String

    var body: some HTML {
        Figure(title: "\(name) · \(duration)", text: text) {
            div(.class("mv")) {
                switch kind {
                case .forms:
                    i(.class("k")) {}
                    HTMLRaw(StudyMotion.forms)
                case .opens:
                    HTMLRaw(StudyMotion.opens)
                case .comesOver:
                    i(.class("t under")) {}
                    i(.class("t over"), .animated(StudyMotion.over)) {}
                case .lifts:
                    HTMLRaw(StudyMotion.lifts)
                case .merges:
                    HTMLRaw(Self.merging)
                case .works:
                    HTMLRaw(
                        "<svg width=\"260\" height=\"200\"><rect x=\"30\" y=\"50\" width=\"200\" height=\"100\" rx=\"12\" fill=\"#fff\" filter=\"url(#rip)\"/></svg>"
                    )
                }
            }
        }
    }

    /// Two things run together like drops, hold, and pull apart.
    static var merging: String {
        let left = MotionGroup.wrap("<rect x=\"20\" y=\"60\" width=\"80\" height=\"80\" rx=\"12\"/>", in: StudyMotion.leftDrop)
        let right = MotionGroup.wrap("<rect x=\"160\" y=\"60\" width=\"80\" height=\"80\" rx=\"12\"/>", in: StudyMotion.rightDrop)
        return """
            <svg width="260" height="200"><defs><filter id="goo-merge"><feGaussianBlur stdDeviation="8"/>
            <feColorMatrix values="1 0 0 0 0 0 1 0 0 0 0 0 1 0 0 0 0 0 24 -11"/></filter></defs>
            <g filter="url(#goo-merge)" fill="\(Tokens.cobalt500)">\(left)\(right)</g></svg>
            """
    }
}

private struct SixMotions: HTML {
    var body: some HTML {
        div(.class("set")) {
            Move(
                name: "Forms", text: "A new thing grows from where it was asked for: the key, or the word you typed.", kind: .forms, duration: "long")
            Move(
                name: "Opens", text: "An opened thing grows from where it sat; closing returns it there.", kind: .opens, duration: "medium")
            Move(
                name: "Comes over", text: "Board, Apps and the companion slide in from their edge of the bar.", kind: .comesOver, duration: "medium")
            Move(
                name: "Lifts", text: "A thing being moved rises to the lifted shadow; put down, it settles.", kind: .lifts, duration: "short")
            Move(
                name: "Merges, splits", text: "Two things join like drops, or one pinches in two (Texture).", kind: .merges, duration: "long")
            Move(
                name: "Works", text: "While the companion works on a thing, only its edge moves; the words stay still (Texture).", kind: .works,
                duration: "loop")
        }
        Foot("Live loops; with less motion asked for, they stand still. The fluid ones come from the Texture page.")
    }
}
