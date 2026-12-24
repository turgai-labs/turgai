import Elementary
import Foundation

extension Topic {
    static var navigation: Topic {
        get throws {
            let wikipedia = { (title: String, page: String) in Link(title: title, url: URL(string: "https://en.wikipedia.org/wiki/\(page)")!) }
            let street = RealThing(
                name: "A street built for everyone",
                teaches: "The ground itself says who goes where, and it is made for the person who has it hardest. No sign is needed.",
                fact:
                    "In the Netherlands “red is the standard colour to identify bike paths” (Wikipedia: Cycling in the Netherlands). The curb cut effect: “disability-friendly features being used and appreciated by a larger group”. Tactile paving, from “1965 by Seiichi Miyake”, says the same to the feet (Wikipedia: Curb cut effect, Tactile paving).",
                sources: [
                    wikipedia("Cycling in the Netherlands", "Cycling_in_the_Netherlands"), wikipedia("Woonerf", "Woonerf"),
                    wikipedia("Curb cut", "Curb_cut"), wikipedia("Curb cut effect", "Curb_cut_effect"), wikipedia("Tactile paving", "Tactile_paving"),
                ],
                photo: Photo(
                    file: "navigation-street",
                    credit: Credit(
                        author: "Nikolai Kolosov (left, Eindhoven)",
                        link: URL(string: "https://unsplash.com/photos/a-paved-walkway-beside-a-red-bike-lane-and-street-K-DWo5tDSes"),
                        licence: "Unsplash License, both cropped",
                        alongside: (
                            "Gabe Pierce (right)",
                            URL(string: "https://unsplash.com/photos/man-in-black-jacket-and-black-backpack-walking-on-sidewalk-during-daytime-rr9dgARIttw")
                        ))))

            return Topic(
                chapter: .navigation,
                opening: "You know where you are.",
                status: "draft 1",
                realThings: [street],
                learnings: [
                    Learning(lesson: "The place explains itself: its surfaces tell you where you can go, before any sign does.", from: street),
                    Learning(lesson: "One surface always means one thing, so it is learned once and holds everywhere.", from: street),
                    Learning(lesson: "Design for the person who has it hardest; everyone else is helped too.", from: street),
                    Learning(lesson: "Every message is given in a second sense as well, and the way is never broken by a step.", from: street),
                ],
                inTurgai: try navigationInTurgai,
                open: [
                    Section(
                        label: "Not decided",
                        body: Quotes(
                            [
                                "Locked, every word reads on all 14 photos tested on every device; kept things on half (none on the home device). Processed (the moment you go in), far fewer (Pictures, Adapting).",
                                "On the PC the clock is a seventh of the screen’s width: one scale keeps it the phone’s size. Whether the PC wants it bigger.",
                                "How you know the Board is under the photo on the phone and the home device, when nothing of it shows.",
                                "Where unlocking happens on the phone and the home device: proposed at the fold (the Board follows only once you are recognised, by face, fingerprint or your phone nearby; otherwise the sheet springs back). Needs your OK.",
                                "Night and always-on: whether the photo goes, and the power it costs.",
                                "Privacy: what a moment may show to someone who is not the owner. HomeView shows a generic screen to anyone it does not recognise.",
                                "How long a moment stays and how it hands back.",
                                "The tablet canvas (1180 × 820 pt) is an assumption.",
                                "Where the key sits on a PC is not decided.",
                            ], plain: true)),
                    Section(
                        label: "Looked for and not found",
                        body: Statements(
                            [
                                "The Dutch road safety principles (a road that explains itself, predictable, forgiving): the page could not be read, so they are not quoted.",
                                "The continuous pavement, where the footpath carries on across a side street: no readable source found.",
                                "The seven principles of universal design: found only in a summary, not read.",
                                "A second real thing for Navigation, about finding your way.",
                            ], regular: true)),
                ],
                readings: []
            )
        }
    }

