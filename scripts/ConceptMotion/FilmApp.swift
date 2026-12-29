import BlinkCoreText
import Foundation

/// A message, as the app shows one: as wide as what it says, with the same room on every side of it.
struct Bubble: Element {
    static let height = Step.text.height * Points.app + 18
    let look: Look
    let text: String
    let mine: Bool

    static func width(_ look: Look, _ text: String) -> Double { look.width(text, .text, Points.app) + 36 }

    var body: some Element {
        let width = Self.width(look, text)
        Ground(size: Canvas.box(width, Self.height)) {
            RoundedRectangle(cornerRadius: 4).size(Canvas.box(width, Self.height)).fill(mine ? look.theme.yours : look.theme.agents)
                .rotation(.degrees(mine ? -0.8 : 0.6)).at(Point(x: width / 2, y: Self.height / 2))
            look.set(text, .text, Points.app, mine ? Theme.onYellow : .white).at(Point(x: 18, y: Self.height / 2), anchor: .leading)
        }
    }
}

/// The app where it has room, as the site's window has it: the space's pages and conversations at the side, and what's
/// open beside them. What's asked for is written there, its object lands in Pages, and its page opens over the conversation.
struct AppWindow: Element {
    static let size = Canvas.box(1000, 704)
    static let middle = Point(x: 500, y: 352)
    /// Where what's open starts, and where it ends.
    static let (leading, trailing) = (416.0, 964.0)
    static let card = Canvas.box(332, 104)
    /// What a conversation shows through: all of it, fading out at its top, so a message that goes up under the
    /// conversation's name goes and isn't cut.
    static var fadingUnder: LinearGradient {
        let clear = Color(sRGB: 0xffffff, alpha: 0)
        return .linearGradient(stops: [.init(clear, at: 0), .init(Color.white, at: 0.08), .init(Color.white, at: 1)], from: .top, to: .bottom)
    }
    let look: Look
    /// Whether what the film asks for happens in it.
    let isLive: Bool

    /// Where a message's middle is by its place among all, before the conversation goes up: what's asked and its answer
    /// are close, and what's asked next is apart from them.
    static func row(_ place: Int) -> Double {
        switch place {
        case 0: 153
        case 1, 2: 243 + 66 * Double(place - 1)
        case 3: 392
        case 4, 5: 451 + 66 * Double(place - 4)
        default: 607 + 156 * Double((place - 6) / 2) + 66 * Double((place - 6) % 2)
        }
    }
    /// How far the conversation is up once a thing's asked for.
    static func scrolled(_ thing: Thing) -> Double { 104 + 156 * Double(thing.rawValue) }
    /// Which of the messages asks for a thing.
    static func asking(_ thing: Thing) -> Int { 6 + 2 * thing.rawValue }

    /// Where an object's card is, among the pages.
    static func card(_ thing: Thing) -> Point { Point(x: 190, y: 206 + 122 * Double(thing.rawValue)) }

    var body: some Element {
        Ground(size: Self.size) {
            Conversation(look: look, isLive: isLive).at(Self.middle)
            Side(look: look, isLive: isLive).at(Self.middle)
            if isLive {
                for thing in Thing.allCases { Life(look: look, making: Making(thing)).at(Self.middle) }
            }
        }
    }
}

/// The space: its name, its pages once there are any, and its conversations, which make room for them.
private struct Side: Element {
    let look: Look
    let isLive: Bool

    /// The conversations go down by a card as each lands; without any, they're where the pages would be.
    private var down: Track<Point> {
        let up = Track(Point(x: 0, y: -194))
        guard isLive else { return up }
        return Thing.allCases.reduce(up) { track, thing in
            track.hold(until: Motion.at(Making(thing).leaves))
                .slowInOut(to: Point(x: 0, y: 122 * Double(thing.rawValue)), over: .seconds(0.5))
        }
    }

