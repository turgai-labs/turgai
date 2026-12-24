import BlinkWeb
import Elementary
import Foundation

extension Topic {
    static var states: Topic {
        get throws {
            let clock = RealThing(
                name: "The Swiss railway clock",
                teaches: "One hand runs to show it is live, then waits at the top for the signal from the other side.",
                fact:
                    "A master clock sends an impulse at each full minute, and only that moves the minute hand. The second hand goes round in about 58.5 seconds, pauses at the top, and starts again when the impulse arrives (Hans Hilfiker, 1944).",
                sources: [],
                photo: Photo(
                    file: "states-clock",
                    credit: Credit(
                        author: "JuergenG, modified by Rainer Z", link: URL(string: "https://commons.wikimedia.org/wiki/File:BahnhofsuhrZuerich_RZ.jpg"),
                        licence: "CC BY-SA 3.0")))
            let board = RealThing(
                name: "The split-flap board",
                teaches: "A frame of positions that never changes. Each one changes on its own, in view, and you hear it.",
                fact:
                    "Its “distinct metallic flapping sound draws attention when the information is updated”. It needs little or no power while nothing changes, so it goes on showing what it last showed (Wikipedia: Split-flap display).",
                sources: [],
                photo: Photo(
                    file: "states-solari",
                    credit: Credit(
                        author: "Bahnfrend",
                        link: URL(string: "https://commons.wikimedia.org/wiki/File:Split-flap_display,_Singapore_Changi,_2018_(01).jpg"),
                        licence: "CC BY-SA 4.0")))
            let sx70 = RealThing(
                name: "The Polaroid SX-70 print",
                teaches: "It is handed over whole, in its place and size, before you can see what is in it.",
                fact:
                    "Polaroid, 1972: the picture develops “without any intervention from the photographer”. Under the screen that darkens it, “the photo is already fully developed”.",
                sources: [],
                photo: Photo(
                    file: "states-sx70",
                    credit: Credit(
                        author: "Thomas Backa", link: URL(string: "https://commons.wikimedia.org/wiki/File:Polaroid_SX-70_(4462345243).jpg"),
                        licence: "CC0")))

            return Topic(
                chapter: .states,
                opening: "What changes when your train is late?",
                status: "draft 12 · research · not approved",
                realThings: [clock, board, sx70],
                research: [
                    Section(label: "What stays · Kahneman, Treisman and Gibbs, 1992", body: WhatStaysStudy()),
                    Section(label: "How you see it change · Rensink, O’Regan and Clark, 1997", body: ChangeBlindnessStudy()),
                ],
                learnings: [
                    Learning(lesson: "A local part that runs shows a thing is live, and waits in a known place for the other side (the railway clock)."),
                    Learning(lesson: "What stays is the frame: its place and its positions. What changes is one part at a time, in view (the split-flap board)."),
                    Learning(lesson: "A thing can be here whole, in its place and size, before you can see what is in it (the SX-70 print)."),
                    Learning(
                        lesson:
                            "A thing stays the same thing by keeping its place and moving without a break, not by keeping its look (Kahneman, Treisman and Gibbs, 1992)."
                    ),
                    Learning(lesson: "A change you do not see happening is missed (Rensink, O’Regan and Clark, 1997)."),
                    Learning(lesson: "None of the three shows “not live”: a stopped clock and a board without updates both look current."),
                ],
                inTurgai: try statesInTurgai,
                open: [
                    Section(label: "The states you named, as tests", body: StateTests()),
                    Section(label: "Not decided, not answered, not checked", body: StatesOpen()),
                ],
                readings: []
            )
        }
    }

    private static var statesInTurgai: [Section] {
        get throws {
            [
                Section(label: "The question only Turgai has", body: StatesQuestion()),
                Section(label: "What stays, on a thing", body: WhatStaysOnAThing()),
                Section(label: "What changes: the parts of the form, each on its own", body: PartsOfTheForm()),
                Section(label: "Before it has anything to show", body: BeforeAnything()),
                Section(label: "Not live: the one thing no model solves", body: NotLive()),
                Section(label: "One thing, taken through its states", body: OneThing()),
                Section(label: "At a glance · one thing, three sizes", body: try AtAGlance()),
            ] + NotProcessed.sections + [
                Section(label: "What the project already has", body: StatesToday()),
                Section(label: "Proposed", body: StatesProposed()),
                Section(
                    label: "What this would change in what we build",
                    body: Rules([
                        (
                            "A face is a form with parts",
                            "A maker gives a thing a form and names its parts and states. A maker never draws a screen, a kept tone or an edge: those are the system’s, the same on every thing."
                        ),
                        (
                            "“Nothing yet” is the form itself",
                            "An empty thing is its form, untouched. It has no screen, so it cannot be taken for a thing still coming."
                        ),
                        (
                            "“Coming” is a screen, not a skeleton",
                            "No grey bars in the shape of content, and no spinner. The thing is there; its content is covered."
                        ),
                        (
                            "Stopping is a state",
                            "A moving edge that stops says the other side went quiet. With less motion asked for, a word has to say both (Motion)."
                        ),
                        ("Words say what a picture cannot", "Who, why, since when. They are not the state."),
                        (
                            "Not processed",
                            "A state any thing or picture can be in: there, but not yet yours to open. The lock screen’s photo while locked; a private thing on a shared screen when the person is not recognised (HomeView shows a generic screen to anyone it does not recognise); a picture held back until you open it."
                        ),
                        (
                            "At a glance",
                            "Every thing gets the three glance sizes without drawing anything. A maker supplies name, value, face form and state; the lock screen, the key and the home device use the same three (Navigation)."
                        ),
                    ])),
            ]
        }
    }
}