    private static var navigationInTurgai: [Section] {
        get throws {
            [
                Section(
                    label: "Design proposal",
                    body: Proposals([
                        "Each place has its own ground, the same everywhere: the Board, Apps, an opened thing and the companion each look like one kind of surface, so you know where you are without a label.",
                        "Test navigation with the people who have it hardest: a seven-year-old, one hand, large type, no sight. What works for them is the navigation.",
                        "Everything navigation shows is also there in a second sense: spoken and felt, not only seen.",
                        "Getting anywhere never has a step: Board and Apps stay reachable in one move, even when a thing is open.",
                    ])),
                Section(label: "Phone · 375 × 667 pt · the key is physical", body: PhonePlaces()),
                Section(label: "Tablet and PC: one bar, at the top", body: TabletScreens(screens: TabletScreen.atTop)),
                Section(label: "Tablet and PC: the bar moved to the bottom", body: TabletScreens(screens: TabletScreen.atBottom)),
                Section(label: "Tablet and PC: the bar moved to the side", body: TabletScreens(screens: TabletScreen.atSide)),
                Section(label: "Lock screen · phone, shown at 60 %", body: try PhoneLocks()),
                Section(label: "Lock screen · tablet, PC and home device", body: try BigLocks()),
                Section(label: "From the lock screen on", body: try FromTheLockScreen()),
                Section(
                    label: "What this would change",
                    body: Rules([
                        (
                            "The first screen",
                            "On every device the lock screen is the photo, the clock and the subtitle. Locked, the photo is not processed (States); recognised, it processes and you go in."
                        ),
                        (
                            "From the basics",
                            "The clock: Archivo 800, tabular, its height set by the photo (Type). The words’ colours: one for locked, one for processed, measured on the photo (Pictures, Adapting). How big a thing speaks: its state (States). Margins: Space."
                        ),
                        (
                            "Phone and home device",
                            "One sheet: scroll and the Board follows right under the photo, with no image behind it. On the phone the key no longer unlocks; it stays the companion’s."
                        ),
                        ("Tablet and PC", "The photo stays as the desktop: the clock and subtitle leave, the bar and windows come over the same photo."),
                        (
                            "The subtitle",
                            "The Board’s date line, on the lock screen: the date in full words, then items in their things’ own words, each pointing to its thing."
                        ),
                        ("Things", "They speak at a glance in the three sizes of States: a few words, a gauge if kept, the whole screen in their moment."),
                        (
                            "Sizes, margins, colour",
                            "From Type (display 128), Space (margins per device) and Pictures and Colour (two colours computed from the photo, one for the clock, one for the small words; the photo’s subject may stand in front of the clock)."
                        ),
                    ])),
            ]
        }
    }
}

// MARK: - The phone's places

/// The phone, shown at 52 %: the Board, the Apps list, or an opened thing, with the physical key under it.
private struct PhonePlace: HTML {
    enum Place { case board, apps, opened }

    static let scale = 195.0 / 375
    let place: Place

    var body: some HTML {
        div(.class("phone-place")) {
            div(.class("scr")) {
                switch place {
                case .board, .apps:
                    div(.class("nav")) {
                        b(.class(place == .board ? "on" : "")) { "Board" }
                        b(.class(place == .apps ? "on" : "")) { "Apps" }
                    }
                    if place == .board {
                        // L, M, two S and a slim: the Board's sizes, 12 apart
                        PhoneBlock(x: 16, y: 96, width: 343, height: 343, kind: "th")
                        PhoneBlock(x: 16, y: 451, width: 343, height: 165.5, kind: "th")
                        PhoneBlock(x: 16, y: 628.5, width: 165.5, height: 165.5, kind: "th")
                        PhoneBlock(x: 193.5, y: 628.5, width: 165.5, height: 165.5, kind: "th")
                        PhoneBlock(x: 16, y: 806, width: 343, height: 76.75, kind: "th")
                    } else {
                        for row in 0..<8 { PhoneBlock(x: 16, y: 96 + Double(row) * 64, width: 343, height: 52, kind: "row") }
                    }
                case .opened:
                    div(.class("b app"), .style("left:0;top:0;width:195px;height:347px")) {
                        span {
                            "An opened widget"
                            br()
                            "or app"
                            br()
                            "full screen"
                        }
                    }
                }
            }
            div(.class("pkey")) { span { "key" } }
        }
    }
}

