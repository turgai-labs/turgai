import BlinkCoreText
import BlinkWeb
import Foundation

/// Asking Turgai for something and keeping it, moved by scrolling: a question is typed and sent, the object the reply
/// made leaves it for Pages, another object uses it, it opens until its page is all there is, and the space it's in shows
/// the others beside it. Then the page makes it small, for what's around it (`WorldStory`): one of its cards loads while a
/// server it ran on is replaced. It's the app's window, or its screen on a phone. What it's about at a moment
/// is in focus, and the page blurs the rest, where a window has the home page's words.
///
/// A second of it is a screen of scrolling. The page's chapters stay for a screen and take another to change, so what's
/// told in one is between twice its place and a second after: left alone, it plays on to there and waits.
struct WeatherStory {
    let form: Form
    let look: Look

    enum Form: String, CaseIterable { case wide, phone }

    static var length: Length { .seconds(15) }

    var scene: Scene {
        let plan: Plan = form == .wide ? .wide : .phone
        return Scene(size: plan.size, length: Self.length, background: Color(sRGB: 0xffffff, alpha: 0)) {
            Ground(size: plan.size) {
                Sidebar(look: look, plan: plan)
                Conversation(look: look, plan: plan)
                Link(look: look, plan: plan)
                WeatherObject(look: look, plan: plan)
                SpaceMenu(look: look).scale(.constant(Scale(clamping: plan.menu.scale))).at(plan.menu.at)
            }
            .font(look.font(plan.type))
        }
    }

    /// What happens, in thousandths of a screen of scrolling.
    enum Beat: Int {
        // Agents
        case typed = 40
        case sent = 440
        case answers = 560
        // Objects
        case made = 2010
        case leaves = 2150
        case clears = 2250
        case lands = 2740
        // Connections
        case links = 4050
        case changes = 4500
        // Pages
        case opens = 5250
        case opened = 5750
        case fills = 6020
        // Spaces
        case closes = 7150
        case closed = 7600
        case lists = 8150
        // Lasting
        case zooms = 9080
        case gathers = 9640
        case zoomed = 10050
        case stops = 10240
        case moves = 10420
        case returns = 10600
        // On their own
        case parts = 11080
        case leavesApp = 11180
        case lives = 11860
        case clearsUp = 12160
        case tells = 12280
        case follows = 12500
        // Extended
        case extends = 13120
        case arrives = 13760

        func later(_ thousandths: Int = 0) -> Cue { Cue("\(self)", at: .milliseconds(rawValue + thousandths)) }
    }

    /// Where things are, and how the words break.
    struct Plan {
        let size: Size
        /// How big what's read is, and how far its lines are apart.
        let type: Distance
        let line: Double
        /// How far a message's words are from its edge.
        let inset: Double
        let typing: Typing
        let question: (at: Point, size: Size)
        /// The message field: its leading edge, its bottom, how wide it is, and how tall with one line or all of them.
        let field: (x: Double, bottom: Double, width: Double, one: Double, all: Double)
        let stamps: (voice: Point, send: Point, side: Distance)
        let reply: (at: Point, width: Double, lines: [String])
        /// The sidebar: how wide it is, or all there is on a phone, where the conversation is over it.
        let sidebar: (width: Double, coversAll: Bool)
        /// How far down the top row of the app is, and how big its buttons are.
        let top: (y: Double, button: Distance)
        /// How far down the sidebar's titles and its conversation are, and how big a title is.
        let titles: (pages: Double, conversations: Double, row: Double, size: Distance)
        /// Pages' cards: how big, where the first is, and the second.
        let cards: (scale: Double, first: Point, second: Point)
        let menu: (scale: Double, at: Point)
        let page: WeatherPage.Plan
        /// What's in focus, in the order it is.
        let lights: (field: Area, messages: Area, flight: Area, cards: Area, page: Area, menu: Area)

        /// A part of the app, by its edges.
        struct Area {
            let left, top, right, bottom: Double
        }

        /// Where a part as big as the scene goes.
        var middle: Point { Point(x: size.width.points / 2, y: size.height.points / 2) }

        static var wide: Plan {
            Plan(
                size: Size(width: 1200, height: 720), type: 18, line: 26, inset: 16,
                typing: Typing("Can you add a weather forecast using Open-Meteo?"),
                question: (Point(x: 938, y: 158), Size(width: 472, height: 52)),
                field: (430, 696, 644, 52, 52),
                stamps: (Point(x: 1102, y: 670), Point(x: 1154, y: 670), 44),
                reply: (
                    Point(x: 430, y: 232), 400,
                    [
                        "Done. I’ve added a weather object to",
                        "your pages. Open it to see the forecast.",
                    ]
                ),
                sidebar: (400, false), top: (64, 44), titles: (140, 384, 440, 26),
                cards: (1.04, Point(x: 110, y: 256), Point(x: 290, y: 256)),
                menu: (1.06, Point(x: 139, y: 208)),
                page: WeatherPage.Plan(
                    days: WeatherPage.week, middle: Point(x: 800, y: 360),
                    size: Size(width: 800, height: 720), title: Point(x: 810, y: 64), close: Point(x: 482, y: 64),
                    city: (Point(x: 810, y: 134), 700), now: (Point(x: 700, y: 240), 92, 72), first: 496, apart: 104.5,
                    names: 352, ground: 692, degree: 23),
                lights: (
                    Area(left: 440, top: 622, right: 1200, bottom: 720),
                    Area(left: 440, top: 96, right: 1200, bottom: 366),
                    Area(left: 0, top: 96, right: 1200, bottom: 366),
                    Area(left: 0, top: 112, right: 392, bottom: 362),
                    Area(left: 464, top: 0, right: 1200, bottom: 720),
                    Area(left: 0, top: 0, right: 392, bottom: 362)
                ))
        }
        static var phone: Plan {
            Plan(
                size: Size(width: 390, height: 388), type: 17, line: 24, inset: 16,
                typing: Typing("Can you add a weather\nforecast using Open-Meteo?"),
                question: (Point(x: 243, y: 104), Size(width: 262, height: 72)),
                field: (16, 368, 262, 48, 72), stamps: (Point(x: 306, y: 344), Point(x: 356, y: 344), 44),
                reply: (
                    Point(x: 16, y: 152), 296,
                    [
                        "Done. I’ve added a weather",
                        "object to your pages. Open it",
                        "to see the forecast.",
                    ]
                ),
                sidebar: (390, true), top: (34, 40), titles: (82, 302, 348, 22),
                cards: (1.04, Point(x: 102, y: 188), Point(x: 288, y: 188)),
                menu: (1, Point(x: 124, y: 166)),
                page: WeatherPage.Plan(
                    days: Array(WeatherPage.week.suffix(4)), middle: Point(x: 195, y: 194),
                    size: Size(width: 390, height: 388), title: Point(x: 195, y: 34), close: Point(x: 36, y: 34),
                    city: (Point(x: 195, y: 82), 358), now: (Point(x: 54, y: 146), 60, 46), first: 54, apart: 94,
                    names: 206, ground: 376, degree: 10),
                lights: (
                    Area(left: 0, top: 292, right: 390, bottom: 388),
                    Area(left: 0, top: 56, right: 390, bottom: 284),
                    Area(left: 0, top: 56, right: 390, bottom: 284),
                    Area(left: 0, top: 62, right: 390, bottom: 278),
                    Area(left: 0, top: 0, right: 390, bottom: 388),
                    Area(left: 0, top: 0, right: 390, bottom: 278)
                ))
        }
    }