private let screenTone = Tokens.paper300

// MARK: - The two studies, live

/// A tile on a two by two board; one of them changes its ground, its colour and its words, or moves.
private struct WhatStaysStudy: HTML {
    var body: some HTML {
        div(.class("ev")) {
            div {
                p(.class("rule")) { "Place and continuity carry identity" }
                p(.class("q")) {
                    "The dial, the frame of flaps and the white border each hold one place and one size while everything inside them changes. A study says why that works: people treat something as the same object when it stays where it was or moves there without a break, even when what it shows has changed. Where only the look matched, several studies found no such effect."
                }
            }
            div(.class("set")) {
                Figure(title: "Same place, everything else changes", text: "Its ground, its colour and its words all change. You still see one thing.") {
                    div(.class("g22")) {
                        div(.class("tl")) {}
                        div(.class("tl chg")) {
                            i(.class("tile-yellow"), .animated(StudyMotion.yellow)) {}
                            i(.class("tile-ink"), .animated(StudyMotion.ink)) {}
                            span(.class("w w1"), .animated(StudyMotion.word)) { "Rest" }
                            span(.class("w w2"), .animated(StudyMotion.word)) { "3 km" }
                            span(.class("w w3"), .animated(StudyMotion.word)) { "Done" }
                        }
                        div(.class("tl")) {}
                        div(.class("tl")) {}
                    }
                }
                Figure(
                    title: "Same look, the place jumps",
                    text: "Nothing about it changes but where it is. It reads as one thing going and another coming."
                ) { MovingTile(motion: "jump") }
                Figure(title: "Same look, the place moves", text: "The same change of place, travelled. It is one thing again.") {
                    MovingTile(motion: "glide")
                }
            }
        }
        Foot("Live. The drawings show the finding; they are not the experiment, and nobody has been tested on them.")
    }
}

private struct MovingTile: HTML {
    let motion: String

    var body: some HTML {
        div(.class("g22 rel")) {
            for _ in 0..<4 { div(.class("tl")) {} }
            div(.class("tl \(motion)"), .animated(motion == "jump" ? StudyMotion.jump : StudyMotion.glide)) { span(.class("w")) { "Rest" } }
        }
    }
}

/// Nine weeks; one of them moves on by two days, across a blank, in view, or across a blank and marked.
private struct ChangeBlindnessStudy: HTML {
    var body: some HTML {
        div(.class("ev")) {
            div {
                p(.class("rule")) { "A change you do not see happening is missed" }
                p(.class("q")) {
                    "A flap cannot skip: you see it turn, and you hear it. A study says what is lost otherwise: when a brief blank separates two pictures, even large changes become hard to find. Normally the small motion at the moment of change is what draws the eye."
                }
            }
            div(.class("set")) {
                Figure(
                    title: "The change happens across a gap",
                    text: "One of the nine weeks moves on by two days, while the screen is away for a moment. Try to find which."
                ) { NineWeeks(kind: "cut") }
                Figure(title: "The change happens in view", text: "The same change, taking 250 ms on the screen. You see it without looking for it.") {
                    NineWeeks(kind: "seen")
                }
                Figure(title: "Across a gap, and marked", text: "You were away. The corner point from Patterns says where to look.") {
                    NineWeeks(kind: "mark")
                }
                Figure(
                    title: "One part folds over, in view",
                    text:
                        "Thursday is done. The old letter folds away and the new one unfolds, 150 ms each (Motion’s short duration), in the signal colour while it changes."
                ) { ThingCard("Workout", "", face: ThingFace(form: .flippingWeek, inset: true)) }
            }
        }
        Foot("Live. Nine weeks from the Faces page: in each board the same one changes, from two days done to four. Last, the flap’s lesson on one thing.")
    }
}

private struct NineWeeks: HTML {
    let kind: String

    var body: some HTML {
        div(.class("g33 \(kind)")) {
            for index in 0..<9 {
                div(.class("tl wk")) {
                    if index == 5 {
                        StyledFace(face: ThingFace(form: .week(done: 2, today: 2)), first: true, fade: kind == "seen")
                        StyledFace(face: ThingFace(form: .week(done: 4, today: 4)), first: false, fade: kind == "seen")
                        if kind == "mark" { i(.class("pt"), .animated(StudyMotion.swap)) {} }
                    } else {
                        ThingFace(form: .week(done: index * 3 % 6, today: index * 3 % 6))
                    }
                }
            }
            if kind != "seen" { i(.class("blank"), .animated(StudyMotion.blank)) {} }
        }
    }
}

private struct StyledFace: HTML {
    let face: ThingFace
    let first: Bool
    let fade: Bool

    var body: some HTML {
        span(.class(first ? "s1" : "s2"), .animated(fade ? StudyMotion.crossfade : StudyMotion.swap)) { face }
    }
}

// MARK: - In Turgai