    var body: some Element {
        let theme = look.theme
        Ground(size: AppWindow.size) {
            Rectangle().size(Canvas.box(380, 704)).fill(theme.sidebar).at(Point(x: 190, y: 352))
            Rectangle().size(Canvas.box(1, 704)).fill(theme.hairline).at(Point(x: 380, y: 352))
            Stack(.horizontal, spacing: 6) {
                look.set("Personal", .text, Points.app)
                Icon(path: Icon.chevronDown, color: theme.quiet, side: 18)
            }
            .at(Point(x: 24, y: 54), anchor: .leading)
            RoundButton(look: look, icon: Icon.sliders, side: 42).at(Point(x: 227, y: 54))
            Stack(.layered) {
                RoundedRectangle(cornerRadius: 3).size(Canvas.box(32, 32)).fill(theme.yours)
                look.set("J", .sign, 1.2, Theme.onYellow)
            }
            .rotation(.degrees(3)).at(Point(x: 281, y: 54))
            RoundButton(look: look, icon: Icon.sidebar, side: 42).at(Point(x: 335, y: 54))
            if isLive {
                look.set("Pages", .title, Points.app).at(Point(x: 24, y: 121), anchor: .leading)
                    .opacity(Motion.seen(Making(.todo).leaves + 0.25))
            }
            Ground(size: AppWindow.size) {
                look.set("Conversations", .title, Points.app).at(Point(x: 24, y: 315), anchor: .leading)
                Icon(path: Icon.compose, color: theme.quiet, side: 24).at(Point(x: 344, y: 315))
                RoundedRectangle(cornerRadius: 3).size(Canvas.box(356, 54)).fill(theme.blue).rotation(.degrees(0.8))
                    .at(Point(x: 190, y: 375))
                look.set("Turgai", .text, Points.app, .white).at(Point(x: 24, y: 375), anchor: .leading)
            }
            .offset(down).at(AppWindow.middle)
        }
    }
}

/// What's said, one thing after another: what the agent is told and still knows on another model, then what's asked for.
private struct Conversation: Element {
    let look: Look
    let isLive: Bool

    /// When something's typed into the field, and when it's sent.
    private static var typed: [(types: Double, sends: Double)] {
        [(Meeting.told - 1.0, Meeting.told), (Meeting.asked - 0.8, Meeting.asked)]
            + Thing.allCases.map(Making.init).map { ($0.types, $0.sends) }
    }

    var body: some Element {
        let theme = look.theme
        Ground(size: AppWindow.size) {
            Rectangle().size(Canvas.box(620, 704)).fill(theme.canvas).at(Point(x: 690, y: 352))
            RoundedRectangle(cornerRadius: 27).size(Canvas.box(440, 54)).fill(theme.field).at(Point(x: 636, y: 650))
            RoundedRectangle(cornerRadius: 27).size(Canvas.box(440, 54)).stroke(theme.fieldEdge, width: 1).at(Point(x: 636, y: 650))
            look.set("Message · @ to mention", .text, Points.app, theme.quiet).at(Point(x: 440, y: 650), anchor: .leading).opacity(empty)
            Ground(size: AppWindow.size) {
                Ground(size: AppWindow.size) {
                    said("Morning! What shall we make today?", 0).at(AppWindow.middle)
                    if isLive {
                        meeting
                        for thing in Thing.allCases { exchange(Making(thing)) }
                    }
                }
                .at(scroll)
            }
            .mask { Rectangle().size(Canvas.box(620, 590)).fill(AppWindow.fadingUnder).at(Point(x: 690, y: 409)) }
            .at(AppWindow.middle)
            Lettering(
                look, Points.app, width: 400,
                [.line("Turgai", .title, theme.ink), .line("You, Turgai", .small, theme.quiet)]
            )
            .at(Point(x: AppWindow.leading, y: 24), anchor: .topLeading)
            Stamp(color: theme.accent, icon: Icon.voice, iconColor: .white, side: 42).at(Point(x: 889, y: 650))
            Stamp(color: theme.blue, icon: Icon.up, iconColor: .white, side: 42).at(Point(x: 943, y: 650))
        }
    }

    /// Up, as more is said than there's room for.
    private var scroll: Track<Point> {
        guard isLive else { return Track(AppWindow.middle) }
        return Thing.allCases.reduce(Track(AppWindow.middle)) { track, thing in
            track.hold(until: Motion.at(Making(thing).sends))
                .slowInOut(to: Point(x: 500, y: 352 - AppWindow.scrolled(thing)), over: .seconds(0.4))
        }
    }

    /// The field's own words are there while nothing's typed.
    private var empty: Track<Opacity> {
        guard isLive else { return Track(1) }
        return Self.typed.reduce(Track<Opacity>(1)) { track, time in
            track.hold(until: Motion.at(time.types)).linear(to: 0, over: .seconds(0.05))
                .hold(until: Motion.at(time.sends)).linear(to: 1, over: .seconds(0.2))
        }
    }