/// A plain block at its place on the phone, given in points and drawn at the phone's scale.
private struct PhoneBlock: HTML {
    let x: Double, y: Double, width: Double, height: Double
    let kind: String

    var body: some HTML {
        let k = PhonePlace.scale
        let place =
            "left:\((x * k).rounded(to: 1).cssNumber)px;top:\((y * k).rounded(to: 1).cssNumber)px;width:\((width * k).rounded(to: 1).cssNumber)px;height:\((height * k).rounded(to: 1).cssNumber)px"
        div(.class("b \(kind)"), .style(place)) { span {} }
    }
}

private struct PhonePlaces: HTML {
    var body: some HTML {
        p(.class("note")) {
            "Plans, not designs. On the phone the two big words “Board” and “Apps” are the navigation and the Board is home; the key is physical. On a tablet and a PC regular use stays regular, and one bar holds Board and Apps at one end and the key at the other; everything opens over the app, which never changes size."
        }
        div(.class("legend")) {
            span {
                i(.class("th")) {}
                "your things on the Board, and rows in the Apps list (plain blocks: not designed yet)"
            }
            span {
                i(.class("app")) {}
                "an opened widget or app"
            }
        }
        div(.class("set")) {
            Figure(title: "Board", text: "The home screen. Your things, as widgets.") { PhonePlace(place: .board) }
            Figure(title: "Apps", text: "The list of apps.") { PhonePlace(place: .apps) }
            Figure(title: "Opened", text: "Fills the screen. The key takes you back.") { PhonePlace(place: .opened) }
        }
    }
}

// MARK: - The tablet's one bar

/// A tablet, 1180 × 820 pt shown at half: a classical app, the one bar on an edge, and what comes over the app.
private struct TabletScreen: HTML {
    enum Edge { case top, bottom, side }
    enum Over { case nothing, board, apps, companion, switcher }
    enum Key: String { case idle, work, need, open }

    static let (width, height, bar, sideBar, column, companionWidth) = (1180.0, 820.0, 48.0, 64.0, 375.0, 320.0)

    let title: String
    let text: String
    var edge = Edge.top
    var over = Over.nothing
    var key = Key.idle

    static let atTop = [
        TabletScreen(
            title: "1 · Regular use",
            text: "The app has the screen. One bar: Board and Apps at the start, the date, time and battery in the middle, the key at the end."),
        TabletScreen(
            title: "2 · Board",
            text: "An overlay from the top left: the same column as the phone’s home screen. Press “Board”, or swipe in from that edge.", over: .board),
        TabletScreen(title: "3 · Apps", text: "The same place, the other word: the list of apps.", over: .apps),
        TabletScreen(
            title: "4 · The companion is working", text: "The key shows it, with one line beside it saying what. It raised itself; nothing opened.",
            key: .work),
        TabletScreen(title: "5 · It needs you", text: "The key and its line are highlighted. This is as far as it goes on its own.", key: .need),
        TabletScreen(
            title: "6 · Companion", text: "An overlay from the top right, opened by you: press the key, or swipe in from that edge.", over: .companion,
            key: .open),
        TabletScreen(
            title: "7 · Switching",
            text: "Open things are regular windows. A switcher with icons comes up when you call it; the bar lists nothing.", over: .switcher),
    ]

    static let atBottom = [
        TabletScreen(
            title: "Bar at the bottom",
            text: "The same bar, moved by the owner. Board and Apps are still at the start, the key at the end.", edge: .bottom),
        TabletScreen(title: "Board", text: "The overlay rises from the bottom left.", edge: .bottom, over: .board),
        TabletScreen(
            title: "Companion", text: "From the bottom right, where the key now is: under the thumb.", edge: .bottom, over: .companion, key: .open),
    ]

    static let atSide = [
        TabletScreen(
            title: "Bar at the side", text: "Upright: Board and Apps at the top, the key at the bottom. Only the time fits in the middle.", edge: .side),
        TabletScreen(title: "Board", text: "The overlay opens beside the bar.", edge: .side, over: .board),
        TabletScreen(title: "It needs you", text: "The key is highlighted, and its line flies out beside it.", edge: .side, key: .need),
    ]