private struct StatesQuestion: HTML {
    static let quotes = [
        ("Every thing is itself: its own name and its own state. You can tell things apart at a glance.", "Ask for it. Keep it."),
        ("You can see how a thing stands without opening it.", "It’s clear"),
        ("Let them choose what it runs on and what it connects to, and let them leave with what is theirs.", "It’s yours"),
        ("It does the work, and you can see it working.", "It works with you"),
    ]

    var body: some HTML {
        p(.class("lead")) {
            "A thing is made while you use it, by any maker or by the companion, and nobody designs it. It lives on some machine, which may not be the one you are holding. It is resting or working, empty or full, here or not here yet. Through all of that it has to stay the one thing you asked for. What about it stays, what changes, how do you see it change, and what is it like before it has anything to show?"
        }
        div(.class("quote-cols")) {
            for (quote, principle) in Self.quotes {
                div {
                    p { "“\(quote)”" }
                    span { principle }
                }
            }
        }
    }
}

private struct WhatStaysOnAThing: HTML {
    struct Pair {
        let what: String, before: (String, String, ThingFace.Form), after: (String, String, ThingFace.Form)
        let moved: Bool, verdict: String, why: String
    }

    static let pairs = [
        Pair(
            what: "Its parts move", before: ("Workout", "Rest · 2 of 7", .week(done: 2, today: 2)), after: ("Workout", "Rest · 4 of 7", .week(done: 4, today: 4)),
            moved: false, verdict: "Still itself", why: "This is a state."),
        Pair(
            what: "Its form changes", before: ("Workout", "Rest · 2 of 7", .week(done: 2, today: 2)), after: ("Workout", "Rest · 2 of 7", .gauge(2.0 / 7)),
            moved: false, verdict: "Another thing", why: "The week became a gauge. The words are the same; the thing is not."),
        Pair(
            what: "Its name changes", before: ("Workout", "Rest · 2 of 7", .week(done: 2, today: 2)), after: ("Training", "Rest · 2 of 7", .week(done: 2, today: 2)),
            moved: false, verdict: "Another thing", why: "A name is how it is asked for and pointed at."),
        Pair(
            what: "Its place changes", before: ("Workout", "Rest · 2 of 7", .week(done: 2, today: 2)), after: ("Workout", "Rest · 2 of 7", .week(done: 2, today: 2)),
            moved: true, verdict: "Only if it travels", why: "In another place it is the same thing only if you saw it move there."),
    ]

    var body: some HTML {
        div(.class("pair")) {
            for pair in Self.pairs {
                span(.class("w")) { pair.what }
                ThingCard(pair.before.0, pair.before.1, face: ThingFace(form: pair.before.2))
                span(.class("ar")) { "→" }
                div(.class(pair.moved ? "moved" : "")) { ThingCard(pair.after.0, pair.after.1, face: ThingFace(form: pair.after.2)) }
                div(.class("v")) {
                    b { pair.verdict }
                    span { pair.why }
                }
            }
        }
        Foot("A thing’s dial is its place, its size, its name and the form of its face. The label and the face are Anatomy’s; the week and the gauge are from Faces.")
    }
}

/// The three faces in a thing's own states: nothing yet, some, all, a part being changed.
private struct PartsOfTheForm: HTML {
    static let things: [(name: String, form: String, cells: [(ThingFace.Form, String)])] = [
        (
            "Workout", "a week",
            [
                (.week(done: 0), "Not started"), (.week(done: 2, today: 2), "Rest · 2 of 7"), (.week(done: 7), "Done for the week"),
                (.week(done: 2, today: 2, work: 4), "The companion is moving Friday"),
            ]
        ),
        (
            "Shopping", "a list",
            [
                (.list(count: 0, done: 0), "Nothing to buy"), (.list(count: 5, done: 2), "3 to buy"), (.list(count: 5, done: 5), "All bought"),
                (.list(count: 5, done: 2, work: 4), "The companion is adding lemons"),
            ]
        ),
        ("Battery", "a gauge", [(.gauge(0), "Empty"), (.gauge(0.72), "11 h left"), (.gauge(1), "Full"), (.gauge(0.72, work: true), "Charging")]),
    ]

    var body: some HTML {
        div(.class("sheet")) {
            span {}
            for column in ["Nothing yet", "Some", "All", "A part being changed"] { span(.class("h")) { column } }
            for thing in Self.things {
                div(.class("nm")) {
                    b { thing.name }
                    span { thing.form }
                }
                for (form, words) in thing.cells {
                    div {
                        ThingFace(form: form)
                        small { words }
                    }
                }
            }
        }
        Foot(
            "After the flap board. Three of the project’s faces, each a real-world form: A week planner: seven days in a row, done ones struck. A paper list: one line each, bought ones crossed off. A gauge: one bar between two ends. Every position has its own state, made with what the form already has: struck, filled, open, untouched. “Nothing yet” is the form itself, as a board with nothing on it is still a board. Yellow is Patterns’ signal colour, on the part being changed now, as the clock keeps one colour for the hand that moves."
        )
    }
}

