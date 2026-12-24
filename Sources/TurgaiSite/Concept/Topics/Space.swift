import Elementary
import Foundation

extension Topic {
    static var space: Topic {
        get throws {
            let skylark = RealThing(
                name: "The skylark",
                teaches: "You find it because of the sky around it. A small thing is seen when it has room, not when it is made louder.",
                fact:
                    "A small bird that sings while hovering high over open land, at about 50 to 100 m, where from the ground it can look like a dot (Wikipedia: Eurasian skylark).",
                sources: [Link(title: "Eurasian skylark", url: URL(string: "https://en.wikipedia.org/wiki/Eurasian_skylark")!)],
                photo: Photo(
                    file: "space-skylark",
                    credit: Credit(
                        author: "hedera.baltica", link: URL(string: "https://commons.wikimedia.org/wiki/File:Singing_in_air_(34400032445).jpg"),
                        licence: "CC BY-SA 2.0")))
            let sky = RealThing(
                name: "The sky",
                teaches:
                    "The open field is part of the picture. Empty room is planned, the way the sky is not what is left over around the bird.",
                fact:
                    "The brand strategy: “A little bird crossing an enormous sky gives the ambition a clear shape.” And: “A small warm point in a broad field.”",
                sources: [],
                photo: Photo(
                    file: "space-steppe",
                    credit: Credit(
                        author: "Ludovic Hirlimann",
                        link: URL(string: "https://commons.wikimedia.org/wiki/File:La_Steppe_-_Flickr_-_lhirlimann.jpg"), licence: "CC BY 2.0")))

            return Topic(
                chapter: .space,
                opening: "Give it room.",
                status: "draft 3",
                realThings: [skylark, sky],
                research: [Section(label: "What the research says", body: SpaceResearch())],
                learnings: [
                    Learning(lesson: "A small thing is seen when it has room around it, not when it is made louder (the skylark).", from: skylark),
                    Learning(lesson: "Empty room is planned. It is part of the picture, not what is left over (the sky).", from: sky),
                    Learning(lesson: "Things close together read as one group, and nearness can overpower colour and shape (NN/g)."),
                    Learning(lesson: "Text with margins around it is understood better, though read a little slower (Chaparro and others, 2004)."),
                    Learning(
                        lesson:
                            "Shrinking for a small screen can destroy the groups, so the steps between groups must hold on every device (NN/g)."
                    ),
                ],
                inTurgai: try spaceInTurgai,
                open: [
                    Section(
                        label: "Not decided",
                        body: Quotes(
                            [
                                "1 and 2 pt are used for hairlines and small nudges (31 times): whether they belong to space at all, or to lines in the shape basic.",
                                "Whether 64 is needed on working screens, or only on posters and opening screens.",
                                "Whether chips stay for what a thing uses, or become a line of words as in the example: chips look pressable (Controls).",
                                "The comment in the design system still says a cell is 63 pt; the formula gives 76.75 on the 375 pt screen.",
                                "Margins on tablet and PC: proposed above from the phone’s proportion (exactly 50 / 59 on the tablet, 110 / 104 on the PC). 96 is new on the scale, used only there. Drawn on the lock screen only, not yet on the Board or opened things.",
                            ], plain: true))
                ],
                readings: [
                    "Turgai brand strategy",
                    "Chaparro, Baker, Shaikh, Hull, Brady: Reading online text, a comparison of four white space layouts (Usability News 6.2, Wichita State, 2004)",
                ]
            )
        }
    }