    /// What the key's line says, beside it.
    var keyLine: String? {
        switch key {
        case .work: "Asking Bergferien…"
        case .need: "Stays in Garmisch are ready"
        case .idle, .open: nil
        }
    }

    /// The space the app has: all of the screen but the bar.
    var appFrame: (x: Double, y: Double, width: Double, height: Double) {
        switch edge {
        case .top: (0, Self.bar, Self.width, Self.height - Self.bar)
        case .bottom: (0, 0, Self.width, Self.height - Self.bar)
        case .side: (Self.sideBar, 0, Self.width - Self.sideBar, Self.height)
        }
    }

    private func place(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> String {
        "left:\((x / 2).cssNumber)px;top:\((y / 2).cssNumber)px;width:\((width / 2).cssNumber)px;height:\((height / 2).cssNumber)px"
    }

    var body: some HTML {
        Figure(title: title, text: text) {
            div(.class("tab-scr")) {
                let app = appFrame
                div(.class("x app"), .style(place(app.x, app.y, app.width, app.height))) {
                    div(.class("tb")) {
                        b {}
                        b {}
                        b {}
                        span { "A classical app" }
                    }
                    div(.class("doc")) {
                        h4 {}
                        for width in [62, 94, 88, 97, 71, 0, 92, 96, 84, 90, 55, 0, 93, 87, 60] { i(.style("width:\(width)%")) {} }
                    }
                }
                switch over {
                case .nothing: EmptyHTML()
                case .board: column("Board", at: app) { boardBlocks(at: app) }
                case .apps: column("Apps", at: app) { appRows(at: app) }
                case .companion: companion(at: app)
                case .switcher: switcher(at: app)
                }
                bar
            }
        }
    }

    /// The Board or Apps: the phone's column, over the app from the bar's start.
    private func column<Inner: HTML>(_ name: String, at app: (x: Double, y: Double, width: Double, height: Double), @HTMLBuilder _ inner: () -> Inner)
        -> some HTML
    {
        HTMLGroup {
            div(.class("x panel"), .style(place(app.x, app.y, Self.column, app.height))) {}
            div(.class("pt"), .style("left:\(((app.x + 16) / 2).cssNumber)px;top:\(((app.y + 16) / 2).cssNumber)px")) { name }
            inner()
        }
    }

    private func boardBlocks(at app: (x: Double, y: Double, width: Double, height: Double)) -> some HTML {
        let blocks: [(Double, Double, Double, Double)] = [(0, 0, 343, 343), (0, 355, 343, 165.5), (0, 532.5, 165.5, 165.5), (177.5, 532.5, 165.5, 165.5)]
        return HTMLGroup {
            for (dx, dy, w, h) in blocks where dy + h + 56 <= app.height + 200 {
                div(.class("x wd"), .style(place(app.x + 16 + dx, app.y + 56 + dy, w, h))) {}
            }
        }
    }

    private func appRows(at app: (x: Double, y: Double, width: Double, height: Double)) -> some HTML {
        HTMLGroup {
            for row in 0..<11 {
                div(.class("x row"), .style(place(app.x + 16, app.y + 56 + Double(row) * 60, 343, 48))) {
                    b {}
                    i {}
                }
            }
        }
    }

    private func companion(at app: (x: Double, y: Double, width: Double, height: Double)) -> some HTML {
        let x = Self.width - Self.companionWidth
        return HTMLGroup {
            div(.class("x panel right"), .style(place(x, app.y, Self.companionWidth, app.height))) {}
            div(.class("pt"), .style("left:\(((x + 16) / 2).cssNumber)px;top:\(((app.y + 16) / 2).cssNumber)px")) { "Companion" }
            div(
                .class("talk"),
                .style("left:\(((x + 16) / 2).cssNumber)px;top:\(((app.y + 62) / 2).cssNumber)px;width:\(((Self.companionWidth - 32) / 2).cssNumber)px")
            ) {
                p(.class("me")) { "Find a place to stay in Garmisch for the holidays." }
                p(.class("co")) {
                    i(.class("dot")) {}
                    "Asked Bergferien · 24–28 Dec · 2 guests"
                }
                div(.class("prop")) {
                    span(.class("sg")) { "New thing" }
                    b { "Stays in Garmisch" }
                    span(.class("q")) { "3 places from €140 a night" }
                    div(.class("bts")) {
                        em(.class("p1")) { "Add to Board" }
                        em { "Not now" }
                    }
                }
            }
            div(
                .class("hold"),
                .style(
                    "left:\(((x + 16) / 2).cssNumber)px;top:\(((app.y + app.height - 56) / 2).cssNumber)px;width:\(((Self.companionWidth - 32) / 2).cssNumber)px"
                )
            ) { "Hold the key to talk" }
        }
    }

    private func switcher(at app: (x: Double, y: Double, width: Double, height: Double)) -> some HTML {
        HTMLGroup {
            div(.class("x dim"), .style(place(app.x, app.y, app.width, app.height))) {}
            div(.class("x sw"), .style(place(190, 290, 800, 240))) {
                for (index, name) in ["Notes", "Browser", "Stays in Garmisch", "Maps"].enumerated() {
                    div(.class(index == 1 ? "card cur" : "card")) {
                        b {}
                        span { name }
                    }
                }
            }
        }
    }

    private var bar: some HTML {
        let words = HTMLGroup {
            span(.class(over == .board ? "bt on" : "bt")) { "Board" }
            span(.class(over == .apps ? "bt on" : "bt")) { "Apps" }
        }
        let keyBlock = span(.class("key \(key.rawValue)")) {
            if key == .work {
                i {}
                i {}
                i {}
            }
        }
        return HTMLGroup {
            switch edge {
            case .top, .bottom:
                div(.class("x bar"), .style(place(0, edge == .top ? 0 : Self.height - Self.bar, Self.width, Self.bar))) {
                    span(.class("st")) { words }
                    span(.class("mid")) { "Wed 25 Nov · 16:42 · 11 h left" }
                    span(.class("en")) {
                        if let keyLine { span(.class("kl \(key.rawValue)")) { keyLine } }
                        keyBlock
                    }
                }
            case .side:
                div(.class("x bar v"), .style(place(0, 0, Self.sideBar, Self.height))) {
                    span(.class("st v")) { words }
                    span(.class("mid v")) { "16:42" }
                    span(.class("en v")) { keyBlock }
                }
                if let keyLine {
                    div(.class("fly \(key.rawValue)"), .style("left:\(((Self.sideBar + 8) / 2).cssNumber)px;bottom:7px")) { keyLine }
                }
            }
        }
    }
}

private struct TabletScreens: HTML {
    let screens: [TabletScreen]