    /// What's in focus as the story goes, for the page's stylesheet, which blurs all the page around it: its edges from
    /// the app's top left, in widths of the app, animated with the story's scrolling.
    private static func focus(_ form: Form) -> String {
        let plan: Plan = form == .wide ? .wide : .phone
        let (lights, width) = (plan.lights, plan.size.width.points)
        let world: WorldStory.Plan = form == .wide ? .wide : .phone
        let alone = (
            cards: Plan.Area(
                left: world.weather.x, top: world.weather.y, right: world.workouts.x + world.workouts.width,
                bottom: world.weather.y + world.weather.height),
            screens: Plan.Area(left: world.weather.x, top: 0, right: width, bottom: plan.size.height.points * 0.96)
        )
        let moves: [(from: Int, to: Int, area: Plan.Area)] = [
            (Beat.sent.rawValue, Beat.sent.rawValue + 200, lights.messages),
            (Beat.leaves.rawValue - 60, Beat.leaves.rawValue + 140, lights.flight),
            (Beat.lands.rawValue - 60, Beat.lands.rawValue + 200, lights.cards),
            (Beat.opens.rawValue, Beat.opened.rawValue, lights.page),
            (Beat.closes.rawValue, Beat.closed.rawValue, lights.menu),
            // All of the page.
            (
                Beat.zooms.rawValue, Beat.gathers.rawValue,
                Plan.Area(left: -width, top: -width, right: 2 * width, bottom: 3 * width)
            ),
            (Beat.leavesApp.rawValue, Beat.lives.rawValue, alone.cards),
            (Beat.extends.rawValue - 120, Beat.extends.rawValue + 60, alone.screens),
        ]
        func frame(_ time: Int, _ area: Plan.Area) -> String {
            String(
                format: "%.2f%% { --left: %.4f; --top: %.4f; --right: %.4f; --bottom: %.4f; }",
                100 * Double(time) / (length.seconds * 1000), area.left / width, area.top / width,
                area.right / width, area.bottom / width)
        }
        var (area, frames) = (lights.field, [frame(0, lights.field)])
        for move in moves {
            frames += [frame(move.from, area), frame(move.to, move.area)]
            area = move.area
        }
        frames.append(frame(Int(length.seconds * 1000), area))
        return "@keyframes focus-\(form.rawValue) { \(frames.joined(separator: " ")) }"
    }

    /// How the page makes the app's window small and then takes it away, and the pattern behind it before that.
    private static func window(_ form: Form) -> String {
        let size = (form == .wide ? Plan.wide : Plan.phone).size
        let (scale, middle) = (form == .wide ? WorldStory.Plan.wide : WorldStory.Plan.phone).window
        let width = size.width.points
        let small = String(
            format: "--small: %.4f; --aside: %.4f; --up: %.4f;", scale, (middle.x - width / 2) / width,
            (middle.y - size.height.points / 2) / width)
        func at(_ beat: Beat, _ more: Int = 0) -> String {
            String(format: "%.2f%%", 100 * Double(beat.rawValue + more) / (length.seconds * 1000))
        }
        return """
            @keyframes window-\(form.rawValue) { \
            \(at(.zooms)) { --small: 1; --aside: 0; --up: 0; animation-timing-function: ease-in-out; } \
            \(at(.zoomed)) { \(small) } \(at(.parts)) { \(small) --here: 1; } \
            \(at(.parts, 200)), to { \(small) --here: 0; } }
            """
    }

    /// The pattern behind the app goes as its parts gather on the servers, and is back as they leave them; and the
    /// concept's screens come one after another.
    private static var pattern: String {
        func at(_ beat: Beat, _ more: Int) -> String {
            String(format: "%.2f%%", 100 * Double(beat.rawValue + more) / (length.seconds * 1000))
        }
        let screens = [(0, -640), (1, 330), (2, 600)].map { place, more in
            "@keyframes screen-\(place) { from, \(at(.arrives, more)) { --shown: 0; } \(at(.arrives, more + 240)), to { --shown: 1; } }"
        }
        return """
            @keyframes parts-leave { \(at(.gathers, -120)) { --here: 1; } \(at(.gathers, 60)) { --here: 0; } \
            \(at(.leavesApp, 120)) { --here: 0; } \(at(.leavesApp, 420)), to { --here: 1; } }
            \(screens.joined(separator: "\n"))
            @keyframes land { from, \(at(.arrives, -20)) { --shown: 0; } \(at(.arrives, 0)), to { --shown: 1; } }
            """
    }