    private static var spaceInTurgai: [Section] {
        get throws {
            [
                Section(label: "The question only Turgai has", body: SpaceQuestion()),
                Section(label: "Grouping is space", body: GroupingIsSpace()),
                Section(label: "Grouping and focus by space, on a real thing", body: OnARealThing()),
                Section(label: "What the project already has", body: SpaceToday()),
                Section(label: "Proposed: one scale", body: ProposedScale()),
                Section(label: "On things", body: SpaceOnThings()),
                Section(label: "Margins on every device", body: try DeviceMargins()),
                Section(
                    label: "What this changes in what we build",
                    body: Rules([
                        (
                            "The grid places things",
                            "Margin 16, gap 12, four columns; things come only in the four kept sizes. A maker never sets a thing’s position or size."
                        ),
                        (
                            "One scale inside things",
                            "4, 8, 12, 16, 24, 32, 48, 64. A maker chooses from these only, like type roles. 96 is the system’s, for the PC’s margin only."
                        ),
                        (
                            "Design tokens",
                            "Sixteen space values become eight. The eight dropped ones are used 109 times in all; each moves to its nearest neighbour on the scale."
                        ),
                        (
                            "Space groups",
                            "Things that belong together sit close; groups sit apart. The space between groups is at least three times the space inside them: 4 and 8 inside a group, 24 between groups, 32 between parts. No dividers, boxes or headings are added to group what space already groups."
                        ),
                        (
                            "Space focuses",
                            "One thing leads because of the room around it, before colour or a box. A small thing can lead if it has room: the skylark."
                        ),
                        (
                            "Fresh air first",
                            "Take away before adding. A thing gets only the lines it needs; when something new comes in, something goes, or the thing grows. Around text there is always a margin."
                        ),
                        (
                            "The same on every device",
                            "The steps between groups keep their ratios on phone, tablet and PC, so a smaller screen never merges groups that belong apart."
                        ),
                        (
                            "Margins grow with the screen",
                            "The screen’s margin keeps the phone’s proportion: 16 of 375 at the side, 48 of 667 above. Rounded to the scale: tablet 48 at the side and 64 above, PC 96 and 96, the home device the phone’s at x 1.45 (as in Type). Inside the margins the steps stay the same."
                        ),
                        (
                            "Room for what leads",
                            "On the Board the grid places everything, with 12 between things; the thing that leads gets its room by having a whole row to itself (an M or L across all four columns). Inside an opened thing, where there is no grid, the thing that leads gets 48 around it."
                        ),
                    ])),
            ]
        }
    }
}

/// The two studies about space, as the page reads them.
private struct SpaceResearch: HTML {
    var body: some HTML {
        Columns {
            Finding(
                source: "NN/g: Gestalt proximity", finding: "Grouping is space",
                says:
                    "Things close together are seen as one group, and nearness can overpower colour and shape as a cue. Splitting a long form into a few meaningful groups makes it look simpler. Shrinking for small screens can destroy the groups."
            )
            Finding(
                source: "Chaparro et al., Usability News 6.2, 2004", finding: "Fresh air helps reading",
                says:
                    "Text with margins around it was understood better than text without, though read a little slower. The spacing between lines changed what people preferred, not what they understood."
            )
        }
        p(.class("foot")) {
            "Sources: "
            a(.href("https://www.nngroup.com/articles/gestalt-proximity/")) { "nngroup.com/articles/gestalt-proximity" }
            " · Chaparro, Baker, Shaikh, Hull, Brady: Reading online text, a comparison of four white space layouts (Usability News 6.2, Wichita State, 2004). A “20 % better comprehension” figure often quoted for it could not be found in the study."
        }
    }
}

private struct SpaceQuestion: HTML {
    var body: some HTML {
        p(.class("lead")) {
            "Things are made while you use it, by any maker and by the companion. Nobody places them by hand. So space cannot be judged each time: the grid places things, and one short scale spaces what is inside them."
        }
        Columns {
            Column("The principles") {
                Quotes([
                    ("“One thing leads. Give it room and make it bold.”", "It’s clear"),
                    ("“Show what matters now. Put the rest away, within reach.”", "It’s clear"),
                    (
                        "“Every thing says what it can do, and they all connect the same way. So any thing can work with any other.”",
                        "Little things, big possibilities"
                    ),
                ])
            }
            Column("The brand plan") {
                Quotes([
                    "“Build around one clear focal point … Let empty space increase the force of that focal point.”",
                    "“Working screens should carry the same confidence through clear headings, strong actions, and precise spacing.”",
                    "“Canvas: a neutral or lightly sky-tinted background that gives content room.”",
                ])
            }
        }
    }
}

// MARK: - Grouping is space

/// Marks in a row, in groups: so many points between the marks inside a group, so many between groups.
private struct MarkRow: HTML {
    /// Each group's marks, by colour.
    let groups: [[String]]
    let inside: Double
    var between: Double = 0

    var body: some HTML {
        var x = 6.0
        var circles = ""
        for (index, group) in groups.enumerated() {
            if index > 0 { x += between - inside }
            for colour in group {
                circles += "<circle cx=\"\(x.cssNumber)\" cy=\"7\" r=\"6\" fill=\"\(colour)\"/>"
                x += 12 + inside
            }
        }
        let width = x - inside
        return HTMLRaw("<svg width=\"\(width.cssNumber)\" height=\"14\" style=\"display:block\" aria-hidden=\"true\">\(circles)</svg>")
    }
}