    var body: some HTML {
        div(.class("tabs")) { for screen in screens { screen } }
    }
}

// MARK: - Lock screens

/// The lock screens' photos, and the two inks measured for each, locked and recognised (measure_lock.py).
private enum Photos {
    static let regular = ["Wednesday 25 November", "Train in 32 min · rest day"]
    static let moment = ["Wednesday 25 November", "Platform 2 · leaves 17:02"]
    static let train = LockScreen.Lead.thing(name: "Train to Garmisch", value: "12 min", progress: .bar(0.4))

    static func valley(recognised: Bool = false) -> LockScreen.Backdrop {
        recognised
            ? LockScreen.Backdrop(file: "lock-valley", cutout: "lock-valley-front", treatment: nil, ink: "#00273D", clockInk: "#0F2C00")
            : LockScreen.Backdrop(file: "lock-valley", cutout: "lock-valley-front", ink: "#143143", clockInk: "#011D2E")
    }

    static func ridge(_ ink: String, recognised: Bool = false) -> LockScreen.Backdrop {
        LockScreen.Backdrop(
            file: "lock-zugspitze-ridge", treatment: recognised ? nil : LockScreen.Backdrop.locked, ink: ink, clockInk: recognised ? ink : "#10171B")
    }
}

/// "Reads: every part, on this photo": every part reads under 98 % of its letters, as Pictures measured it.
private let reads = "Reads: every part, on this photo (Pictures)."

private struct PhoneLocks: HTML {
    let screens: [(LockScreen, String, String, Bool)]