    /// The agent is told something, and knows it on another model.
    @ElementBuilder private var meeting: some Element {
        asked("I train on Monday and Thursday", 1, types: Meeting.told - 1.0, sends: Meeting.told)
        said("Got it: Monday and Thursday.", 2, from: Meeting.knows).at(AppWindow.middle)
        look.set("Now using Ollama", .small, Points.app, look.theme.quiet)
            .opacity(Motion.seen(Meeting.switches + 0.4)).at(Point(x: 690, y: AppWindow.row(3)))
        asked("When do I train?", 4, types: Meeting.asked - 0.8, sends: Meeting.asked)
        said("Monday and Thursday.", 5, from: Meeting.answers).at(AppWindow.middle)
    }

    private func said(_ text: String, _ place: Int, from: Double? = nil) -> some Element {
        Ground(size: AppWindow.size) {
            Bubble(look: look, text: text, mine: false)
                .opacity(from.map { Motion.seen($0, over: 0.15) } ?? Track(1))
                .at(Point(x: AppWindow.leading + Bubble.width(look, text) / 2, y: AppWindow.row(place)))
        }
    }

    /// Typed in the field, then sent: it goes up to its place. The field stays where it is as the conversation goes up,
    /// so it's so much further down in it.
    private func asked(_ text: String, _ place: Int, types: Double, sends: Double, scrolled: Double = 0) -> some Element {
        let field = 650 + scrolled
        let width = Bubble.width(look, text)
        return Ground(size: AppWindow.size) {
            look.set(text, .text, Points.app)
                .reveal(by: .characters, Track(0).hold(until: Motion.at(types)).linear(to: 1, over: .seconds(sends - types - 0.15)))
                .at(Point(x: 440, y: field), anchor: .leading).opacity(Motion.until(sends, over: 0.05))
            Bubble(look: look, text: text, mine: true)
                .opacity(Motion.seen(sends, over: 0.08))
                .at(
                    Track(Point(x: 422 + width / 2, y: field)).hold(until: Motion.at(sends))
                        .slowInOut(to: Point(x: AppWindow.trailing - width / 2, y: AppWindow.row(place)), over: .seconds(0.4)))
        }
        .at(AppWindow.middle)
    }

    private func exchange(_ making: Making) -> some Element {
        let place = AppWindow.asking(making.thing)
        let before = Thing(rawValue: making.thing.rawValue - 1).map(AppWindow.scrolled) ?? 0
        return Ground(size: AppWindow.size) {
            asked(making.asks, place, types: making.types, sends: making.sends, scrolled: before)
            Ground(size: Canvas.box(87, Bubble.height)) {
                RoundedRectangle(cornerRadius: 4).size(Canvas.box(87, Bubble.height)).fill(look.theme.agents)
                    .at(Point(x: 43.5, y: Bubble.height / 2))
                for dot in 0..<3 {
                    Circle().size(Canvas.box(10, 10)).fill(.white).at(Point(x: 24 + 19.5 * Double(dot), y: Bubble.height / 2))
                        .opacity(.function { Opacity(clamping: 0.6 + 0.4 * sin($0.seconds * 7 - Double(dot) * 0.9)) })
                }
            }
            .opacity(Motion.seen(making.writes, making.replies - 0.2, over: 0.2))
            .at(Point(x: AppWindow.leading + 43.5, y: AppWindow.row(place + 1)))
            said(making.answer, place + 1, from: making.replies).at(AppWindow.middle)
        }
        .at(AppWindow.middle)
    }
}

extension Making {
    fileprivate var answer: String {
        switch thing {
        case .todo: "Done. Your to-do list is in Pages."
        case .weather: "Done. Munich’s weather is in Pages."
        case .gym: "Done. Your training is in Pages."
        }
    }
}

/// An object in the app, one shape all its life, as on the site: a stamp beside the answer, a card in Pages, and a page
/// over the conversation, and back.
private struct Life: Element {
    let look: Look
    let making: Making

    /// When its page opens and closes. The to-do list's is open again when the power goes, and while the three work together.
    private var openings: [(opens: Double, closes: Double)] {
        [(making.opens, making.closes)] + (making.thing == .todo ? [(Outage.opens, Outage.closes), (Rain.opens, Film.Part.length)] : [])
    }