/// Coming, arriving, no answer, for each face; then three tones for the screen.
private struct BeforeAnything: HTML {
    static let finals: [ThingFace.Form] = [.week(done: 2, today: 2), .list(count: 5, done: 2), .gauge(0.72)]
    static let screens = [
        (screenTone, "Light: the paper’s own tone", "Quiet. Nine of them on a Board stay calm.", "Close to the white ground: it may read as an empty thing."),
        (
            ThingFace.ink(0.3), "Middle: the ink at 30 %", "Clearly a screen, clearly not empty.",
            "Heavier. It is near the kept tone’s family, though that tone is only ever on letters."
        ),
        (Tokens.ink800, "Dark: the ink, as on the print", "Closest to the model.", "Nine dark blocks on a Board. On the dark theme it would have to turn light."),
    ]

    var body: some HTML {
        div(.class("bf")) {
            span {}
            for name in ["Workout · a week", "Shopping · a list", "Battery · a gauge"] { span(.class("h")) { name } }
            BeforeRow(
                name: "Coming", what: "Whole, in its place and size, under a screen. The edge of the screen moves: it is in touch with where it lives.",
                faces: Self.finals.map { _ in ThingFace(form: .empty, cover: .screen(screenTone, moving: true), inset: true) })
            BeforeRow(
                name: "It arrives", what: "When all of it is here, the screen clears over 400 ms. Every value shows at once, and the edge is still.",
                faces: Self.finals.map { ThingFace(form: $0, cover: .arriving(screenTone), inset: true) })
            BeforeRow(
                name: "No answer", what: "The other side has gone quiet. The screen stays, and the edge has stopped.",
                faces: Self.finals.map { _ in ThingFace(form: .empty, cover: .screen(screenTone, moving: false), inset: true) })
        }
        div(.class("cand three")) {
            for (tone, name, gives, costs) in Self.screens {
                div {
                    ThingFace(form: .empty, cover: .screen(tone, moving: false), inset: true)
                    b { name }
                    p { gives }
                    p(.class("c")) { costs }
                }
            }
        }
        Foot(
            "Live. After the SX-70: the thing is here, and its content is under a screen, never empty and never in part. After the clock: one local part moves while it is in touch and stops when it is not; here that part is Motion’s own moving edge, unchanged. No word says “loading”. With less motion asked for the edge cannot move, and a word has to say it (Motion). Below, three tones for the screen, with what each costs; the first is used above."
        )
    }
}

private struct BeforeRow: HTML {
    let name: String
    let what: String
    let faces: [ThingFace]

    var body: some HTML {
        div(.class("nm")) {
            b { name }
            span { what }
        }
        for face in faces { div { face } }
    }
}

/// Four ways to show values that are old, then the kept tone's contrast, measured against the white face.
private struct NotLive: HTML {
    static let candidates: [(String, ThingFace?, String, String)] = [
        ("Take the face away", nil, "Nothing false is shown.", "You can no longer tell which thing it is, or how it stood."),
        ("The form, with no values", ThingFace(form: .week(done: 0)), "You still know which thing it is.", "It is the picture of “nothing yet”. It says something untrue."),
        (
            "The last values, in a kept tone", ThingFace(form: .week(done: 2, today: 2), tone: ThingFace.kept, softTone: ThingFace.keptSoft),
            "You know which thing it is and how it stood.", "It can be read as current unless the label says otherwise."
        ),
        (
            "The last values, as they were", ThingFace(form: .week(done: 2, today: 2)), "Nothing changes.",
            "This is the stopped clock and the board without updates: nothing says it is not live."
        ),
    ]

    /// How much the ink at a strength contrasts with the white face.
    static func contrast(_ colour: String) -> String { String(format: "%.1f", Tokens.contrast(colour, Tokens.white)) }

    var body: some HTML {
        div(.class("cand")) {
            for (name, face, gives, costs) in Self.candidates {
                div {
                    if let face { face } else { div(.class("none")) {} }
                    b { name }
                    p { gives }
                    p(.class("c")) { costs }
                }
            }
        }
        div(.class("tone")) {
            div {
                ThingFace(form: .week(done: 2, today: 2))
                b { "\(Self.contrast(Tokens.ink800)) : 1" }
                span { "Live: the ink as it is" }
            }
            for alpha in [0.25, 0.4, 0.55, 0.7] {
                div {
                    ThingFace(form: .week(done: 2, today: 2), tone: ThingFace.ink(alpha), softTone: ThingFace.ink(alpha * 0.45))
                    b { "\(Self.contrast(ThingFace.ink(alpha))) : 1" }
                    span { "Kept: the ink at \(Int((alpha * 100).rounded())) %" }
                }
            }
        }
        Foot(
            "Four ways to show a face whose values are old, and what each costs; then the third way’s tone, measured against the white face. Small text needs 4.5 : 1 to stay readable. Of the four tones only 70 % keeps it, and it is close to the live ink, so the tone alone may not be enough. Whether it reads as “not live” is not tested."
        )
    }
}