    init() throws {
        let width = 225.0
        screens = [
            (
                try LockScreen(device: .phone, backdrop: Photos.valley(), lead: .clock("16:42", stretch: 62), lines: Photos.regular, shownWidth: width),
                "Regular", "Photo, clock, subtitle. The default.", true
            ),
            (
                try LockScreen(
                    device: .phone, backdrop: LockScreen.Backdrop(file: "lock-eibsee", ink: "#27292C", clockInk: "#0E1916"),
                    lead: .clock("16:42", stretch: 72), lines: ["Wednesday 25 November", "Train in 32 min"],
                    kept: [
                        LockScreen.Kept(name: "Calendar", value: .number("19:30"), line: "Dinner"),
                        LockScreen.Kept(name: "Workout", value: .marks(done: 3, of: 7), line: "3 of 7"),
                    ], shownWidth: width),
                "With kept things", "Two gauges the owner keeps (States: at a glance).", true
            ),
            (
                try LockScreen(
                    device: .phone, backdrop: LockScreen.Backdrop(file: "lock-zugspitze", ink: "#272A27", clockInk: "#141714"), lead: Photos.train,
                    lines: Photos.moment, status: "16:42", shownWidth: width),
                "A moment: time running out", "The train takes the clock’s place; the time goes to where it is on the Board.", true
            ),
            (
                try LockScreen(
                    device: .phone, backdrop: LockScreen.Backdrop(file: "lock-munich-night", ink: "#2D2824", clockInk: "#10171E"),
                    lead: .thing(name: "Train to Garmisch", value: "Pay €186?", progress: .waiting(done: 3, of: 5)),
                    lines: ["Two seats on the 17:02", "Press the key to decide"], status: "16:42", shownWidth: width),
                "A moment: waiting for you", "The ring where it waits (Patterns). The key decides.", true
            ),
            (
                try LockScreen(
                    device: .phone, backdrop: LockScreen.Backdrop(file: "lock-zugspitze", ink: "#272A27", clockInk: "#141714"),
                    lead: .thing(name: "Trip to Garmisch", value: "11 days", progress: .none), lines: ["Wednesday 25 November"], status: "16:42",
                    shownWidth: width),
                "Chosen by the owner", "The trip is the lock screen and brings its own picture.", true
            ),
            (
                try LockScreen(
                    device: .phone, backdrop: LockScreen.Backdrop(file: nil, treatment: nil, ink: "#B8D7EA", clockInk: "#A5DCFD"),
                    lead: .clock("16:42", stretch: 62), lines: ["Wednesday 25 November"], shownWidth: width),
                "At night (open)", "Only the clock and the date, in the photo’s colour made light.", false
            ),
        ]
    }

    var body: some HTML {
        p(.class("note")) {
            "The first screen on every device: your photo, framed by the system; the clock; what matters now. Locked, the photo is not processed; recognised, it processes. Kept things are your choice."
        }
        div(.class("set locks")) {
            for (screen, title, text, measured) in screens {
                Figure(title: title, text: text, note: measured ? reads : nil) { screen }
            }
        }
        p(.class("foot")) { OwnerPhotos() }
    }
}

private struct BigLocks: HTML {
    let screens: [(LockScreen, String, String)]