    /// The story on each screen in each theme, moving with the page's section of its name.
    static func write(to folder: URL) throws {
        let font = URL(fileURLWithPath: "scripts/ConceptMotion/Geist/Geist-Latin.ttf")
        let typeface = try Typeface(name: "Geist", bytes: [UInt8](try Data(contentsOf: font)))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try (Form.allCases.map(focus) + Form.allCases.map(window) + [pattern]).joined(separator: "\n")
            .write(to: folder.appending(path: "story-focus.css"), atomically: true, encoding: .utf8)
        for form in Form.allCases {
            for theme in Theme.all {
                let look = Look(typeface: typeface, theme: theme)
                let scenes = [
                    ("story", WeatherStory(form: form, look: look).scene),
                    ("world", WorldStory(form: form, look: look).scene),
                    ("servers", WorldStory(form: form, look: look).back),
                ]
                for (name, scene) in scenes {
                    let composition = Composition(scene, measure: .coreText)
                    let drawing = SVGRenderer.drawing(of: composition, playing: .scrolling(ScrollSection("story")))
                    // The page it's in has the typeface already.
                    let bare = drawing.replacing(/@font-face\{[^}]*\}/, with: "")
                    try bare.write(
                        to: folder.appending(path: "\(name)-\(form.rawValue)-\(theme.name).svg"), atomically: true,
                        encoding: .utf8)
                }
            }
        }
    }
}

/// The colours the app has in a theme, as its design system says them.
struct Theme {
    let name: String
    let canvas, sidebar, surface, ink, quiet, hairline, yellow, blue, accent, yours, agents, field, fieldEdge,
        idle: Color

    /// Words on yellow, in either theme.
    static var onYellow: Color { Color(sRGB: 0x20313d) }
    static var all: [Theme] { [light, dark] }

    static var light: Theme {
        Theme(
            name: "light", canvas: .white, sidebar: Color(sRGB: 0xf4f4f5), surface: .white, ink: Color(sRGB: 0x101214),
            quiet: Color(sRGB: 0x76767b), hairline: Color(sRGB: 0xd9d9dc), yellow: Color(sRGB: 0xf4c542),
            blue: Color(sRGB: 0x2864e8), accent: Color(sRGB: 0xb83b30), yours: Color(sRGB: 0xf6d26c),
            agents: Color(sRGB: 0x5786ed), field: Color(sRGB: 0xf3f6fe), fieldEdge: Color(sRGB: 0xc3d2f7),
            idle: Color(sRGB: 0xe3e4e8))
    }
    static var dark: Theme {
        Theme(
            name: "dark", canvas: Color(sRGB: 0x09151e), sidebar: Color(sRGB: 0x0f1e29), surface: Color(sRGB: 0x1b2f3e),
            ink: Color(sRGB: 0xf2f5f7), quiet: Color(sRGB: 0x9dabb5), hairline: Color(sRGB: 0x2c4152),
            yellow: Color(sRGB: 0xf7d66b), blue: Color(sRGB: 0x2f62d0), accent: Color(sRGB: 0xc4473c),
            yours: Color(sRGB: 0xf7d66b), agents: Color(sRGB: 0x3f66b4), field: Color(sRGB: 0x132330),
            fieldEdge: Color(sRGB: 0x35506a), idle: Color(sRGB: 0x20333f))
    }
}

/// A theme and the typeface everything's set in.
struct Look {
    let typeface: Typeface
    let theme: Theme

    func font(_ size: Distance, _ weight: Font.Weight = .regular) -> Font {
        .custom(typeface, size: size).weight(weight)
    }
    func text(_ string: String, _ size: Distance, _ weight: Font.Weight = .regular, _ color: Color? = nil) -> Text {
        Text(string).font(font(size, weight)).color(color ?? theme.ink)
    }
    func quiet(_ string: String, _ size: Distance, _ weight: Font.Weight = .regular) -> Text {
        text(string, size, weight, theme.quiet)
    }
}

/// Ground of a size with things placed on it by its points: a part made only of placed things has no size of its own to
/// place them in.
struct Ground<Content: Element>: Element {
    let size: Size
    @ElementBuilder let content: () -> Content