/// Workout taken through its states, each put together from the pieces above.
private struct OneThing: HTML {
    static var states: [(String, ThingCard<ThingFace>, String, String)] {
        let kept = ThingFace(form: .week(done: 2, today: 2), tone: ThingFace.kept, softTone: ThingFace.keptSoft, inset: true)
        return [
            (
                "Coming", ThingCard("Workout", "", face: ThingFace(form: .empty, cover: .screen(screenTone, moving: true), inset: true)),
                "Whole, in its place, under its screen. The edge moves: it is in touch.", "SX-70 · clock"
            ),
            (
                "Arrived, nothing yet", ThingCard("Workout", "Not started", face: ThingFace(form: .week(done: 0), inset: true)),
                "The screen is gone. The form, untouched, is what is true.", "flap board"
            ),
            (
                "Some", ThingCard("Workout", "Rest · 2 of 7", face: ThingFace(form: .week(done: 2, today: 2), inset: true)), "At rest. Nothing is added.",
                "flap board"
            ),
            (
                "A part being changed",
                ThingCard(
                    "Workout", "The companion is moving Friday",
                    face: ThingFace(form: .week(done: 2, today: 2, work: 4), cover: .movingEdge, inset: true)),
                "Patterns’ signal colour on the part. Motion’s edge, moving.", "clock · Patterns · Motion"
            ),
            ("All", ThingCard("Workout", "Done for the week", face: ThingFace(form: .week(done: 7), inset: true)), "Every position struck.", "flap board"),
            (
                "Not live, by your choice", ThingCard("Workout", "Paused · back Monday", face: kept),
                "The last values, in the kept tone. The words say who and until when.", "no model"
            ),
            (
                "Not live, no answer", ThingCard("Workout", "No answer since 16:40", dot: Tokens.keyWarning, face: kept),
                "The same picture. Amber and words (Colour), because it is not your choice.", "no model · Colour"
            ),
            (
                "Coming, and no answer",
                ThingCard(
                    "Workout", "No answer since 16:40", dot: Tokens.keyWarning,
                    face: ThingFace(form: .empty, cover: .screen(screenTone, moving: false), inset: true)),
                "Still under its screen. The edge has stopped.", "SX-70 · clock · Colour"
            ),
        ]
    }

    var body: some HTML {
        div(.class("one")) {
            for (state, card, why, from) in Self.states {
                figure {
                    card
                    figcaption {
                        b { state }
                        why
                        i { from }
                    }
                }
            }
        }
        Foot(
            "Workout, at true size, with its label on the left third and its face on the right (Anatomy, M). Nothing here was designed for a state: each is put together from the pieces above, and the small line says which. Its place, size, name and form are the same in all eight. Two pairs are the same picture and differ only in words: that is stated, not hidden."
        )
    }
}

/// The same train at three sizes on the phone's lock screen.
private struct AtAGlance: HTML {
    let screens: [(LockScreen, String, String)]

    init() throws {
        let valley = { (ink: String) in LockScreen.Backdrop(file: "lock-valley", cutout: "lock-valley-front", ink: ink, clockInk: "#011D2E") }
        screens = [
            (
                try LockScreen(
                    device: .phone, backdrop: valley("#143143"), lead: .clock("16:42", stretch: 62),
                    lines: ["Wednesday 25 November", "Train in 32 min · rest day"], shownWidth: 270),
                "1 · A few words", "The train has something coming: “Train in 32 min”, in its own words, in the subtitle. It points to the thing."
            ),
            (
                try LockScreen(
                    device: .phone, backdrop: valley("#011D2E"), lead: .clock("16:42", stretch: 62), lines: ["Wednesday 25 November", "rest day"],
                    kept: [
                        LockScreen.Kept(name: "Train", value: .number("32 min"), line: "platform 2"),
                        LockScreen.Kept(name: "Workout", value: .marks(done: 3, of: 7), line: "3 of 7"),
                    ], shownWidth: 270),
                "2 · A gauge",
                "Kept by the owner: its name, one value in its face form, one word. Always there, in the words’ colour; no colour of its own."
            ),
            (
                try LockScreen(
                    device: .phone, backdrop: valley("#143143"), lead: .thing(name: "Train to Garmisch", value: "12 min", progress: .bar(0.4)),
                    lines: ["Wednesday 25 November", "Platform 2 · leaves 17:02"], status: "16:42", shownWidth: 270),
                "3 · The whole screen",
                "Twelve minutes left: its moment. Its value takes the clock’s place and size, the bar is the time left (Patterns); the time goes to where it is on the Board."
            ),
        ]
    }

    static let sizes = [
        ("Nothing to say", "Nothing (or its gauge, if kept)"), ("Something coming or changed", "A few words in the subtitle"),
        ("Kept by the owner", "A gauge, always"),
        ("Time running out · waiting for you · work you wait for", "The whole screen, one at a time; then it gives the screen back"),
        ("Chosen by the owner as the lock screen", "The whole screen, until the owner changes it"),
    ]

    var body: some HTML {
        Figures {
            for (screen, title, text) in screens {
                Figure(title: title, text: text, note: "Every part reads on this photo (measured on the letters; see Pictures).") { screen }
            }
        }
        table(.class("tst gtab")) {
            tr {
                th { "The thing’s state" }
                th { "How big it speaks" }
            }
            for (state, size) in Self.sizes {
                tr {
                    td { state }
                    td { size }
                }
            }
        }
        p(.class("foot")) {
            "The same train at three sizes, on the phone’s lock screen (Navigation), at 72 %. Its name and the form of its face stay; its place and size change, which is what at a glance is. Drawn with the Type sizes (display 128 for the one that leads, 34, 24, 17) and the Space scale. "
            OwnerPhotos()
        }
    }
}

// MARK: - Not processed

private enum NotProcessed {
    static let look = "contrast(.36) saturate(.6) brightness(1.27)"