    init() throws {
        screens = [
            (
                try LockScreen(
                    device: .tablet, backdrop: LockScreen.Backdrop(file: "lock-eibsee-reflect", ink: "#0F1720", clockInk: "#0F1720"),
                    lead: .clock("16:42", stretch: 72), lines: Photos.regular, shownWidth: 354),
                "Tablet · 1180 × 820", "The phone’s column at the top left; margins 48 and 64 (Space)."
            ),
            (
                try LockScreen(
                    device: .tablet,
                    backdrop: LockScreen.Backdrop(
                        file: "lock-zugspitze-ridge", cutout: "lock-zugspitze-ridge-front", ink: "#272F33", clockInk: "#10171B"),
                    lead: Photos.train, lines: Photos.moment, status: "Wed 25 Nov · 16:42", shownWidth: 354),
                "Tablet · a moment", ""
            ),
            (
                try LockScreen(
                    device: .pc, backdrop: LockScreen.Backdrop(file: "lock-munich-night", ink: "#242A2F", clockInk: "#11171C"),
                    lead: .clock("16:42", stretch: 62), lines: Photos.regular, shownWidth: 384),
                "PC · 2560 × 1440", "The same column; margins 96. After unlocking, the bar and the windows come over the photo."
            ),
            (
                try LockScreen(
                    device: .home, backdrop: Photos.ridge("#232A2E"), lead: .clock("16:42", stretch: 72), lines: Photos.regular, shownWidth: 272),
                "Home device · 544 × 544",
                "Apple HomeView’s 7-inch square screen (1088 × 1088 px), tilting. The phone’s column at x 1.45. No key, no navigation bar, nothing of the Board at the bottom."
            ),
            (
                try LockScreen(device: .home, backdrop: Photos.ridge("#27292B"), lead: Photos.train, lines: Photos.moment, status: "16:42", shownWidth: 272),
                "Home device · a moment", ""
            ),
        ]
    }

    var body: some HTML {
        div(.class("set locks")) {
            for (screen, title, text) in screens { Figure(title: title, text: text, note: reads) { screen } }
        }
    }
}

/// The phone or the home device, scrolled: the photo moves up whole and the Board follows right under it, on paper.
private struct ScrolledIntoTheBoard: HTML {
    let lock: LockScreen
    let shownWidth: Double

    var body: some HTML {
        let device = lock.device
        let scale = shownWidth / device.width
        let grow = device.growth
        div(.class("sheet-frame"), .style("width:\(shownWidth.cssNumber)px;height:\((device.height * scale).rounded().cssNumber)px;border-radius:\((device.radius * scale).rounded().cssNumber)px")) {
            div(.style("transform:scale(\(scale.cssNumber));transform-origin:0 0")) {
                div(.style("transform:translateY(-\((device.height * 0.55).rounded().cssNumber)px)")) {
                    lock
                    div(
                        .class("sheet-board"),
                        .style(
                            "width:\(device.width.cssNumber)px;height:\(device.height.cssNumber)px;gap:\((12 * grow).rounded().cssNumber)px;padding:\((16 * grow).rounded().cssNumber)px;grid-auto-rows:\((device.width * 0.4).rounded().cssNumber)px"
                        )
                    ) {
                        for span in [4, 2, 2, 4, 2, 2] { i(.style("grid-column:span \(span)")) {} }
                    }
                }
            }
        }
    }
}

/// The tablet or the PC, unlocked: the same photo stays as the desktop; the bar and a window come over it.
private struct Desktop: HTML {
    let device: LockScreen.Device
    let photo: String
    let shownWidth: Double

    var body: some HTML {
        let scale = shownWidth / device.width
        let (w, h, bar) = (device.width, device.height, 48.0)
        div(.class("sheet-frame"), .style("width:\(shownWidth.cssNumber)px;height:\((h * scale).rounded().cssNumber)px;border-radius:\((device.radius * scale).rounded().cssNumber)px")) {
            div(.style("transform:scale(\(scale.cssNumber));transform-origin:0 0")) {
                div(
                    .class("desktop"),
                    .style("width:\(w.cssNumber)px;height:\(h.cssNumber)px;border-radius:\(device.radius.cssNumber)px;background-image:\(ConceptPath.imageSet(photo, "jpg"))")
                ) {
                    div(.class("desk-bar"), .style("height:\(bar.cssNumber)px")) {
                        span { "Board" }
                        span(.class("dim")) { "Apps" }
                        span(.class("time")) { "Wed 25 Nov · 16:42" }
                        span(.class("key")) {}
                    }
                    div(
                        .class("window"),
                        .style(
                            "left:\((w * 0.2).rounded().cssNumber)px;top:\((bar + h * 0.1).rounded().cssNumber)px;width:\((w * 0.55).rounded().cssNumber)px;height:\((h * 0.7).rounded().cssNumber)px"
                        )
                    ) {
                        for (height, width) in [(22, 40), (10, 90), (10, 84), (10, 88), (10, 70), (10, 86), (10, 80)] {
                            i(.style("height:\(height)px;width:\(width)%")) {}
                        }
                    }
                }
            }
        }
    }
}

private struct FromTheLockScreen: HTML {
    let phone: [(any HTML, String, String, Bool)]
    let big: [(any HTML, String, String, Bool)]