/// A short list in groups: each group's heading and its lines, so many points inside a group, so many between.
private struct SpacedList: HTML {
    static let groups: [(String, [String])] = [
        ("Plan", ["4 sessions a week", "Mon · Wed · Fri · Sun"]),
        ("Rules", ["Rest when Mood is “unwell”"]),
        ("History", ["12 changes · undo any"]),
    ]
    let inside: Double
    let between: Double

    var body: some HTML {
        div(.class("spaced-list")) {
            for (index, group) in Self.groups.enumerated() {
                div(.class("head"), .style(index > 0 ? "margin-top:\(between.cssNumber)px" : "")) { group.0 }
                for line in group.1 { div(.class("line"), .style("margin-top:\(inside.cssNumber)px")) { line } }
            }
        }
    }
}

/// A widget with its space drawn in: each gap blue, with its size.
private struct SpacedWidget: HTML {
    enum Part {
        case line(String, style: String)
        /// A gap of so many points, its size written in it or not.
        case gap(Double, shown: Bool = true)
        /// Room: whatever is left over, named "room" or not.
        case room(shown: Bool)
        case week
    }

    let width: Double
    let fill: String
    let parts: [Part]

    var body: some HTML {
        div(.class("spaced"), .style("width:\(width.cssNumber)px;background:\(fill)")) {
            for part in parts {
                switch part {
                case .line(let text, let style): div(.style(style)) { text }
                case .gap(let size, let shown):
                    div(.class("gap"), .style("height:\(size.cssNumber)px")) { if shown { span(.class("ml")) { size.cssNumber } } }
                case .room(let shown): div(.class("gap room")) { if shown { span(.class("ml")) { "room" } } }
                case .week: Marks(marks: Marks.week(done: 2))
                }
            }
        }
    }
}

private struct GroupingIsSpace: HTML {
    static let label = "font:700 14px/20px 'Geist B';letter-spacing:.06em;color:\(Tokens.ink500)"
    static let rest = "font:700 24px/28px 'Geist B';letter-spacing:-.02em"
    static let week = "font:400 14px/20px 'Geist B';color:\(Tokens.ink500)"
    static let trainLabel = "font:700 14px/20px 'Geist B';letter-spacing:.06em;opacity:.75"
    static let trainValue = "font:700 68px/68px 'Geist B';letter-spacing:-.04em"
    static let trainLine = "font:400 14px/20px 'Geist B'"

    var body: some HTML {
        let ink = Array(repeating: "currentColor", count: 4)
        let mixed = ["currentColor", Tokens.cobalt500, "currentColor", Tokens.cobalt500]
        div(.class("gx")) {
            Figure(title: "Even", text: "Twelve marks, the same space between all. Nothing groups and nothing leads.") {
                div(.class("gx-art")) { MarkRow(groups: [ink + ink + ink], inside: 8) }
            }
            Figure(title: "Grouped by space", text: "The same twelve: 4 inside a group, 24 between groups. Three groups, read at once.") {
                div(.class("gx-art")) { MarkRow(groups: [ink, ink, ink], inside: 4, between: 24) }
            }
            Figure(
                title: "Space beats colour",
                text: "Colours alternate, but you still see three groups: nearness wins over colour (NN/g). So colour is free to mean something else."
            ) {
                div(.class("gx-art")) { MarkRow(groups: [mixed, mixed, mixed], inside: 4, between: 24) }
            }
            Figure(title: "Focus by space", text: "The same mark, the same colour, the same size. The one with room around it leads: the skylark.") {
                div(.class("gx-art")) { MarkRow(groups: [ink + ["currentColor", "currentColor"], ["currentColor"]], inside: 4, between: 64) }
            }
        }
        Figures {
            Figure(title: "8 inside, 12 between", text: "Less than twice: the three groups run together into one list.") {
                SpacedList(inside: 8, between: 12)
            }
            Figure(title: "4 inside, 24 between", text: "Six times: three groups, with no box, line or heading. The rule asks for at least three times.") {
                SpacedList(inside: 4, between: 24)
            }
        }
        GroupedWidgets()
        Foot("Proposed: at least three times the space between groups as inside them. Every space in the demos is on the scale (4, 8, 12, 24, 64).")
    }
}

private struct GroupedWidgets: HTML {
    typealias G = GroupingIsSpace