    static var sections: [Section] {
        [
            Section(
                label: "Not processed · the question",
                body: HTMLGroup {
                    p(.class("lead")) {
                        "A thing can be here and still not yours to open: the device is locked, someone else is looking, it is private on a shared screen. How does it say so without hiding, without looking broken, and so that words on it still read?"
                    }
                    Foot(
                        "Found on the lock screen (Navigation), where the owner’s photo is shown before the owner is recognised. The answer is a state any thing or picture can be in."
                    )
                }),
            figureSection(
                "Not processed · 1 · soften it, and let it process when it becomes yours",
                lead: "The thing stays whole and is shown softened. The signal is not the softened look; it is the change you see happen when it becomes yours.",
                file: "states-np-1-processing", width: 1100,
                screens: [("Locked, not processed", 100), ("Recognised, processing for 400 ms", 100), ("Processed, yours", 100)],
                foot: "Locked, recognised, processed: 400 ms (Motion’s long duration), a fade, so less motion keeps it. A change seen happening is noticed (this page: Rensink, O’Regan, Clark)."
            ),
            figureSection(
                "Not processed · 2 · the softening makes words easier to read, not harder",
                lead:
                    "Readability depends only on light and dark. Lifting and flattening squeezes a photo’s light and dark into a narrow band, where one colour reads on everything.",
                file: "states-np-2-busiest", width: 760,
                screens: [("The busiest photo, untouched", 72), ("The same photo, not processed", 100)],
                foot:
                    "The busiest owner photo: untouched, the best colour reads under 72 % of the letters; not processed, under all of them. Measured on the letters (Pictures). On all 14 photos tested, the lock screen’s words read when not processed."
            ),
            figureSection(
                "Not processed · 3 · darkening is the wrong way",
                lead:
                    "Darkening, the obvious way, pulls the photo toward dark words. Greying costs nothing, but says nothing. Lifting and flattening, with some colour kept, works on both counts.",
                file: "states-np-3-ways", width: 1100,
                screens: [("Darkened", 92), ("Greyed", 100), ("Not processed (lifted, flattened, some colour)", 100)],
                foot:
                    "One photo, each look with the colour picked for it. Across the 10 owner photos on the phone (measured with the earlier Geist clock): darkened 2 read, greyed 6, untouched 6, not processed 10. Windows Phone darkens its lock screen photo (Pictures)."
            ),
            figureSection(
                "Not processed · 4 · a narrow band between not noticed and dead",
                lead: "Too little and nobody sees the state; too far and the photo is dead. Both of these read; neither looks like your photo.",
                file: "states-np-4-band", width: 1100,
                screens: [("“Too dim”", 100), ("Chosen", 100), ("“Too harsh”", 100)],
                foot:
                    "The user, on the two outer ones: “you dim too much”, “looks too harsh”. The chosen point (contrast 0.36, colour 0.6, brightness 1.27) is judged by eye, not derived."
            ),
            Section(label: "Not processed · 5 · a state of its own", body: StateOfItsOwn()),
            Section(label: "Not processed · the rule", body: NotProcessedRule()),
        ]
    }

    static func figureSection(_ label: String, lead: String, file: String, width: Int, screens: [(String, Int)], foot: String) -> Section {
        Section(
            label: label,
            body: HTMLGroup {
                p(.class("lead")) { lead }
                div(.class("np"), .style("max-width:\(width)px")) {
                    for (title, percent) in screens {
                        figure {
                            ConceptImage(file: file)
                            figcaption {
                                strong { title }
                                span(.class(percent < 100 ? "partial" : "full")) { "\(percent)% of letters readable" }
                            }
                        }
                    }
                }
                Foot(foot)
            })
    }
}

private struct StateOfItsOwn: HTML {
    var body: some HTML {
        p(.class("lead")) { "It is not Coming (not here yet) and not Not live (here, but old). It is here, complete and current, and held back." }
        Figures {
            Figure(title: "Coming", text: "Not here yet: whole, under its screen, the edge moving.") {
                ThingCard("Workout", "", face: ThingFace(form: .empty, cover: .screen(screenTone, moving: true), inset: true))
            }
            Figure(title: "Not live", text: "Here, but old: the last values in the kept tone, on the letters.") {
                ThingCard(
                    "Workout", "Paused · back Monday",
                    face: ThingFace(form: .week(done: 2, today: 2), tone: ThingFace.kept, softTone: ThingFace.keptSoft, inset: true))
            }
            Figure(title: "Not processed", text: "Here, complete, current, but not yours to open yet: all of it softened.") {
                div(.style("filter:\(NotProcessed.look)")) {
                    ThingCard("Workout", "Rest · 2 of 7", face: ThingFace(form: .week(done: 2, today: 2), inset: true))
                }
            }
        }
    }
}

private struct NotProcessedRule: HTML {
    static let trials = [
        ("darkened and greyed", "states-1-dim-grey"), ("not processed, half", "states-2-not-processed"), ("dimmed, white", "states-3-dim-white"),
        ("lighter", "states-4-lighter"), ("milky", "states-5-milky"), ("D3", "states-6-d3"),
    ]