    init() throws {
        let homeLocked = try LockScreen(device: .home, backdrop: Photos.ridge("#232A2E"), lead: .clock("16:42", stretch: 72), lines: Photos.regular, shownWidth: 228.5)
        let homeRecognised = try LockScreen(
            device: .home, backdrop: Photos.ridge("#022332", recognised: true), lead: .clock("16:42", stretch: 72), lines: Photos.regular, shownWidth: 228.5)
        let phoneRecognised = try LockScreen(
            device: .phone, backdrop: Photos.valley(recognised: true), lead: .clock("16:42", stretch: 62), lines: Photos.regular, shownWidth: 187.5)
        phone = [
            (
                try LockScreen(device: .phone, backdrop: Photos.valley(), lead: .clock("16:42", stretch: 62), lines: Photos.regular, shownWidth: 187.5),
                "Phone · locked", "Not processed (States): the glance.", true
            ),
            (phoneRecognised, "Phone · recognised", "It processes, 400 ms; the words cross-fade to their own colour.", true),
            (
                ScrolledIntoTheBoard(
                    lock: try LockScreen(
                        device: .phone, backdrop: Photos.valley(recognised: true), lead: .clock("16:42", stretch: 62), lines: Photos.regular, shownWidth: 375),
                    shownWidth: 187.5),
                "Phone · scrolling into the Board",
                "The photo moves up whole, the Board follows on paper, no image behind it. The Board follows only once you are recognised (proposed); the key stays the companion’s.",
                false
            ),
            (homeLocked, "Home device · locked", "", true),
            (homeRecognised, "Home device · recognised", "", true),
            (
                ScrolledIntoTheBoard(
                    lock: try LockScreen(
                        device: .home, backdrop: Photos.ridge("#022332", recognised: true), lead: .clock("16:42", stretch: 72), lines: Photos.regular,
                        shownWidth: 544),
                    shownWidth: 228.5),
                "Home device · scrolling into the Board", "The same sheet, as the dates under a calendar’s picture. No word between them.", false
            ),
        ]
        big = [
            (
                try LockScreen(
                    device: .tablet, backdrop: LockScreen.Backdrop(file: "lock-eibsee-reflect", ink: "#0F1720", clockInk: "#0F1720"),
                    lead: .clock("16:42", stretch: 72), lines: Photos.regular, shownWidth: 306.8),
                "Tablet · locked", "", true
            ),
            (
                Desktop(device: .tablet, photo: "lock-eibsee-reflect", shownWidth: 306.8), "Tablet · unlocked",
                "The same photo stays as the desktop; the bar and a window come over it.", false
            ),
            (
                try LockScreen(
                    device: .pc, backdrop: LockScreen.Backdrop(file: "lock-munich-night", ink: "#242A2F", clockInk: "#11171C"),
                    lead: .clock("16:42", stretch: 62), lines: Photos.regular, shownWidth: 307.2),
                "PC · locked", "", true
            ),
            (
                Desktop(device: .pc, photo: "lock-munich-night", shownWidth: 307.2), "PC · unlocked",
                "The same; the photo never carries text here, the bar and windows have their own surfaces.", false
            ),
        ]
    }

    var body: some HTML {
        p(.class("note")) {
            "From the lock screen on, two behaviours (user, 2026-12-14). "
            b { "Phone and home device" }
            ": one sheet you scroll; the Board follows right under the photo and has no image behind it; the photo belongs to the lock screen only. "
            b { "Tablet and PC" }
            ": the photo stays as the desktop; the clock and subtitle leave, the bar and windows come over the same photo."
        }
        div(.class("set locks")) {
            for (screen, title, text, measured) in phone { Figure(title: title, text: text, note: measured ? reads : nil) { AnyBody(screen) } }
        }
        div(.class("set locks")) {
            for (screen, title, text, measured) in big { Figure(title: title, text: text, note: measured ? reads : nil) { AnyBody(screen) } }
        }
    }
}