    var body: some HTML {
        Figures {
            Figure(title: "Workout, even", text: "12 between every line: the name, the state and the week float apart from each other.") {
                SpacedWidget(
                    width: 165.5, fill: Tokens.white,
                    parts: [
                        .line("WORKOUT", style: G.label), .gap(12), .line("Rest", style: G.rest), .gap(12),
                        .line("2 of 7 this week", style: G.week), .gap(12), .week,
                    ])
            }
            Figure(
                title: "Workout, grouped",
                text: "What it is (4 inside) at the top; how it stands (8 inside) at the bottom; the room between them groups them."
            ) {
                SpacedWidget(
                    width: 165.5, fill: Tokens.white,
                    parts: [
                        .line("WORKOUT", style: G.label), .gap(4), .line("Rest", style: G.rest), .room(shown: true),
                        .line("2 of 7 this week", style: G.week), .gap(8), .week,
                    ])
            }
            Figure(title: "Train, even", text: "The time sits alone in the middle, as far from its line as from the name.") {
                SpacedWidget(
                    width: 343, fill: Tokens.yellow500,
                    parts: [
                        .line("TRAIN TO CENTRAL", style: G.trainLabel), .room(shown: false), .line("12 min", style: G.trainValue),
                        .room(shown: false), .line("17:02 · platform 2 · leave at 16:50", style: G.trainLine),
                    ])
            }
            Figure(title: "Train, grouped", text: "The time and its line belong together (4); the room above lets the one value lead.") {
                SpacedWidget(
                    width: 343, fill: Tokens.yellow500,
                    parts: [
                        .line("TRAIN TO CENTRAL", style: G.trainLabel), .room(shown: true), .line("12 min", style: G.trainValue),
                        .gap(4), .line("17:02 · platform 2 · leave at 16:50", style: G.trainLine),
                    ])
            }
        }
    }
}

// MARK: - On a real thing

/// The new-object sheet as the refactor draws it, and the same words grouped by space.
private struct OnARealThing: HTML {
    var body: some HTML {
        Figures {
            Figure(
                title: "Now, in the refactor",
                text:
                    "Eight parts, each with its own gap; a heading (USES), three boxes and a sign to group and say what space could. The buttons and the key line sit as far from each other as from the rest."
            ) {
                ConceptImage(file: "space-sheet-now", classes: "sheet-now")
            }
            Figure(
                title: "Grouped by space",
                text:
                    "The same words in three groups: what it is and how it stands · what it does and uses · your decision. 8 inside a group, 24 between, 32 before the decision. The name leads by its room. No heading, boxes or divider."
            ) {
                GroupedSheet()
            }
        }
        Foot(
            "Proposed. The text is the screen’s own, shortened only where a heading and boxes said the same thing. “Edit details” becomes “Edit”; the key line moves under the buttons it stands in for."
        )
    }
}

private struct GroupedSheet: HTML {
    var body: some HTML {
        div(.class("sheet")) {
            div(.style("\(TypeStep.sign.css);color:\(Tokens.ink500)")) { "NEW OBJECT" }
            div(.style("height:4px")) {}
            div(.style(TypeStep.headline.css)) { "Train timetable" }
            div(.style("height:8px")) {}
            div(.class("made")) {
                Marks(marks: [.done, .done, .done, .waiting], waitingStroke: 2.5)
                "Made · yours to decide"
            }
            div(.class("gap"), .style("height:24px")) { span(.class("ml")) { "24" } }
            div(.style(TypeStep.text.css)) { "Departures from your nearest station, filtered by your location and walking time." }
            div(.style("height:8px")) {}
            div(.style("\(TypeStep.small.css);color:\(Tokens.ink500)")) {
                "Uses your location, your walking time and the timetable. "
                u { "Edit" }
            }
            div(.class("gap"), .style("height:32px")) { span(.class("ml")) { "32" } }
            div(.class("buttons")) {
                span { "Cancel" }
                span(.class("primary")) { "Add to board" }
            }
            div(.style("height:8px")) {}
            div(.style("\(TypeStep.small.css);color:\(Tokens.ink500);text-align:center")) { "or rest your finger on the key" }
            i(.class("m top")) {}
            span(.class("ml top")) { "24" }
            i(.class("handle")) {}
        }
    }
}

// MARK: - The scale