    private func life<Value>(_ stamp: Value, _ card: Value, _ page: Value) -> Track<Value> {
        openings.reduce(
            Track(stamp).hold(until: Motion.at(making.lands - 0.2)).slowInOut(to: card, over: .seconds(0.3))
        ) { track, opening in
            track.hold(until: Motion.at(opening.opens)).slowInOut(to: page, over: .seconds(0.45))
                .hold(until: Motion.at(opening.closes)).slowInOut(to: card, over: .seconds(0.4))
        }
    }

    var body: some Element {
        let (theme, thing) = (look.theme, making.thing)
        let card = AppWindow.card(thing)
        let (width, height) = (AppWindow.card.width.points, AppWindow.card.height.points)
        let start = Point(
            x: AppWindow.leading + Bubble.width(look, making.answer) + 32,
            y: AppWindow.row(AppWindow.asking(thing) + 1) - AppWindow.scrolled(thing))
        let page = Point(x: 690.5, y: 352)
        let place = openings.reduce(
            Track(start).hold(until: Motion.at(making.leaves))
                .move(to: card, through: Point(x: card.x + 260, y: card.y - 30), over: .seconds(making.lands - making.leaves), .slowInOut)
                .hold(until: Motion.at(making.lands + 0.1))
        ) { track, opening in
            track.hold(until: Motion.at(opening.opens)).slowInOut(to: page, over: .seconds(0.45))
                .hold(until: Motion.at(opening.closes)).slowInOut(to: card, over: .seconds(0.4))
        }
        let born = Motion.pops(making.leaves - 0.5)
        Ground(size: AppWindow.size) {
            // Its card stays in Pages while its page is open.
            Ground(size: AppWindow.card) {
                RoundedRectangle(cornerRadius: 20).size(AppWindow.card).fill(theme.surface).at(Point(x: width / 2, y: height / 2))
                Card(look: look, thing: thing, from: making.opens).at(Point(x: width / 2, y: height / 2))
            }
            .opacity(Motion.seen(making.lands + 0.05, over: 0.15)).at(card)
            RoundedRectangle(cornerRadius: life(5, 20, 0))
                .size(life(Canvas.box(40, 40), AppWindow.card, Canvas.box(619, 704)))
                .fill(life(thing.color, theme.surface, theme.surface))
                .rotation(
                    Track<Angle>(.degrees(-9)).hold(until: Motion.at(making.leaves))
                        .slowInOut(to: .degrees(360), over: .seconds(making.lands - making.leaves)))
                .scale(born).opacity(isOut).at(place)
            Icon(path: thing.icon, color: thing.sign, side: 26).scale(born).opacity(Motion.until(making.lands - 0.2, over: 0.1)).at(place)
            for (round, opening) in openings.enumerated() {
                Page(look: look, thing: thing, from: opening.opens + 0.4, round: round)
                    .opacity(Motion.seen(opening.opens + 0.35, opening.closes - 0.15, over: 0.2)).at(AppWindow.middle)
            }
        }
    }

    /// The shape is there on its way, and while it opens and closes; the card is by itself between.
    private var isOut: Track<Opacity> {
        openings.reduce(
            Track<Opacity>(1).hold(until: Motion.at(making.lands + 0.2)).linear(to: 0, over: .seconds(0.05))
        ) { track, opening in
            track.hold(until: Motion.at(opening.opens)).linear(to: 1, over: .seconds(0.05))
                .hold(until: Motion.at(opening.closes + 0.4)).linear(to: 0, over: .seconds(0.05))
        }
    }
}

/// What an object's card says, and what it says once it's raining: what it is and how it goes together, and apart from
/// them the one value that leads.
private struct Card: Element {
    let look: Look
    let thing: Thing
    /// When its page opens for the first time.
    let from: Double

    private var middle: Point { Point(x: AppWindow.card.width.points / 2, y: AppWindow.card.height.points / 2) }

    var body: some Element {
        Ground(size: AppWindow.card) {
            look.set(thing.name.uppercased(), .sign, Points.app, look.theme.quiet).at(Point(x: 24, y: 34), anchor: .leading)
            if thing != .gym {
                // What the app shows while it doesn't know.
                Ground(size: AppWindow.card) {
                    RoundedRectangle(cornerRadius: 6).size(Canvas.box(126, 15)).fill(look.theme.idle).at(Point(x: 24, y: 70), anchor: .leading)
                    RoundedRectangle(cornerRadius: 6).size(Canvas.box(84, 28)).fill(look.theme.idle).at(Point(x: 308, y: 52), anchor: .trailing)
                }
                .opacity(Motion.seen(Outage.stops + 0.6, back)).at(middle)
            }
            Ground(size: AppWindow.card) { faces }
                .opacity(thing == .gym ? Track(1) : Outage.alive(Outage.stops + 0.5, back + 0.2)).at(middle)
        }
    }