    var body: some HTML {
        Rules([
            ("Looks", "The thing or picture, whole, lifted and softened: contrast 0.36, colour 0.6, brightness 1.27."),
            ("Means", "There, but not yours to open yet."),
            ("Changes", "It processes when it becomes yours: you are recognised, or you open it. 400 ms, a fade."),
            ("Words on it", "A colour picked for the not-processed look (Pictures); they cross-fade as it processes."),
            ("After", "Our reading of an instant print: handed over whole, then it clears. The SX-70’s screen is dark, not milky."),
        ])
        p(.class("foot")) {
            "All the trials, in order: "
            for (index, trial) in Self.trials.enumerated() {
                if index > 0 { " · " }
                a(.href(ConceptPath.picture(trial.1, "jpg"))) { trial.0 }
            }
            "."
        }
    }
}

// MARK: - What the project has, and what is proposed

private struct StatesToday: HTML {
    static let has = [
        (
            "The key",
            "Five looks, each in five states. Every row stays one look across its states: two eyes stay two eyes, a line stays a line. The only place where a thing’s states were drawn as a set."
        ),
        (
            "Faces",
            "A face is “the thing’s own data, drawn in the form that data already has in the real world”. The forms already carry states: days struck, items crossed off, a gauge part filled."
        ),
        ("Anatomy", "The label holds the name and “how it stands, in one line of words”. The face is the thing’s own."),
        (
            "Motion",
            "While a thing is worked on, only its edge moves and the words stay still. Three durations. With less motion, the edge stops and a word says it."
        ),
        ("Patterns", "The signal colour for “now”, the corner point for “changed since you looked”, the ring for “yours to decide”."),
        ("Colour", "Red, amber and green for error, warning and success, always with a word."),
        (
            "Missing",
            "No basic says what stays the same about a thing, what it is like before it has anything to show, or how it looks when it is not live."
        ),
    ]

    var body: some HTML {
        div(.class("keys")) {
            span {}
            for frame in KeyLook.Frame.allCases { span(.class("h")) { frame.rawValue } }
            for look in KeyLook.Look.allCases {
                span(.class("nm")) { look.name }
                for frame in KeyLook.Frame.allCases { div(.class("k")) { KeyLook(look: look, frame: frame) } }
            }
        }
        div(.class("has")) { Rules(Self.has) }
        Foot("The key’s looks are drawn pixel by pixel when this page is built.")
    }
}

private struct StatesProposed: HTML {
    static let groups: [(String, [(String, String)])] = [
        (
            "Stays · the dial, the frame, the white border",
            [
                (
                    "Its place and size",
                    "On the Board, where the grid put it (Space): no state moves or resizes a thing there. At a glance it shows elsewhere and at another size; its name and the form of its face stay."
                ),
                ("Its name", "The label’s first line (Anatomy)."),
                ("The form of its face", "A week stays a week. It is the thing’s own (Faces)."),
            ]
        ),
        (
            "Changes · the hands and the flaps",
            [
                ("The parts of the form", "Each on its own: struck, filled, open, untouched. A maker names them; the thing has as many states as it needs."),
                (
                    "One part at a time, in view",
                    "A part folds over, over Motion’s short duration, in Patterns’ signal colour while it changes. If you were away, Patterns’ corner point."
                ),
            ]
        ),
        (
            "Before it has anything to show · the print",
            [
                (
                    "Whole, under a screen",
                    "The thing arrives in its place, size and name, with its face under one screen. When all of it is here the screen clears, over Motion’s long duration. Never a part, never a false value."
                ),
                ("In touch", "While it is in touch with where it lives, Motion’s edge moves on the screen. When the other side stops answering, the edge stops."),
            ]
        ),
        (
            "At a glance · the instrument cluster, the stadium board",
            [
                (
                    "Three sizes",
                    "A few words in the subtitle; a gauge (its name, one value in its face form, one word) if the owner keeps it; the whole screen in its moment. All three drawn by the system from the thing’s name, value, face form and state."
                ),
                (
                    "The state decides the size",
                    "The more it needs you, the bigger it speaks: nothing to say, nothing; something coming or changed, a few words; time running out, waiting for you, or work you wait for, the whole screen. One whole screen at a time (Layers)."
                ),
            ]
        ),
        (
            "Not processed · held back until it is yours",
            [
                ("The look", "Lower contrast (0.36), less colour (0.6), lifted (1.27): the content is all there, softened; never hidden, never broken."),
                (
                    "Processing",
                    "When it becomes yours (you are recognised, you open it), it processes over Motion’s long duration, 400 ms: contrast and colour come in. It is a fade, so less motion keeps it."
                ),
                ("Words on it", "Words take a colour picked for the not-processed look; it reads on every photo tested (Pictures, Adapting)."),
            ]
        ),
        (
            "Not live · no model",
            [
                (
                    "The kept tone",
                    "The last values, in one lighter tone that still reads (5.5 to 1). The label’s line says who, why and since when; amber or red with it where Colour applies."
                )
            ]
        ),
    ]

    var body: some HTML {
        div(.class("aff grouped")) {
            for (group, rules) in Self.groups {
                span(.class("g")) { group }
                for (name, says) in rules {
                    h3 { name }
                    p { says }
                }
            }
        }
    }
}

// MARK: - Open