    var body: some Element {
        Stack(.layered) {
            Rectangle().size(size).fill(Color(sRGB: 0xffffff, alpha: 0))
            content()
        }
        // Something bigger than the ground hangs over its trailing and bottom edges, and moves nothing.
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// A drawing on a square of 24 points, its lines rounded.
struct Icon: Element {
    let path: String
    let color: Color
    var width: Distance = 2
    var side: Distance = 24

    var body: some Element {
        Path(path, in: Size(width: 24, height: 24)).stroke(color, width: .constant(width))
            .size(Size(width: side, height: side))
    }

    static let chevronDown = "M7 10l5 5 5-5"
    static let chevronRight = "M9 6l6 6-6 6"
    static let chevronLeft = "M15 6l-6 6 6 6"
    static let cross = "M6 6l12 12M18 6L6 18"
    static let sidebar = "M6 4h12a3 3 0 0 1 3 3v10a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3V7a3 3 0 0 1 3-3zM9.5 4v16"
    static let sliders =
        "M3 8h9M18 8h3M3 16h3M12 16h9M12 8a3 3 0 1 0 6 0a3 3 0 1 0-6 0M6 16a3 3 0 1 0 6 0a3 3 0 1 0-6 0"
    static let compose = "M11 4H6a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-5M18 3l3 3-9 9H9v-3z"
    static let check = "M5 12l5 5L20 7"
    static let runner = "M14 3a2 2 0 1 0 0 4a2 2 0 1 0 0-4M4 21l4-4 1-3M20 13l-4-1-2-3-4-1-4 3M12 9l-3 5 4 3v5"
    static let plus = "M12 4v16M4 12h16"
    static let up = "M12 20V4M5 11l7-7 7 7"
    static let voice = "M3 10v4M7.5 7v10M12 4v16M16.5 8v8M21 10v4"
    static let dumbbell = "M8 12h8M8 6v12M16 6v12M4 9v6M20 9v6"
    static let fog = "M7 14a4 4 0 0 1 .5-8A5 5 0 0 1 17 7a3.5 3.5 0 0 1 0 7zM5 18h14M8 22h8"
    static let rain = "M7 14a4 4 0 0 1 .5-8A5 5 0 0 1 17 7a3.5 3.5 0 0 1 0 7zM8 18l-1 3M13 18l-1 3M18 18l-1 3"
    static let cloud = "M7 18a4.5 4.5 0 0 1 .5-9A5.5 5.5 0 0 1 18 10a4 4 0 0 1 0 8z"
    static let sun =
        "M12 7a5 5 0 1 0 0 10a5 5 0 1 0 0-10M12 1v2M12 21v2M1 12h2M21 12h2M4 4l1.5 1.5M18.5 18.5L20 20M4 20l1.5-1.5M18.5 5.5L20 4"
}

/// How a question is typed: a key at a time.
struct Typing {
    let string: String
    /// How much scrolling a key takes, in thousandths of a screen.
    static let key = 8

    init(_ string: String) { self.string = string }

    /// When the second line starts, after the first key; none when it has only one.
    var toSecondLine: Int? {
        string.firstIndex(of: "\n").map { Self.key * string.distance(from: string.startIndex, to: $0) }
    }

    /// How much of it is there. Spaces aren't revealed, so only the letters count.
    var shown: Track<Double> {
        let letters = string.map { $0.isWhitespace ? 0 : 1 }
        let all = letters.reduce(0, +)
        var (come, track) = (0, Track(0.0).hold(until: WeatherStory.Beat.typed.later()))
        for letter in letters {
            come += letter
            track = track.move(to: Double(come) / Double(all), over: .milliseconds(Self.key), .hold)
        }
        return track
    }

    /// Where the cursor is: after the last character that came. A line's break is no character.
    func cursor(in name: String) -> Track<Placement> {
        var track = Track<Placement>(.place(of: name, character: 0, at: .leading))
            .hold(until: WeatherStory.Beat.typed.later())
        var place = 0
        for character in string {
            let isBreak = character == "\n"
            track = track.move(
                to: .place(of: name, character: place, at: isBreak ? .leading : .trailing),
                over: .milliseconds(Self.key), .hold)
            if !isBreak { place += 1 }
        }
        return track
    }
}

private typealias Beat = WeatherStory.Beat

/// A round button of the app.
private struct RoundButton: Element {
    let look: Look
    let icon: String
    let side: Distance

    var body: some Element {
        Stack(.layered) {
            Circle().size(Size(width: side, height: side)).fill(look.theme.surface)
            Circle().size(Size(width: side, height: side)).stroke(look.theme.hairline, width: 1)
            Icon(path: icon, color: look.theme.ink, side: Distance(clamping: side.points * 0.5))
        }
    }
}

/// What the conversation is called, once it's about something.
private struct Subject: Element {
    let look: Look
    let string: String
    let size: Distance
    let color: Color

    var body: some Element {
        let fade = Length.milliseconds(80)
        Stack(.layered(alignment: .leading)) {
            look.text("New conversation", size, .bold, color)
                .opacity(Track<Opacity>(1).hold(until: Beat.answers.later()).linear(to: 0, over: fade))
            look.text(string, size, .bold, color)
                .opacity(Track<Opacity>(0).hold(until: Beat.answers.later(80)).linear(to: 1, over: fade))
        }
    }
}

/// The question, its answer, and the field they're written in. On a phone it's over the sidebar, and goes aside as the
/// object leaves for Pages.
private struct Conversation: Element {
    let look: Look
    let plan: WeatherStory.Plan

    var body: some Element {
        let all = plan.sidebar.coversAll
        let left = plan.field.x
        let ground = (from: all ? -80 : plan.sidebar.width, width: all ? 560.0 : 4000.0)
        let title = left + (all ? plan.top.button.points + 12 : 0)
        let time = Distance(clamping: plan.type.points * 0.8)
        let question = plan.question
        Ground(size: plan.size) {
            Rectangle().size(Size(width: Distance(clamping: ground.width), height: 4000)).fill(look.theme.canvas)
                .at(Point(x: ground.from + ground.width / 2, y: plan.size.height.points / 2))
            Rectangle().size(Size(width: 1, height: 4000)).fill(look.theme.hairline)
                .at(Point(x: ground.from, y: plan.size.height.points / 2))
            Ground(size: plan.size) {
                if all {
                    RoundButton(look: look, icon: Icon.chevronLeft, side: plan.top.button)
                        .at(Point(x: left + plan.top.button.points / 2, y: plan.top.y))
                }
                Subject(look: look, string: "Weather forecast", size: plan.type, color: look.theme.ink)
                    .at(Point(x: title, y: plan.top.y - 10), anchor: .leading)
                look.quiet("You, Turgai", time).at(Point(x: title, y: plan.top.y + 12), anchor: .leading)
                if !all {
                    look.quiet("Thu 15:20", time)
                        .at(
                            Point(
                                x: question.at.x + question.size.width.points / 2,
                                y: question.at.y - question.size.height.points / 2 - 16), anchor: .trailing
                        )
                        .opacity(
                            Track<Opacity>(0).hold(until: Beat.sent.later(200)).linear(to: 1, over: .milliseconds(80)))
                    look.quiet("Thu 15:21", time).at(Point(x: left, y: plan.reply.at.y - 16), anchor: .leading)
                        .opacity(
                            Track<Opacity>(0).hold(until: Beat.answers.later()).linear(to: 1, over: .milliseconds(80)))
                }
                Reply(look: look, plan: plan)
                Composer(look: look, plan: plan)
                Question(look: look, plan: plan)
            }
            .at(plan.middle)
        }
        .offset(
            Track(Point.zero).hold(until: Beat.clears.later())
                .slowInOut(to: Point(x: all ? 520 : 0, y: 0), over: .milliseconds(450)))
    }
}

/// Where a message is written: its placeholder while nothing is, and its stamps. It grows with what's typed.
private struct Composer: Element {
    let look: Look
    let plan: WeatherStory.Plan

    /// How tall the field is, moved as `value` makes of its height.
    private func tall<Value>(_ value: (Double) -> Value) -> Track<Value> {
        let field = plan.field
        guard let second = plan.typing.toSecondLine else { return Track(value(field.one)) }
        return Track(value(field.one)).hold(until: Beat.typed.later(second))
            .slowOut(to: value(field.all), over: .milliseconds(40)).hold(until: Beat.sent.later())
            .slowInOut(to: value(field.one), over: .milliseconds(100))
    }

    var body: some Element {
        let field = plan.field
        let (typed, sent) = (Beat.typed, Beat.sent)
        let empty = Track<Opacity>(1).hold(until: typed.later()).move(to: 0, over: .milliseconds(10), .hold)
            .hold(until: sent.later()).linear(to: 1, over: .milliseconds(120))
        let ready = Track<Opacity>(0).hold(until: typed.later()).linear(to: 1, over: .milliseconds(60))
            .hold(until: sent.later()).linear(to: 0, over: .milliseconds(100))
        let pressed = Track<Scale>(1).hold(until: sent.later(-50)).slowOut(to: 0.86, over: .milliseconds(50))
            .slowOut(to: 1, over: .milliseconds(100))
        let size = tall { Size(width: Distance(clamping: field.width), height: Distance(clamping: $0)) }
        let place = tall { Point(x: field.x + field.width / 2, y: field.bottom - $0 / 2) }
        let corner = Distance(clamping: field.one / 2)
        Ground(size: plan.size) {
            RoundedRectangle(cornerRadius: corner).size(size).fill(look.theme.field).at(place)
            RoundedRectangle(cornerRadius: corner).size(size).stroke(look.theme.fieldEdge, width: 1).at(place)
            look.quiet("Message · @ to mention", plan.type)
                .at(Point(x: field.x + plan.inset, y: field.bottom - field.one / 2), anchor: .leading).opacity(empty)
            Stamp(color: look.theme.accent, icon: Icon.voice, iconColor: .white, side: plan.stamps.side)
                .at(plan.stamps.voice)
            Stack(.layered) {
                Stamp(color: look.theme.idle, icon: Icon.up, iconColor: look.theme.quiet, side: plan.stamps.side)
                Stamp(color: look.theme.blue, icon: Icon.up, iconColor: .white, side: plan.stamps.side).opacity(ready)
            }
            .scale(pressed).at(plan.stamps.send)
        }
    }
}

/// A square button, leaning as Turgai's stamps do.
private struct Stamp: Element {
    let color: Color
    let icon: String
    let iconColor: Color
    let side: Distance

    var body: some Element {
        Stack(.layered) {
            RoundedRectangle(cornerRadius: 3).size(Size(width: side, height: side)).fill(color).rotation(.degrees(-3))
            Icon(path: icon, color: iconColor)
        }
    }
}

/// The question, one text from the first key to its bubble: what was typed is what's sent.
private struct Question: Element {
    let look: Look
    let plan: WeatherStory.Plan

    /// Where it is: in the field, its first line on the field's, up as the second comes, then in its bubble.
    private var place: Track<Point> {
        let field = plan.field
        let x = field.x + plan.question.size.width.points / 2
        let written = Point(x: x, y: field.bottom - field.all / 2)
        var track = Track(written)
        if let second = plan.typing.toSecondLine {
            track = Track(Point(x: x, y: field.bottom - field.one / 2 + plan.line / 2))
                .hold(until: Beat.typed.later(second)).slowOut(to: written, over: .milliseconds(40))
        }
        return track.hold(until: Beat.sent.later())
            .slowInOut(to: plan.question.at, over: .milliseconds(260))
    }

    var body: some Element {
        let size = plan.question.size
        let middle = Point(x: size.width.points / 2, y: size.height.points / 2)
        let sent = Beat.sent.later()
        Ground(size: plan.size) {
            Ground(size: size) {
                RoundedRectangle(cornerRadius: 3).size(size).fill(look.theme.yours).rotation(.degrees(-0.8))
                    .opacity(Track<Opacity>(0).hold(until: sent).linear(to: 1, over: .milliseconds(60))).at(middle)
                Text(plan.typing.string).lineSpacing(3)
                    .color(Track(look.theme.ink).hold(until: sent).linear(to: Theme.onYellow, over: .milliseconds(60)))
                    .reveal(by: .characters, plan.typing.shown).named("question")
                    .at(Point(x: plan.inset, y: middle.y), anchor: .leading)
                Rectangle().size(Size(width: 2, height: Distance(clamping: plan.line))).fill(look.theme.blue)
                    .at(plan.typing.cursor(in: "question"))
                    .opacity(Track<Opacity>(1).hold(until: sent).move(to: 0, over: .milliseconds(1), .hold))
            }
            .at(place)
        }
    }
}

/// What Turgai answers, a word at a time, its bubble a line taller as each line starts.
private struct Reply: Element {
    let look: Look
    let plan: WeatherStory.Plan

    /// How much scrolling its words take, in thousandths of a screen.
    private static let length = 320
    /// The weather card leaves from the word “weather” in either layout.
    static func object(in plan: WeatherStory.Plan) -> Int {
        let text = plan.reply.lines.joined()
        guard let range = text.range(of: "weather") else { preconditionFailure("Missing weather card anchor") }
        return text.distance(from: text.startIndex, to: range.lowerBound) + "weather".count / 2
    }

    /// How tall the bubble is, moved as `value` makes of its height.
    private func grown<Value>(_ value: (Double) -> Value) -> Track<Value> {
        let counts = plan.reply.lines.map { $0.split(separator: " ").count }
        let all = counts.reduce(0, +)
        let one = plan.line + 2 * plan.inset
        var (before, track) = (0, Track(value(one)))
        for place in counts.indices.dropFirst() {
            before += counts[place - 1]
            track = track.hold(until: Beat.answers.later(60 + Self.length * before / all - 40))
                .slowInOut(to: value(one + plan.line * Double(place)), over: .milliseconds(50))
        }
        return track
    }

    var body: some Element {
        let (at, width) = (plan.reply.at, plan.reply.width)
        let answers = Beat.answers
        Ground(size: plan.size) {
            RoundedRectangle(cornerRadius: 3)
                .size(grown { Size(width: Distance(clamping: width), height: Distance(clamping: $0)) })
                .fill(look.theme.agents).rotation(.degrees(0.6))
                .opacity(Track<Opacity>(0).hold(until: answers.later()).linear(to: 1, over: .milliseconds(60)))
                .at(grown { Point(x: at.x + width / 2, y: at.y + $0 / 2) })
            Text(plan.reply.lines.joined(separator: "\n")).color(.white).lineSpacing(3)
                .reveal(
                    by: .words,
                    Track(0).hold(until: answers.later(60)).linear(to: 1, over: .milliseconds(Self.length))
                )
                .named("reply").at(Point(x: at.x + plan.inset, y: at.y + plan.inset), anchor: .topLeading)
        }
    }
}

/// The space: its name, its pages and its conversations. The page that was there moves aside for the object as it lands.
private struct Sidebar: Element {
    let look: Look
    let plan: WeatherStory.Plan

    var body: some Element {
        let titles = plan.titles
        let (left, right) = (plan.cards.first.x - 83 * plan.cards.scale, plan.cards.second.x + 83 * plan.cards.scale)
        let row = Size(width: Distance(clamping: right - left + 8), height: 50)
        Ground(size: plan.size) {
            Rectangle().size(Size(width: 4000, height: 4000)).fill(look.theme.sidebar)
                .at(Point(x: plan.sidebar.width / 2, y: plan.size.height.points / 2))
            SpaceRow(look: look, plan: plan, left: left, right: right).at(
                plan.middle)
            Ground(size: plan.size) {
                look.text("Pages", titles.size, .bold).at(Point(x: left, y: titles.pages), anchor: .leading)
                Workouts(look: look).scale(.constant(Scale(clamping: plan.cards.scale)))
                    .at(
                        Track(plan.cards.first).hold(until: Beat.lands.later(-220))
                            .slowInOut(to: plan.cards.second, over: .milliseconds(260)))
            }
            .at(plan.middle)
            Ground(size: plan.size) {
                look.text("Conversations", titles.size, .bold)
                    .at(Point(x: left, y: titles.conversations), anchor: .leading)
                Icon(path: Icon.compose, color: look.theme.quiet, side: 22)
                    .at(Point(x: right - 14, y: titles.conversations))
                RoundedRectangle(cornerRadius: 3).size(row).fill(look.theme.blue).rotation(.degrees(0.8))
                    .at(Point(x: (left + right) / 2, y: titles.row))
                Subject(look: look, string: "Weather forecast", size: 17, color: .white)
                    .at(Point(x: left + 10, y: titles.row), anchor: .leading)
            }
            .at(plan.middle)
        }
    }
}

/// The top of the sidebar: which space it is, and who's in it.
private struct SpaceRow: Element {
    let look: Look
    let plan: WeatherStory.Plan
    let left, right: Double

    var body: some Element {
        let side = plan.top.button
        let step = side.points + 10
        let last = right - side.points / 2
        let person = plan.sidebar.coversAll ? last : last - step
        Ground(size: plan.size) {
            Stack(.horizontal, spacing: 6) {
                look.text("Personal", 19, .semibold)
                Icon(path: Icon.chevronDown, color: look.theme.quiet, side: 18)
            }
            .at(Point(x: left, y: plan.top.y), anchor: .leading)
            RoundButton(look: look, icon: Icon.sliders, side: side).at(Point(x: person - step, y: plan.top.y))
            Stack(.layered) {
                RoundedRectangle(cornerRadius: 3).size(Size(width: 32, height: 32)).fill(look.theme.yours)
                look.text("J", 17, .bold, Theme.onYellow)
            }
            .rotation(.degrees(3)).at(Point(x: person, y: plan.top.y))
            if !plan.sidebar.coversAll {
                RoundButton(look: look, icon: Icon.sidebar, side: side).at(Point(x: last, y: plan.top.y))
            }
        }
    }
}

/// The card of a page that was there before: a run, until it learns it's foggy. It loads while its object is taken from a
/// server that stopped to another, and is as it was.
struct Workouts: Element {
    let look: Look

    var body: some Element {
        let size = Size(width: 166, height: 166)
        let changes = Beat.changes
        let outdoors = Track<Opacity>(1).hold(until: changes.later()).linear(to: 0, over: .milliseconds(90))
        let indoors = Track<Opacity>(0).hold(until: changes.later(90)).linear(to: 1, over: .milliseconds(90))
        Ground(size: size) {
            RoundedRectangle(cornerRadius: 20).size(size).fill(look.theme.surface).at(Point(x: 83, y: 83))
            CardTitle(look: look, string: "WORKOUTS").at(Point(x: 83, y: 83))
            Group {
                Group {
                    Icon(path: Icon.runner, color: look.theme.ink, side: 28).at(Point(x: 56, y: 82))
                    look.text("RUN", 20, .semibold).at(Point(x: 78, y: 82), anchor: .leading)
                    look.quiet("6 km, easy pace", 15).at(Point(x: 83, y: 122))
                }
                .opacity(outdoors)
                Group {
                    Icon(path: Icon.dumbbell, color: look.theme.ink, side: 26).at(Point(x: 58, y: 82))
                    look.text("GYM", 20, .semibold).at(Point(x: 78, y: 82), anchor: .leading)
                    look.quiet("Full body, 45 min", 15).at(Point(x: 83, y: 122))
                }
                .opacity(indoors)
            }
            .opacity(
                Track<Opacity>(1).hold(until: Beat.stops.later(40)).linear(to: 0, over: .milliseconds(50))
                    .hold(until: Beat.returns.later()).linear(to: 1, over: .milliseconds(90)))
            Group {
                RoundedRectangle(cornerRadius: 6).size(Size(width: 104, height: 26)).fill(look.theme.idle)
                    .at(Point(x: 83, y: 82))
                RoundedRectangle(cornerRadius: 6).size(Size(width: 128, height: 16)).fill(look.theme.idle)
                    .at(Point(x: 83, y: 122))
            }
            .opacity(
                Track<Opacity>(0).hold(until: Beat.stops.later(60)).linear(to: 1, over: .milliseconds(60))
                    .slowInOut(to: 0.45, over: .milliseconds(80)).slowInOut(to: 1, over: .milliseconds(80))
                    .hold(until: Beat.returns.later(-20)).linear(to: 0, over: .milliseconds(60)))
        }
    }
}

/// One object telling another: a message going from the weather to the workouts.
private struct Link: Element {
    let look: Look
    let plan: WeatherStory.Plan

    var body: some Element {
        let (first, second, scale) = (plan.cards.first, plan.cards.second, plan.cards.scale)
        let from = Point(x: first.x + 40 * scale, y: first.y + 83 * scale)
        let to = Point(x: second.x - 40 * scale, y: second.y + 83 * scale)
        let under = Point(x: (from.x + to.x) / 2, y: from.y + 36 * scale)
        let links = Beat.links.later()
        Ground(size: plan.size) {
            Line(from: Placement(from), through: Placement(under), to: Placement(to))
                .stroke(look.theme.yellow, width: .constant(Distance(clamping: 4 * scale)))
                .trim(to: Track(0).hold(until: links).slowInOut(to: 1, over: .milliseconds(450)))
            Circle().size(Size(width: 16, height: 16)).fill(look.theme.blue).scale(.constant(Scale(clamping: scale)))
                .at(Track(from).hold(until: links).move(to: to, through: under, over: .milliseconds(450), .slowInOut))
        }
        .opacity(
            Track<Opacity>(0).hold(until: links).linear(to: 1, over: .milliseconds(50))
                .hold(until: Beat.changes.later(260)).linear(to: 0, over: .milliseconds(200)))
    }
}

private struct CardTitle: Element {
    let look: Look
    let string: String

    var body: some Element {
        Ground(size: Size(width: 166, height: 166)) {
            look.quiet(string, 14, .semibold).at(Point(x: 19, y: 28), anchor: .leading)
            Icon(path: Icon.chevronRight, color: look.theme.quiet, side: 20).at(Point(x: 143, y: 28))
        }
    }
}

/// The object Turgai made, one shape all its life: a stamp on the word that names it, a card in Pages, and a page that
/// grows until it's where the conversation was.
private struct WeatherObject: Element {
    let look: Look
    let plan: WeatherStory.Plan

    /// A value held as a stamp's, moved into a card's as it lands, a page's as it opens, and back.
    private func life<Value>(_ stamp: Value, _ card: Value, _ page: Value) -> Track<Value> {
        return Track(stamp).hold(until: Beat.lands.later()).slowInOut(to: card, over: .milliseconds(220))
            .hold(until: Beat.opens.later())
            .slowInOut(to: page, over: .milliseconds(Beat.opened.rawValue - Beat.opens.rawValue))
            .hold(until: Beat.closes.later())
            .slowInOut(to: card, over: .milliseconds(Beat.closed.rawValue - Beat.closes.rawValue))
    }

    var body: some Element {
        let (card, scale) = (plan.cards.first, plan.cards.scale)
        let flight = Length.milliseconds(Beat.lands.rawValue - Beat.leaves.rawValue)
        let aside = Point(x: card.x + 180 * scale, y: card.y - 20)
        let place = Track<Placement>(.place(of: "reply", character: Reply.object(in: plan))).hold(until: Beat.leaves.later())
            .move(to: Placement(card), through: Placement(aside), over: flight, .slowInOut)
            .hold(until: Beat.opens.later())
            .slowInOut(to: Placement(plan.page.middle), over: .milliseconds(Beat.opened.rawValue - Beat.opens.rawValue))
            .hold(until: Beat.closes.later())
            .slowInOut(to: Placement(card), over: .milliseconds(Beat.closed.rawValue - Beat.closes.rawValue))
        let born = Track<Scale>(0).hold(until: Beat.made.later()).slowOut(to: 1, over: .milliseconds(120))
        let shown = Track<Opacity>(0).hold(until: Beat.lands.later(140)).linear(to: 1, over: .milliseconds(120))
            .hold(until: Beat.opens.later()).linear(to: 0, over: .milliseconds(90))
            .hold(until: Beat.closed.later(-60)).linear(to: 1, over: .milliseconds(120))
        let side = Distance(clamping: 166 * scale)
        let mark = plan.line * 1.4
        Ground(size: plan.size) {
            Ground(size: plan.size) {
                RoundedRectangle(cornerRadius: life(5, Distance(clamping: 20 * scale), 0))
                    .size(
                        life(
                            Size(width: Distance(clamping: mark), height: Distance(clamping: mark)),
                            Size(width: side, height: side), plan.page.size)
                    )
                    .fill(life(look.theme.yellow, look.theme.surface, look.theme.surface))
                    .rotation(
                        Track<Angle>(.degrees(-9)).hold(until: Beat.leaves.later()).slowInOut(
                            to: .degrees(360), over: flight)
                    )
                    .scale(born).at(place)
                Icon(path: Icon.fog, color: Theme.onYellow, side: Distance(clamping: mark * 0.65)).scale(born)
                    .opacity(Track<Opacity>(1).hold(until: Beat.lands.later()).linear(to: 0, over: .milliseconds(80)))
                    .at(place)
                WeatherCard(look: look)
                    .scale(.constant(Scale(clamping: scale))).opacity(shown).at(card)
            }
            WeatherPage(look: look, plan: plan)
                .opacity(Track<Opacity>(1).hold(until: Beat.closes.later(-50)).linear(to: 0, over: .milliseconds(120)))
        }
    }
}

/// What the weather's card says.
struct WeatherCard: Element {
    let look: Look

    var body: some Element {
        Ground(size: Size(width: 166, height: 166)) {
            CardTitle(look: look, string: "WEATHER").at(Point(x: 83, y: 83))
            Icon(path: Icon.fog, color: look.theme.quiet, side: 34).at(Point(x: 38, y: 82))
            look.text("0.8 °C", 27, .bold).at(Point(x: 64, y: 82), anchor: .leading)
            look.quiet("fog", 15).at(Point(x: 66, y: 114), anchor: .leading)
        }
    }
}

/// The object's own page: the place it's for, how it is now, and its week.
struct WeatherPage: Element {
    let look: Look
    let plan: WeatherStory.Plan

    struct Day: Sendable {
        let name: String
        let icon: String
        let high: Double
    }
    static let week = [
        Day(name: "Mon 21", icon: Icon.rain, high: 5), Day(name: "Tue 22", icon: Icon.sun, high: 4),
        Day(name: "Wed 23", icon: Icon.cloud, high: 3), Day(name: "Thu 24", icon: Icon.fog, high: 6),
        Day(name: "Fri 25", icon: Icon.rain, high: 5), Day(name: "Sat 26", icon: Icon.sun, high: 2),
        Day(name: "Sun 27", icon: Icon.cloud, high: 1),
    ]
    static let today = "Thu 24"

    struct Plan {
        let days: [Day]
        /// Where in the window it is, and how big.
        let middle: Point
        let size: Size
        /// What it's called, and the button that closes it.
        let title, close: Point
        let city: (at: Point, width: Distance)
        /// Now: where its icon is and how big, and how big the temperature is.
        let now: (at: Point, icon: Distance, type: Distance)
        /// Where the first day is and how far they're apart, where their names are, and the curve's ground and degree.
        let first, apart, names, ground, degree: Double

        func point(_ place: Int) -> Point {
            Point(x: first + apart * Double(place), y: ground - degree * days[place].high)
        }
        /// The days' highs, one curve through them all.
        var curve: String {
            days.indices.dropFirst().reduce("M\(point(0).x) \(point(0).y)") { path, place in
                let (from, to) = (point(place - 1), point(place))
                let middle = (from.x + to.x) / 2
                return path + "C\(middle) \(from.y) \(middle) \(to.y) \(to.x) \(to.y)"
            }
        }
    }

    /// Coming in from a little below, so many steps after the page starts.
    private func arriving(_ step: Int) -> (opacity: Track<Opacity>, offset: Track<Point>) {
        let cue = step == 0 ? Beat.opened.later() : Beat.fills.later(35 * step)
        return (
            Track(0).hold(until: cue).slowOut(to: 1, over: .milliseconds(150)),
            Track(Point(x: 0, y: 24)).hold(until: cue).slowOut(to: .zero, over: .milliseconds(200))
        )
    }

    var body: some Element {
        let (page, city, now) = (plan.page, arriving(0), arriving(2))
        let temperature = Point(x: page.now.at.x + page.now.icon.points * 0.85, y: page.now.at.y - 8)
        Ground(size: plan.size) {
            Group {
                RoundButton(look: look, icon: Icon.cross, side: plan.top.button).at(page.close)
                look.text("Weather", plan.type, .bold).at(page.title)
                RoundedRectangle(cornerRadius: 8)
                    .size(Size(width: page.city.width, height: Distance(clamping: plan.line * 1.8)))
                    .stroke(look.theme.hairline, width: 1).at(page.city.at)
                look.text("Munich", plan.type)
                    .at(
                        Point(x: page.city.at.x - page.city.width.points / 2 + plan.inset, y: page.city.at.y),
                        anchor: .leading)
            }
            .opacity(city.opacity).offset(city.offset)
            Group {
                Icon(path: Icon.fog, color: look.theme.ink, width: 1.6, side: page.now.icon).at(page.now.at)
                look.text("0.8 °C", page.now.type, .bold).at(temperature, anchor: .leading)
                look.quiet("fog in Munich, Germany", plan.type)
                    .at(Point(x: temperature.x + 3, y: temperature.y + page.now.type.points * 0.85), anchor: .leading)
            }
            .opacity(now.opacity).offset(now.offset)
            Path(page.curve, in: plan.size).stroke(
                look.theme.yellow, width: .constant(Distance(clamping: plan.line / 5))
            )
            .trim(
                to: Track(0).hold(until: Beat.fills.later(180))
                    .slowInOut(to: 1, over: .milliseconds(500))
            )
            .at(Point(x: plan.size.width.points / 2, y: plan.size.height.points / 2))
            for (place, day) in page.days.enumerated() {
                let part = arriving(4 + place)
                let isToday = day.name == Self.today
                // On a dark page the app's blue is too deep to read, so today's lighter there.
                let blue = look.theme.name == "dark" ? Color(sRGB: 0x79a7ff) : look.theme.blue
                let x = page.point(place).x
                Group {
                    look.text(day.name, plan.type, .semibold, isToday ? blue : look.theme.quiet)
                        .at(Point(x: x, y: page.names))
                    Icon(
                        path: day.icon, color: isToday ? blue : look.theme.ink,
                        side: Distance(clamping: plan.line * 1.6)
                    )
                    .at(Point(x: x, y: page.names + plan.line * 1.7))
                    look.text("\(Int(day.high)) °C", plan.type, .semibold)
                        .at(Point(x: x, y: page.names + plan.line * 3.4))
                    Circle().size(Size(width: 12, height: 12)).fill(isToday ? blue : look.theme.quiet)
                        .at(page.point(place))
                }
                .opacity(part.opacity).offset(part.offset)
            }
        }
    }
}

/// The spaces beside this one, under its name, as the app's menu lists them.
private struct SpaceMenu: Element {
    let look: Look

    var body: some Element {
        let size = Size(width: 224, height: 216)
        let rows = ["Personal", "Family", "Studio", "New Space…"]
        let lists = Beat.lists.later()
        Ground(size: size) {
            RoundedRectangle(cornerRadius: 18).size(size).fill(look.theme.surface)
                .shadow(color: Color(sRGB: 0x000000, alpha: 0.22), radius: 18, y: 8).at(Point(x: 112, y: 108))
            RoundedRectangle(cornerRadius: 18).size(size).stroke(look.theme.hairline, width: 1).at(
                Point(x: 112, y: 108))
            for (place, row) in rows.enumerated() {
                let y = 34 + 49 * Double(place) + (place == 3 ? 3 : 0)
                if place == 0 { Icon(path: Icon.check, color: look.theme.ink, side: 20).at(Point(x: 26, y: y)) }
                if place == 3 { Icon(path: Icon.plus, color: look.theme.ink, side: 18).at(Point(x: 26, y: y)) }
                look.text(row, 19, place == 0 ? .semibold : .regular).at(Point(x: 46, y: y), anchor: .leading)
            }
            Rectangle().size(Size(width: 224, height: 1)).fill(look.theme.hairline).at(Point(x: 112, y: 159))
        }
        .opacity(
            Track<Opacity>(0).hold(until: lists).linear(to: 1, over: .milliseconds(120))
                .hold(until: Beat.zooms.later()).linear(to: 0, over: .milliseconds(120))
        )
        .offset(Track(Point(x: 0, y: -24)).hold(until: lists).slowOut(to: .zero, over: .milliseconds(200)))
    }
}