    private var back: Double { Outage.connects + 0.15 * Double(thing.rawValue) }

    @ElementBuilder private var faces: some Element {
        switch thing {
        case .todo:
            face("4 left", "Buy oat milk").opacity(Motion.until(from + 1.8))
            face("2 left", "Book the train").opacity(Motion.seen(from + 2.1, Outage.ticks))
            face("1 left", "Water the plants").opacity(Motion.seen(Outage.ticks + 0.2, Rain.packs))
            face("2 left", "Pack gym bag").opacity(Motion.seen(Rain.packs + 0.2))
        case .weather:
            face("6 °C", "Sunny").opacity(Motion.until(Rain.rains))
            face("4 °C", "Rain").opacity(Motion.seen(Rain.rains + 0.2))
        case .gym:
            face("Run", "6 km, easy pace").opacity(Motion.until(Rain.gym))
            face("Strength", "Indoors").opacity(Motion.seen(Rain.gym + 0.2))
        }
    }

    private func face(_ value: String, _ line: String) -> some Element {
        Ground(size: AppWindow.card) {
            look.set(line, .small, Points.app, look.theme.quiet).at(Point(x: 24, y: 70), anchor: .leading)
            look.set(value, .value, Points.app).at(Point(x: 308, y: 52), anchor: .trailing)
        }
        .at(middle)
    }
}

/// An object's own page, beside the others: its name and how it is, and apart from them what it's for.
private struct Page: Element {
    let look: Look
    let thing: Thing
    let from: Double
    /// Which time it's open: the to-do list's is changed each time.
    let round: Int

    var body: some Element {
        Ground(size: AppWindow.size) {
            RoundButton(look: look, icon: Icon.cross, side: 42).at(Point(x: 943, y: 54))
            look.set(thing.name, .headline, Points.app).at(Point(x: AppWindow.leading, y: 54), anchor: .leading)
            states
            switch thing {
            case .todo:
                Ground(size: AppWindow.size) { list }.at(AppWindow.middle)
                    .opacity(round == 1 ? Outage.alive(Outage.stops + 0.5, Outage.connects, low: 0.3) : Track(1))
            case .weather: weather
            case .gym: gym
            }
        }
    }

    /// How it is, under its name.
    @ElementBuilder private var states: some Element {
        switch (thing, round) {
        case (.todo, 0):
            state("4 left").opacity(Motion.until(from + 1.3, over: 0.15))
            state("3 left").opacity(Motion.seen(from + 1.45, from + 1.9, over: 0.15))
            state("2 left").opacity(Motion.seen(from + 2.2, over: 0.15))
        case (.todo, 1):
            state("2 left").opacity(Motion.until(Outage.ticks, over: 0.15))
            state("1 left").opacity(
                Motion.seen(Outage.ticks + 0.3, Outage.stops + 0.2, over: 0.15)
                    .hold(until: Motion.at(Outage.connects + 0.3)).linear(to: 1, over: .seconds(0.2)))
            state("Reconnecting…").opacity(Motion.seen(Outage.stops + 0.5, Outage.connects))
        case (.todo, _):
            state("1 left").opacity(Motion.until(Rain.packs, over: 0.15))
            state("2 left").opacity(Motion.seen(Rain.packs + 0.3, over: 0.15))
        case (.weather, _): state("Munich")
        case (.gym, _): state("Follows the weather")
        }
    }

    private func state(_ text: String) -> some Element {
        Ground(size: AppWindow.size) {
            look.set(text, .small, Points.app, look.theme.quiet).at(Point(x: AppWindow.leading, y: 102), anchor: .leading)
        }
        .at(AppWindow.middle)
    }

    /// Things written down, the first two done while it's looked at, another before the power goes; then one more, which nobody wrote.
    @ElementBuilder private var list: some Element {
        for (place, item) in ["Buy oat milk", "Call grandma", "Book the train", "Water the plants"].enumerated() {
            let comes = round > 0 ? from : from + 0.15 * Double(place)
            row(item, place, done: done(place))
                .offset(Motion.rises(comes)).opacity(Motion.seen(comes, over: 0.25))
        }
        if round == 2 {
            Ground(size: AppWindow.size) {
                RoundedRectangle(cornerRadius: 12).size(Canvas.box(584, 54)).fill(look.theme.yours)
                    .at(Point(x: 690, y: Self.item(4)))
                row("Pack gym bag", 4, done: nil)
            }
            .offset(Motion.rises(Rain.packs)).opacity(Motion.seen(Rain.packs, over: 0.25)).at(AppWindow.middle)
        }
    }