private struct StateTests: HTML {
    static let tests = [
        ("Loading: a thing never seen here", "Under its screen, edge moving.", "Answered", "From the SX-70 and the clock."),
        (
            "Loading: a thing seen here before", "Two answers.", "Not settled",
            "The clock would go on showing the last confirmed value as it is. The page’s kept tone would lighten it. They disagree."
        ),
        ("Partly loaded", "Nothing.", "Not answered", "The SX-70 shows all or nothing. A flap board would fill in position by position. Not decided."),
        (
            "Being made by the companion", "Under its screen, edge moving.", "Answered, not told apart",
            "The same picture as loading. Patterns’ steps can say how far, where they are known."
        ),
        ("Empty", "The form, untouched, with no screen.", "Answered", "It is a true reading, and it cannot be mistaken for a thing that is still coming."),
        (
            "Unknown: one part has no known value", "Nothing.", "Not answered",
            "No model here separates “no value” from “not known” for one position. Whether a flap board has a blank flap is not confirmed."
        ),
        ("Working: a part is being changed", "The part folds over in view, in the signal colour.", "Answered", "From the flap board, with Patterns and Motion."),
        (
            "Not responding", "The edge stops. Amber and words say since when.", "Answered in part",
            "As on the clock, only time separates a wait from no answer. When the words appear is not decided."
        ),
        (
            "Off, or paused", "The kept tone, and words.", "Answered without a model",
            "A stopped clock and a board without updates both look live. That failing is why the tone exists; nothing shows it done well."
        ),
        ("Error", "The kept tone, red and words (Colour).", "Answered without a model", "Which part failed is not shown."),
        ("Waiting for you · changed since you looked", "Patterns’ ring and corner point.", "Already in Patterns", "Nothing changes here."),
    ]

    var body: some HTML {
        table(.class("tst")) {
            tr {
                th { "State" }
                th { "What the page gives" }
                th {}
                th {}
            }
            for (state, gives, verdict, note) in Self.tests {
                tr(.class(verdict.hasPrefix("Not") ? "gapr" : "")) {
                    td { state }
                    td { gives }
                    td { span { verdict } }
                    td { note }
                }
            }
        }
        Foot(
            "Yellow marks what the page does not answer. The pieces were set from the three models first and these were run through them afterwards; nothing was changed to make one pass."
        )
    }
}

private struct StatesOpen: HTML {
    static let open = [
        "Not processed: the numbers (contrast 0.36, colour 0.6, brightness 1.27) were chosen by eye with the user and measured on 14 photos; a photo unlike these could still fail. Whether people read it as “not yours yet”, not as broken or loading (Coming has its own screen), is not tested.",
        "Not processed and the SX-70: the sources say a dark screen clears over a print already developed; the milky look is our own reading, not what the print does.",
        "The screen’s tone: three are drawn, none is chosen. The light one is used on this page.",
        "When “coming” becomes “no answer”, and when the words appear. The clock gives no number, and the usual ten seconds rest on weak evidence.",
        "Not answered at all: a thing that is partly here; one part whose value is not known; a thing seen here before that is being fetched again.",
        "Not live has no model. A stopped clock and a board without updates both look current, which is the failing the kept tone answers; whether people read the tone as “not live” is not tested.",
        "Three claims about the models are my inference and not in a source: that the clock’s hand would stay at the top without an impulse; that a board without power or updates looks current; and anything about how evenly an SX-70 print clears. Not confirmed either: whether a flap board has a blank flap, and how a whole board updates.",
        "A face that is a picture, or one number at the brand size: what its form and parts are. Not drawn.",
        "The week is Faces’ week (letters, struck). Controls says “week marks are the Patterns mark” (circles). Not settled here.",
        "The two studies are about laboratory displays; that they hold on a Board is my reading. Nothing here is tested with people, and all of it is drawn on the light theme only.",
        "Whether a thing’s identity also needs a token of its own, as the Identity experiment tried.",
        "Sound and touch: the flap board is heard. Texture has a “step” cue; whether a part changing should use it is not drawn.",
    ]
    static let links = [
        ("Wikipedia: Swiss railway clock", "https://en.wikipedia.org/wiki/Swiss_railway_clock"),
        ("Wikipedia: Split-flap display", "https://en.wikipedia.org/wiki/Split-flap_display"), ("Wikipedia: Flip clock", "https://en.wikipedia.org/wiki/Flip_clock"),
        ("Wikipedia: Cifra 3", "https://en.wikipedia.org/wiki/Cifra_3"), ("Wikipedia: Instant film", "https://en.wikipedia.org/wiki/Instant_film"),
        ("Wikipedia: Polaroid SX-70", "https://en.wikipedia.org/wiki/Polaroid_SX-70"),
        (
            "Harvard Business School: the SX-70 project",
            "https://www.library.hbs.edu/hc/polaroid/instant-photography/research-and-development-project-code-sx-70"
        ),
        ("Kahneman, Treisman, Gibbs 1992, via a review", "https://pmc.ncbi.nlm.nih.gov/articles/PMC3014584"),
        ("Rensink, O’Regan, Clark 1997", "https://www.cs.ubc.ca/~rensink/flicker/"),
    ]

    var body: some HTML {
        Quotes(Self.open, plain: true)
        p(.class("foot")) {
            "Sources: "
            for (index, link) in Self.links.enumerated() {
                if index > 0 { " · " }
                a(.href(link.1)) { link.0 }
            }
        }
    }
}