/// The space values tokens.css has, how often each is used, and whether the proposed scale keeps it.
private struct SpaceToday: HTML {
    static let values: [(value: Int, uses: Int, kept: Bool)] = [
        (1, 8, false), (2, 23, false), (4, 50, true), (6, 25, false), (8, 72, true), (12, 124, true), (16, 97, true), (20, 24, false),
        (24, 18, true), (28, 8, false), (32, 10, true), (40, 15, false), (48, 5, true), (56, 4, false), (64, 3, true), (72, 2, false),
    ]

    var body: some HTML {
        let most = Double(Self.values.map(\.uses).max() ?? 1)
        Columns {
            Column("How often each of the sixteen spacing values appears") {
                div(.class("use")) {
                    for value in Self.values {
                        span(.class(value.kept ? "" : "off")) { "\(value.value)" }
                        span(.class(value.kept ? "" : "off")) {
                            i(.style("width:\((Double(value.uses) / most * 100).rounded().cssNumber)%")) {}
                        }
                        span(.class(value.kept ? "" : "off")) { "\(value.uses)" }
                    }
                }
            }
            Column("The grid we kept") {
                Quotes(
                    [
                        "Margin 16, gap 12, four columns: a cell is 76.75 pt on the 375 pt screen.", "S (2×2): 165.5 × 165.5 pt",
                        "Slim (4×1): 343 × 76.75 pt", "M (4×2): 343 × 165.5 pt", "L (4×4): 343 × 343 pt",
                    ], plain: true)
                span(.class("src later")) { "And a second scale" }
                p(.class("st-fact")) {
                    "The grid uses a 12 pt gap between columns. A scale that jumps from 8 to 16 pt misses that step."
                }
            }
        }
        Foot(
            "Counts are every use of each value in css/ and screens/, read when this page was built in the design system. Dark bars: on the proposed scale; light: proposed to go."
        )
    }
}

/// The proposed scale: each step drawn at its size, and what it's for.
private struct ProposedScale: HTML {
    static let steps: [(Int, String)] = [
        (4, "Inside a thing: a label and the line it names."),
        (8, "Inside a thing: lines that belong together."),
        (12, "Between things on the Board: the grid’s gap."),
        (16, "Around a thing’s inside, and the screen’s margin."),
        (24, "Between groups inside an opened thing."),
        (32, "Between parts of a screen."),
        (48, "Room around the one thing that leads."),
        (64, "The widest: an opening screen, a brand moment."),
        (96, "Only the PC’s screen margin: the phone’s proportion on a 27-inch screen."),
    ]

    var body: some HTML {
        div(.class("sc")) {
            for (size, use) in Self.steps {
                b { "\(size)" }
                span { i(.style("width:\(size)px")) {} }
                p { use }
            }
        }
        Foot("12 and 16 come from the grid; 4 and 8 are the most used inside things; 24 to 64 are the steps for groups and room. What each is for is the proposal.")
    }
}

// MARK: - On things

/// A box drawn at a place: left, top, width, height.
private struct Box {
    let x: Double, y: Double, width: Double, height: Double

    var style: String { "left:\(x.cssNumber)px;top:\(y.cssNumber)px;width:\(width.cssNumber)px;height:\(height.cssNumber)px" }
}

/// A measure: the space drawn in blue, and its size written at a place.
private struct Measure: HTML {
    let box: Box
    let size: String
    let at: (x: Double, y: Double)

    var body: some HTML {
        i(.class("m"), .style(box.style)) {}
        span(.class("ml"), .style("left:\(at.x.cssNumber)px;top:\(at.y.cssNumber)px")) { size }
    }
}

private struct SpaceOnThings: HTML {
    /// The Board: margin 16, gap 12, an M, a slim and two S.
    static let cells = [
        Box(x: 16, y: 16, width: 343, height: 165.5), Box(x: 16, y: 193.5, width: 343, height: 76.75),
        Box(x: 16, y: 282.25, width: 165.5, height: 165.5), Box(x: 193.5, y: 282.25, width: 165.5, height: 165.5),
    ]
    static let boardMeasures = [
        Measure(box: Box(x: 0, y: 0, width: 16, height: 463.75), size: "16", at: (2, 30)),
        Measure(box: Box(x: 359, y: 0, width: 16, height: 463.75), size: "16", at: (361, 30)),
        Measure(box: Box(x: 16, y: 181.5, width: 343, height: 12), size: "12", at: (180, 182.5)),
        Measure(box: Box(x: 181.5, y: 282.25, width: 12, height: 165.5), size: "12", at: (182.5, 352.25)),
    ]
    static let widgetMeasures = [
        Measure(box: Box(x: 0, y: 0, width: 343, height: 16), size: "16", at: (300, 3)),
        Measure(box: Box(x: 0, y: 36, width: 120, height: 4), size: "4", at: (140, 32)),
        Measure(box: Box(x: 0, y: 149.5, width: 343, height: 16), size: "16", at: (300, 152)),
    ]
    static let roomMeasures = [
        Measure(box: Box(x: 0, y: 36, width: 375, height: 48), size: "48", at: (330, 52)),
        Measure(box: Box(x: 0, y: 152, width: 375, height: 48), size: "48", at: (330, 168)),
    ]