    /// Where an item's middle is: the first a group's room under the page's name, the others close under it.
    private static func item(_ place: Int) -> Double { 186 + 54 * Double(place) }

    private func done(_ place: Int) -> Double? {
        switch place {
        case 0, 1: round == 0 ? from + 1.3 + 0.6 * Double(place) : from - 1
        case 2: round == 0 ? nil : round == 1 ? Outage.ticks : from - 1
        default: nil
        }
    }

    private func row(_ item: String, _ place: Int, done: Double?) -> some Element {
        let y = Self.item(place)
        return Ground(size: AppWindow.size) {
            Circle().size(Canvas.box(28, 28)).stroke(look.theme.quiet, width: 2.5).at(Point(x: 431, y: y))
            look.set(item, .text, Points.app).at(Point(x: 463, y: y), anchor: .leading)
                .opacity(done.map { Track<Opacity>(1).hold(until: Motion.at($0)).linear(to: 0.4, over: .seconds(0.2)) } ?? Track(1))
            if let done {
                Circle().size(Canvas.box(31, 31)).fill(look.theme.blue).scale(Motion.pops(done)).at(Point(x: 431, y: y))
                Icon(path: Icon.check, color: .white, width: 3, side: 20).scale(Motion.pops(done)).at(Point(x: 431, y: y))
            }
        }
        .at(AppWindow.middle)
    }

    /// How it is now, and nothing more: the number leads, by the room around it.
    @ElementBuilder private var weather: some Element {
        Icon(path: Icon.sun, color: look.theme.yellow, width: 9, side: 168)
            .rotation(Track(.degrees(-50)).hold(until: Motion.at(from)).slowOut(to: .degrees(0), over: .seconds(1.4)))
            .scale(Motion.pops(from + 0.05)).at(Point(x: 492, y: 334))
        Lettering(
            look, Points.app, width: 540,
            [.line("6 °C", .hero, look.theme.ink), .room(4), .line("Sunny", .text, look.theme.quiet)]
        )
        .offset(Motion.rises(from + 0.2)).opacity(Motion.seen(from + 0.2)).at(Point(x: AppWindow.leading, y: 490), anchor: .topLeading)
    }

    /// Today's run, which leads, and Thursday's sets.
    @ElementBuilder private var gym: some Element {
        Ground(size: Canvas.box(548, 228)) {
            RoundedRectangle(cornerRadius: 20).size(Canvas.box(548, 228)).fill(Paper.cobalt).at(Point(x: 274, y: 114))
            look.set("TODAY", .sign, Points.app, .white).at(Point(x: 24, y: 39), anchor: .leading)
            Lettering(
                look, Points.app, width: 360, [.line("Run", .hero, .white), .room(4), .line("6 km, easy pace", .small, .white)]
            )
            .at(Point(x: 24, y: 204), anchor: .bottomLeading)
            Icon(path: Icon.runner, color: .white, width: 6, side: 120).at(Point(x: 452, y: 114))
        }
        .offset(Motion.rises(from)).opacity(Motion.seen(from)).at(Point(x: 690, y: 264))
        look.set("Thursday", .title, Points.app).at(Point(x: AppWindow.leading, y: 447), anchor: .leading).opacity(Motion.seen(from + 0.3))
        for (place, set) in [("Squat", "3 × 8"), ("Bench press", "3 × 8"), ("Row", "3 × 10")].enumerated() {
            let y = 498 + 48 * Double(place)
            Ground(size: AppWindow.size) {
                look.set(set.0, .text, Points.app).at(Point(x: AppWindow.leading, y: y), anchor: .leading)
                look.set(set.1, .text, Points.app, look.theme.quiet).at(Point(x: AppWindow.trailing, y: y), anchor: .trailing)
            }
            .offset(Motion.rises(from + 0.35 + 0.1 * Double(place))).opacity(Motion.seen(from + 0.35 + 0.1 * Double(place)))
            .at(AppWindow.middle)
        }
    }
}