    var body: some HTML {
        Figures {
            Figure(title: "The Board", text: "The grid places things: margin 16, gap 12.") {
                div(.class("board")) {
                    for cell in Self.cells { div(.class("w"), .style(cell.style)) {} }
                    for measure in Self.boardMeasures { measure }
                }
            }
            Figure(title: "Inside a thing", text: "16 around the inside, 4 between a label and what it names.") {
                div(.class("stage")) {
                    div(.class("wd measured")) {
                        span(.class("lb")) { "TRAIN" }
                        b { "12 min" }
                        small { "17:02 · platform 2" }
                        i(.class("m"), .style(Box(x: 0, y: 0, width: 16, height: 165.5).style)) {}
                        for measure in Self.widgetMeasures { measure }
                    }
                }
            }
            Figure(title: "Room for the one that leads", text: "48 around it; the rest keeps the small steps.") {
                div(.class("room-screen")) {
                    div(.style("\(TypeStep.small.css);color:\(Tokens.ink500)")) { "TRIP TO GARMISCH" }
                    div(.style("height:48px")) {}
                    div(.style(TypeStep.hero.css)) { "Pay €186?" }
                    div(.style("height:48px")) {}
                    div(.style(TypeStep.text.css)) { "The 17:02, two seats by the window." }
                    div(.style("height:8px")) {}
                    div(.style(TypeStep.text.css)) { "Three nights, breakfast included." }
                    for measure in Self.roomMeasures { measure }
                }
            }
        }
        Foot(
            "Blue marks the space. Answers “One thing leads. Give it room” and the brand plan’s “let empty space increase the force of that focal point”."
        )
    }
}

/// The lock screen on each device, its margins in blue.
private struct DeviceMargins: HTML {
    let locks: [(LockScreen, String, String)]

    init() throws {
        let valley = LockScreen.Backdrop(file: "lock-valley", cutout: "lock-valley-front", ink: "#143143", clockInk: "#011D2E")
        let lines = ["Wednesday 25 November", "Train in 32 min · rest day"]
        locks = [
            (
                try LockScreen(device: .phone, backdrop: valley, lead: .clock("16:42", stretch: 62), lines: lines, shownWidth: 225),
                "Phone · 375 × 667", "Side 16, above 48."
            ),
            (
                try LockScreen(
                    device: .tablet, backdrop: LockScreen.Backdrop(file: "lock-zugspitze-ridge", ink: "#272F33", clockInk: "#10171B"),
                    lead: .clock("16:42", stretch: 72), lines: lines, shownWidth: 354),
                "Tablet · 1180 × 820", "Side 48, above 64."
            ),
            (
                try LockScreen(
                    device: .pc, backdrop: LockScreen.Backdrop(file: "lock-zugspitze-ridge", ink: "#232A2E", clockInk: "#10171B"),
                    lead: .clock("16:42", stretch: 62), lines: lines, shownWidth: 384),
                "PC · 2560 × 1440", "Side 96, above 96."
            ),
            (
                try LockScreen(
                    device: .home, backdrop: LockScreen.Backdrop(file: "lock-zugspitze-ridge", ink: "#232A2E", clockInk: "#10171B"),
                    lead: .clock("16:42", stretch: 72), lines: lines, shownWidth: 272),
                "Home device · 544 × 544", "Side 23, above 70."
            ),
        ]
    }

    var body: some HTML {
        Figures {
            for (lock, title, text) in locks {
                Figure(title: title, text: text) { MarginsShown(lock: lock) }
            }
        }
        p(.class("foot")) {
            "The lock screen (Navigation) on each device, the margins in blue. The phone’s proportion (4.3 % of the width at the side, 7.2 % of the height above), rounded to the scale. User, 2026-12-13: “spacing for each device should be adopted, especially for PC”. "
            OwnerPhotos()
        }
    }
}
