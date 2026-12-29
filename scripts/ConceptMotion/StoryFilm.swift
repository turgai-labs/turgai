import BlinkCoreText
import BlinkVideo
import Foundation

/// What Turgai is, in a minute and a half. The iPhone is where things are asked for and used; the pattern is what
/// they are in Turgai: objects, parts of one pattern, the agent one like the rest. What happens on one side is seen on the
/// other. The film goes nearer once, when it rains, and pulls back once, to where they run and what's beside them; then it
/// shows what could be built of them.
struct StoryFilm {
    /// What it's drawn with, the same as the longer film's.
    let film: Film

    /// On the longer film's beat, for the same song.
    enum Part {
        /// The song's: its beats, the first a moment in.
        static var tempo: Tempo { Tempo(beatsPerMinute: 124, first: .milliseconds(25)) ?? Tempo(beatsPerMinute: 124)! }
        static func cue(_ beats: Double) -> Double { tempo.moment(ofBeat: beats).sinceStart / .seconds(1) }
        static let headline = cue(4)
        static let end = cue(163.5)
        static let length = 86.0
    }

    /// When each part of what's told starts: what's shown is by its words.
    enum Told {
        static let agents = Part.cue(5)
        static let runtime = Part.cue(22.5)
        static let plan = Part.cue(52.5)
        static let rain = Part.cue(71)
        static let move = Part.cue(92)
        static let power = Part.cue(111)
        static let home = Part.cue(122.5)
        static let screen = Part.cue(135.5)
    }

    /// Five scenes, each on its own time: the phone and what's written on it; Turgai, with its objects; where they run
    /// and what's beside them; the four in a row; and what could be built of them. What's the same thing in two of
    /// them, by its id, is carried from one to the next.
    var scene: Scene {
        let look = film.look
        func scene(lasting length: Double, @ElementBuilder _ parts: () -> Elements) -> Scene {
            let parts = parts()
            return Scene(length: .seconds(length), background: Paper.ground) {
                Ground(size: Canvas.size) { parts }.font(look.font(.text, Points.film))
            }
        }
        return SceneGroup(background: Paper.ground) {
            scene(lasting: Clock.turgai.origin + Asking.changes) {
                Behind()
                Needs(look: look)
                Written(look: look, code: film.code)
                Phone(look: look, clock: .opening).named("phone")
                    .scale(.constant(Scale(clamping: Handheld.scale))).compositingGroup().at(Handheld.place)
                    .matchedGeometryEffect(id: Being.agent.name, in: Being.same)
                // It darkens as it's about to be the agent, whose square it is from then.
                RoundedRectangle(cornerRadius: Distance(clamping: Handheld.corner))
                    .size(Canvas.box(1156 * Handheld.scale, 824 * Handheld.scale)).fill(Paper.ink)
                    .opacity(Clock.opening.seen(Asking.turns - 0.3, over: 0.3)).at(Handheld.place)
                Opens(look: look, sky: film.sky)
            }
            scene(lasting: Clock.others.origin - Clock.turgai.origin) {
                Within(look: look, clock: .turgai)
                Models(look: look, clock: .turgai, logos: film.logos)
                Thinking(look: look, clock: .turgai, code: film.code)
                Handheld(look: look, clock: .turgai)
            }
            // It's there at once, over the scene before: what's carried is solid all the way, and seen to turn into
            // what it is.
            .transition(.identity, over: .seconds(Asking.changes))
            // It cuts in: all's where it was, and the phone, which was among them, is in front as the film pulls back.
            scene(lasting: Clock.row.origin + Landing.rows - Clock.others.origin) {
                Beside(look: look, clock: .others)
                Within(look: look, clock: .others)
                Phone(look: look, clock: .others).named("phone-front").scale(.constant(Scale(clamping: Handheld.scale)))
                    .at(
                        Track(Handheld.place)
                            .slowInOut(to: Point(x: 2560, y: 540), at: Clock.others.at(Told.home + 2.2), over: .seconds(0.8)))
            }
            scene(lasting: Clock.concept.origin + Landing.settles - Clock.row.origin) {
                Around()
                Lands(look: look)
            }
            .transition(.identity, over: .seconds(Landing.rows))
            scene(lasting: Part.length - Clock.concept.origin) {
                Screens(look: look, clock: film.clock, photos: film.photos)
                Title(look: look, title: "TurgaiOS", says: "A design concept", from: Landing.goes - 0.2, to: Part.end)
                Closes(look: look, sky: film.sky)
            }
            .transition(.opacity, over: .seconds(Landing.settles))
        }
        .scene
    }
}

private typealias Part = StoryFilm.Part
private typealias Told = StoryFilm.Told

/// A scene's own time: when it starts, by the film's seconds, which are what's told. What's in a scene moves by the
/// scene's time, so each of its cues is a second of the film counted from when its scene starts.
private struct Clock {
    let origin: Double

    static let opening = Clock(origin: 0)
    /// Turgai, with its objects and the phone among them.
    static let turgai = Clock(origin: Asking.turns)
    /// Where they run, and what's beside them: the film pulls back, and the phone stays in front.
    static let others = Clock(origin: Told.home - 0.1)
    /// The four in a row, bigger.
    static let row = Clock(origin: Landing.gathers)
    /// What could be built of them.
    static let concept = Clock(origin: Landing.goes)

    /// A second of the film on this clock: never before it starts.
    func local(_ time: Double) -> Double { max(0, time - origin) }
    func at(_ time: Double) -> Cue { Motion.at(local(time)) }

    /// What an object is called in this clock's scene, for what goes to where it is: a name is one element's, and two
    /// scenes have the objects.
    func name(_ being: Being) -> String { "\(being.name) from \(origin)" }
    /// Where it is in this clock's scene, wherever the film looks from.
    func place(_ being: Being) -> Placement { .place(of: name(being)) }

    /// A value that changes at some of the film's seconds: as it is when the scene starts, and its changes from then.
    /// What's over by then has been, and what's under way is finished from there.
    func steps<Value>(_ start: Value, _ steps: [(at: Double, to: Value, over: Double)]) -> Track<Value> {
        let past = steps.prefix { $0.at + $0.over <= origin }
        return steps.dropFirst(past.count).reduce(Track(past.last?.to ?? start)) { track, step in
            let from = max(step.at, origin)
            return track.slowInOut(to: step.to, at: at(from), over: .seconds(step.at + step.over - from))
        }
    }
    /// There from a moment, and gone after another.
    func seen(_ from: Double, _ to: Double? = nil, over length: Double = 0.4) -> Track<Opacity> {
        steps(0, [(from, 1, length)] + (to.map { [($0, 0, 0.3)] } ?? []))
    }
    /// There at the start, and gone after a moment.
    func until(_ to: Double, over length: Double = 0.3) -> Track<Opacity> { steps(1, [(to, 0, length)]) }
    /// Coming up into its place from a little under it.
    func rises(_ from: Double, by distance: Double = 28) -> Track<Point> {
        guard from + 0.55 > origin else { return Track(.zero) }
        return Track(Point(x: 0, y: distance)).slowOut(to: .zero, at: at(from), over: .seconds(0.55))
    }
}

/// When the first thing's asked for and written, and when it's seen as an object.
private enum Asking {
    static let types = Told.agents + 0.6
    static let sends = types + 0.7
    static let writes = sends + 0.25
    /// There's what it needs.
    static let lives = Told.runtime + 0.2
    /// As Turgai's named.
    static let turns = Told.runtime - 0.35
    /// How long turning into one takes: the scenes change over it.
    static let changes = 1.0
    static let isObject = turns + changes + 0.1
    /// Its page is open while two things are done.
    static let opens = Told.runtime + 5.1
    static let saves = opens + 1.85
    static let talks = Told.runtime + 7.4
    /// The weather's asked for too, and is there as it's named.
    static let weather = Told.runtime + 8.5
    static let rises = weather + 1.15
}

/// When the plan's asked for and written, when it asks to read the weather and is let, and when it's told what it is.
private enum Planning {
    static let types = Told.plan + 0.25
    static let sends = types + 0.7
    static let hears = sends + 0.4
    static let writes = Told.plan + 2.1
    static let closes = Told.plan + 3.3
    static let lives = Told.plan + 3.85
    static let asks = Told.plan + 4.5
    static let allowed = asks + 0.9
    static let follows = Told.plan + 5.9
    static let runs = follows + 1.0
}

/// When what the rain changes does.
private enum Shower {
    static let rains = Told.rain + 0.7
    static let tells = Told.rain + 2.2
    static let gym = Told.rain + 3.75
    static let asks = Told.rain + 5.2
    static let packs = Told.rain + 6.4
    static let rests = Told.rain + 7.6
}

/// When a schedule's asked for and made, and when it's due: it tells the plan, the plan asks the agent for a new week, and
/// the agent answers it.
private enum Move {
    static let types = Told.move - 0.5
    static let sends = types + 0.9
    static let hears = sends + 0.4
    static let made = Told.move + 1.7
    static let due = Told.move + 3.3
    static let notifies = Told.move + 4.2
    static let proposes = Told.move + 6.2
    static let tells = Told.move + 7.5
    static let changes = tells + 0.95
}

/// When the power goes, and each comes back: the agent as it's named.
private enum Power {
    static let stops = Told.power + 0.7
    static let returns = Told.power + 1.7
    static func back(_ being: Being) -> Double {
        switch being {
        case .list: returns + 0.3
        case .plan: returns + 0.6
        case .weather: returns + 0.9
        case .schedule: returns + 0.45
        case .agent: Told.power + 3.9
        }
    }
}

/// How things come here: into their place without going past it, as the concept has things settle.
private enum Settling {
    static func grows(_ from: Double, on clock: Clock) -> Track<Scale> {
        Track<Scale>(0).hold(until: clock.at(from)).slowOut(to: 1, over: .seconds(0.4))
    }
}

/// When they go to the concept's phone, and the other screens come.
private enum Landing {
    /// They come out of the pattern, bigger, before there's anything to be on.
    static let gathers = Told.screen + 0.4
    /// How long they take to be in a row, bigger: the scenes change over it.
    static let rows = 0.9
    /// How long they take to be on the concept's phone: the scenes change over it.
    static let settles = 0.9
    static let goes = Told.screen + 4.5
    static let lands = goes + 1.0
    static let others = Told.screen + 8.6
    static let small = Told.screen + 10.0
    /// How far from its own place the phone is while it's alone: in the middle.
    static let alone = Canvas.middle.x - ConceptPhone.place.x

    static func onScreen(_ point: Point) -> Point {
        let point = ConceptPhone.onScreen(point)
        return Point(x: point.x + alone, y: point.y)
    }
}

extension Track {
    fileprivate static func steps(on clock: Clock, _ start: Value, _ steps: [(at: Double, to: Value, over: Double)])
        -> Track<Value>
    {
        clock.steps(start, steps)
    }
}

/// The few words over a scene, which lead it: the concept's largest step, and everything else in the scene is smaller.
private struct Title: Element {
    let look: Look
    let title: String
    var says: String?
    let from, to: Double
    var at = Point(x: 96, y: 80)

    var body: some Element {
        Ground(size: Canvas.size) {
            Lettering(
                look, Points.film, width: 1728,
                [.line(title, .hero, Paper.ink)] + (says.map { [.room(8), .line($0, .title, Paper.quiet)] } ?? [])
            )
            .at(at, anchor: .topLeading).offset(Clock.concept.rises(from + 0.35)).opacity(Clock.concept.seen(from + 0.35, to - 0.05))
        }
        .at(Canvas.middle)
    }
}

/// The name in its sky, which goes into the iPhone's screen.
private struct Opens: Element {
    let look: Look
    let sky: VideoAsset

    var body: some Element {
        let goes = Part.headline
        let screen = Handheld.screen
        Ground(size: Canvas.size) {
            Rectangle().fill(sky).size(Canvas.size).at(Canvas.middle)
            Name(look: look, from: 0.2).opacity(Clock.opening.until(goes, over: 0.35)).at(Point(x: 960, y: 510))
        }
        .mask {
            RoundedRectangle(cornerRadius: Track<Distance>(0).hold(until: Clock.opening.at(goes)).slowInOut(to: Distance(clamping: Handheld.corner), over: .seconds(1.0)))
                .size(Track(Canvas.size).hold(until: Clock.opening.at(goes)).slowInOut(to: screen, over: .seconds(1.0)))
                .at(Track(Canvas.middle).hold(until: Clock.opening.at(goes)).slowInOut(to: Handheld.place, over: .seconds(1.0)))
        }
        .opacity(Clock.opening.until(goes + 0.9, over: 0.3)).at(Canvas.middle)
    }
}

/// The weather on the concept's phone, which opens into the sky again: the name in it, and where to find it.
private struct Closes: Element {
    let look: Look
    let sky: VideoAsset

    var body: some Element {
        let widget = BoardConcept.widget(.weather)
        let scale = ConceptPhone.scale
        let small = Canvas.box(widget.size.width.points * scale, widget.size.height.points * scale)
        // What's in the run is on the run's own time, from when it starts.
        Run(from: Clock.concept.at(Part.end)) {
            Ground(size: Canvas.size) {
                Rectangle().fill(sky).size(Canvas.size).at(Canvas.middle)
                Name(look: look, from: 0.8).at(Point(x: 960, y: 510))
                look.set("turg.ai · early alpha", .text, Points.film, .white).at(Point(x: 960, y: 760))
                    .opacity(Motion.seen(1.8, over: 0.6))
            }
            .mask {
                RoundedRectangle(cornerRadius: Track<Distance>(Distance(clamping: 19 * scale)).hold(for: .seconds(0.2)).slowInOut(to: 0, over: .seconds(1.0)))
                    .size(Track(small).hold(for: .seconds(0.2)).slowInOut(to: Canvas.size, over: .seconds(1.0)))
                    .at(Track(ConceptPhone.onScreen(widget.middle)).hold(for: .seconds(0.2)).slowInOut(to: Canvas.middle, over: .seconds(1.0)))
            }
            .opacity(Motion.seen(0, over: 0.3)).at(Canvas.middle)
        }
    }
}

/// The code the agent writes for the list, which turns into the list.
private struct Written: Element {
    private static let lines = [
        "actor ToDo: Page {", "    var items: [String] = []", "    func add(_ item: String) { … }",
        "    var layout: Layout { … }", "}",
    ]
    private static let size = Canvas.box(712, 264)
    private static let place = Point(x: 452, y: Handheld.top + 132)
    let look: Look
    let code: Typeface

    /// It's the list, once Turgai's named: its box is carried to the list's place, shape and colour as the scenes change.
    var body: some Element {
        let clock = Clock.opening
        Ground(size: Canvas.size) {
            RoundedRectangle(cornerRadius: 38)
                .size(Track(Canvas.box(60, 40)).slowOut(to: Self.size, at: clock.at(Asking.writes), over: .seconds(0.4)))
                .fill(Paper.ink).at(Self.place)
                // The box itself is what's carried, so it's matched before anything's given that would hold it.
                .matchedGeometryEffect(id: Being.list.name, in: Being.same, properties: [.geometry, .color])
                .opacity(clock.seen(Asking.writes, over: 0.1))
            Ground(size: Self.size) {
                for (place, line) in Self.lines.enumerated() {
                    Text(line).font(.custom(code, size: 28)).color(Color(sRGB: 0xf2f5f7))
                        .reveal(
                            by: .words,
                            Track(0.0).linear(
                                to: 1, at: clock.at(Asking.writes + 0.3 + 0.24 * Double(place)), over: .seconds(0.24))
                        )
                        .at(Point(x: 32, y: 52 + 40 * Double(place)), anchor: .leading)
                }
            }
            .opacity(clock.until(Asking.turns - 0.35, over: 0.3)).at(Self.place)
        }
        .at(Canvas.middle)
    }
}

/// What a program needs once it's written, under it: none of it there yet.
private struct Needs: Element {
    let look: Look

    var body: some Element {
        Ground(size: Canvas.size) {
            need("A place to run", "M8 5l11 7-11 7z", 0, Told.agents + 3.3)
            need("A way to remember", "M6 3h12v18l-6-4-6 4z", 1, Told.agents + 5.0)
            need(
                "A way to connect", "M3 12a3 3 0 1 0 6 0a3 3 0 1 0-6 0M15 12a3 3 0 1 0 6 0a3 3 0 1 0-6 0M9 12h6", 2,
                Told.agents + 6.2)
        }
        .opacity(Clock.opening.until(Asking.turns - 0.2, over: 0.25)).at(Canvas.middle)
    }

    private func need(_ name: String, _ icon: String, _ place: Int, _ from: Double) -> some Element {
        let y = Handheld.foot - 36 - 96 * Double(2 - place)
        return Ground(size: Canvas.size) {
            RoundedRectangle(cornerRadius: 16).size(Canvas.box(72, 72)).stroke(Paper.quiet, width: 4).at(Point(x: 132, y: y))
            Icon(path: icon, color: Paper.quiet, width: 4, side: 38).at(Point(x: 132, y: y))
            look.set(name, .value, Points.film, Paper.ink).at(Point(x: 192, y: y), anchor: .leading)
        }
        .offset(Clock.opening.rises(from)).opacity(Clock.opening.seen(from)).at(Canvas.middle)
    }
}

/// The iPhone Duo with the app, in one place all along: what's asked for is asked on it, and what they do is seen on it.
private struct Handheld: Element {
    static let scale = 0.7
    /// Against the picture's right margin.
    static let place = Point(x: 1824 - 578 * scale, y: 540)
    static let (top, foot) = (540 - 412 * scale, 540 + 412 * scale)
    static let screen = Canvas.box(1120 * scale, 788 * scale)
    static let corner = 48 * scale
    static let app = 1.12
    static let move = "Plan my week every Sunday"
    static let answer = "Done. Every Sunday at 18:00."
    static let planned = "Planned. Your run is on Thursday."
    let look: Look
    let clock: Clock

    /// How big it is in the pattern, to be its size on the picture.
    private static var grown: Double { scale / View.first.scale }

    var body: some Element {
        // It comes out of the agent it was asked on, once there's something to ask it: on its own time from then, in the
        // pattern, where it makes room for one more.
        let again = Clock(origin: View.all.time)
        let places: Track<Point> = .steps(
            on: again, View.all.inScene(Self.place), [(View.wide.time, View.wide.inScene(Self.place), View.wide.over)])
        Ground(size: Canvas.size) {
            Filmed(clock: clock) {
                Run(from: clock.at(View.all.time)) {
                    Phone(look: look, clock: again).named("phone-again")
                        .scale(.constant(Scale(clamping: Self.grown))).compositingGroup().at(places)
                        .matchedGeometryEffect(id: Being.agent.name, in: Being.same).transition(.opacity)
                }
                .animation(.slowInOut, over: .seconds(View.all.over))
            }
            asks(Making(.gym).asks, Planning.hears)
            asks(Self.move, Move.hears)
        }
        .at(Canvas.middle)
    }

    /// What was asked goes from the phone to the agent.
    private func asks(_ text: String, _ time: Double) -> some Element {
        let scale = Self.scale * Self.app
        let from = Point(
            x: Self.place.x + scale * (AppWindow.trailing - Bubble.width(look, text) / 2 - 500), y: Self.place.y + scale * (503 - 352))
        let asked = clock.at(time)
        return Run(from: asked, until: Cue("hears \(text)", after: asked, by: .seconds(0.7))) {
            Note(look: look, text: text, color: look.theme.yours, ink: Paper.ink)
                .at(Track(Placement(from)).hold(for: .seconds(0.05)).slowInOut(to: clock.place(.agent), over: .seconds(0.8)))
                .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(Scale(clamping: 0.7)))))
        }
        .animation(.slowInOut, over: .seconds(0.15))
    }
}

/// The iPhone Duo with the app, as it is at the film's seconds on the clock of what holds it.
private struct Phone: Element {
    let look: Look
    let clock: Clock

    /// The app's seconds at the film's, on its clock: where the app is as the scene starts, and on from there.
    private func runs(_ runs: [(app: Double, at: Double)]) -> Track<Moment> {
        func app(at time: Double) -> Double {
            guard let next = runs.firstIndex(where: { $0.at > time }) else { return runs[runs.count - 1].app }
            guard next > 0 else { return runs[0].app }
            let (from, to) = (runs[next - 1], runs[next])
            return from.app + (to.app - from.app) * (time - from.at) / (to.at - from.at)
        }
        // Two of the film's moments a frame apart are a skip in the app's time: it's there at once, with none of what's
        // between shown on the way.
        var before = clock.origin
        return runs.filter { $0.at > clock.origin }.reduce(Track(Moment.seconds(app(at: clock.origin)))) { track, next in
            defer { before = next.at }
            let length = Length.seconds(max(0, clock.local(next.at) - track.length.seconds))
            return next.at - before <= 0.03
                ? track.move(to: .seconds(next.app), over: length, .hold) : track.linear(to: .seconds(next.app), over: length)
        }
    }

    /// The longer film's seconds the app is at: what isn't told here is gone past in one step.
    private var time: Track<Moment> {
        let (todo, weather, gym) = (Making(.todo), Making(.weather), Making(.gym))
        return runs([
            (todo.types, Asking.types), (todo.sends, Asking.sends), (todo.writes, Asking.writes), (todo.checks, Asking.lives),
            (todo.lives, Asking.lives + 0.1), (todo.lands + 0.35, Asking.lives + 1.55), (todo.lands + 0.35, Asking.opens - 0.05),
            (todo.opens, Asking.opens), (todo.opens + 2.8, Asking.opens + 2.8), (todo.closes, Asking.opens + 2.81),
            (todo.closes + 0.45, Asking.opens + 3.26),
            (weather.types, Asking.weather), (weather.sends, Asking.weather + 0.4), (weather.lives, Asking.rises),
            (weather.lands + 0.25, Asking.rises + 1.0), (weather.closes + 0.45, Asking.rises + 1.01),
            (weather.closes + 0.45, Planning.types - 0.02), (gym.types, Planning.types), (gym.sends, Planning.sends),
            (gym.writes, Planning.sends + 0.3), (gym.lives, Planning.lives), (gym.leaves - 0.5, Planning.runs - 0.6),
            (gym.lands + 0.25, Planning.runs + 0.5),
        ])
    }
    /// The same for its pages, as the rain changes them.
    private var pages: Track<Moment> {
        runs([
            (Rain.rains - 0.02, Shower.rains), (Rain.rains + 0.5, Shower.rains + 0.5), (Rain.gym - 0.02, Shower.gym),
            (Rain.gym + 0.5, Shower.gym + 0.5), (Rain.packs - 0.02, Shower.packs), (Rain.packs + 0.5, Shower.packs + 0.5),
        ])
    }

    var body: some Element {
        // It opens as the film does; on any later clock it's open.
        Duo(opens: clock.origin > 0 ? nil : 0) {
            Rectangle().size(Canvas.box(1, 1)).fill(Paper.clear).at(Point(x: 560, y: 394))
        } inner: {
            Ground(size: AppWindow.size) {
                AppWindow(look: look, isLive: true).currentTime(time).at(AppWindow.middle)
                Ground(size: AppWindow.size) { change }.opacity(clock.seen(Told.rain, over: 0.01)).at(AppWindow.middle)
                approval.at(AppWindow.middle)
            }
            .scale(.constant(Scale(clamping: Handheld.app))).at(Point(x: 560, y: 394))
        }
    }

    /// The new object asks before it reads another, and is let: the decision is the owner's.
    private var approval: some Element {
        let theme = look.theme
        let (from, tap) = (Planning.asks, Planning.allowed)
        let card = Canvas.box(660, 200)
        return Ground(size: AppWindow.size) {
            Rectangle().size(AppWindow.size).fill(Color(sRGB: 0x182c3b, alpha: 0.28)).at(AppWindow.middle)
            Ground(size: card) {
                RoundedRectangle(cornerRadius: 28).size(card).fill(theme.surface)
                    .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.2), radius: 30, y: 14).at(Point(x: 330, y: 100))
                look.set("Training wants to read Weather", .value, Points.app).at(Point(x: 330, y: 64))
                look.set("Not now", .value, Points.app, theme.quiet).at(Point(x: 210, y: 140))
                Ground(size: Canvas.box(170, 60)) {
                    RoundedRectangle(cornerRadius: 30).size(Canvas.box(170, 60)).fill(Paper.ink).at(Point(x: 85, y: 30))
                    look.set("Allow", .value, Points.app, .white).at(Point(x: 85, y: 30))
                }
                .scale(Track<Scale>.steps(on: clock, 1, [(tap, 0.94, 0.1), (tap + 0.12, 1, 0.12)])).at(Point(x: 450, y: 140))
                Circle().size(Canvas.box(64, 64)).fill(Color(sRGB: 0x182c3b, alpha: 0.25))
                    .opacity(clock.seen(tap - 0.25, tap + 0.1, over: 0.15)).at(Point(x: 462, y: 152))
            }
            .offset(clock.rises(from)).at(AppWindow.middle)
        }
        .opacity(clock.seen(from, tap + 0.25, over: 0.2))
    }

    /// What the longer film's app doesn't have: the pages by themselves in the rain, one more thing asked and answered, and the
    /// pages while the server's gone.
    @ElementBuilder private var change: some Element {
        let theme = look.theme
        AppWindow(look: look, isLive: true).currentTime(pages)
            .mask { Rectangle().size(Canvas.box(380, 704)).at(Point(x: 190, y: 352)) }.at(AppWindow.middle)
        let (types, sends) = (Move.types, Move.sends)
        let width = Bubble.width(look, Handheld.move)
        let column = Canvas.box(619, 500)
        let middle = Point(x: 690.5, y: 364)
        // What goes up under the conversation's name fades out there, as in the app's own.
        let fades = AppWindow.fadingUnder
        // The conversation goes up for what's asked, and again for what the agent says once it has planned.
        let again = Move.changes + 0.2
        let up = clock.steps(AppWindow.middle, [(sends, Point(x: 500, y: 196), 0.4), (again, Point(x: 500, y: 150), 0.3)])
        let rises = Track<Point>.steps(on: clock, .zero, [(again, Point(x: 0, y: -46), 0.3)])
        Ground(size: AppWindow.size) {
            Rectangle().size(column).fill(theme.canvas).at(middle)
            AppWindow(look: look, isLive: true).currentTime(time).mask { Rectangle().size(column).at(middle) }.at(up)
        }
        .mask { Rectangle().size(column).fill(fades).at(middle) }.opacity(clock.seen(sends - 0.05, over: 0.01)).at(AppWindow.middle)
        Rectangle().size(Canvas.box(340, 34)).fill(theme.field).at(Point(x: 610, y: 650))
            .opacity(clock.seen(types, sends, over: 0.05))
        look.set(Handheld.move, .text, Points.app)
            .reveal(by: .characters, Track(0).hold(until: clock.at(types)).linear(to: 1, over: .seconds(sends - types - 0.15)))
            .at(Point(x: 440, y: 650), anchor: .leading).opacity(clock.until(sends, over: 0.05))
        Bubble(look: look, text: Handheld.move, mine: true).offset(rises).opacity(clock.seen(sends, over: 0.08))
            .at(
                clock.steps(
                    Point(x: 422 + width / 2, y: 650), [(sends, Point(x: AppWindow.trailing - width / 2, y: 503), 0.3)]))
        Bubble(look: look, text: Handheld.answer, mine: false).offset(rises).opacity(clock.seen(Move.made + 0.6, over: 0.15))
            .at(Point(x: AppWindow.leading + Bubble.width(look, Handheld.answer) / 2, y: 569))
        Bubble(look: look, text: Handheld.planned, mine: false).opacity(clock.seen(again + 0.25, over: 0.15))
            .at(Point(x: AppWindow.leading + Bubble.width(look, Handheld.planned) / 2, y: 569))
        Ground(size: AppWindow.card) {
            Rectangle().size(Canvas.box(90, 20)).fill(theme.surface).at(Point(x: 20, y: 70), anchor: .leading)
            look.set("Run on Thu", .small, Points.app, theme.quiet).at(Point(x: 24, y: 70), anchor: .leading)
        }
        .opacity(clock.seen(Move.changes, over: 0.2)).at(AppWindow.card(.gym))
        // What the app shows while the server's gone.
        for (thing, being) in [(Thing.todo, Being.list), (.weather, .weather), (.gym, .plan)] {
            Ground(size: AppWindow.card) {
                Rectangle().size(Canvas.box(290, 40)).fill(theme.surface).at(Point(x: 166, y: 70))
                Rectangle().size(Canvas.box(180, 54)).fill(theme.surface).at(Point(x: 228, y: 52))
                RoundedRectangle(cornerRadius: 6).size(Canvas.box(126, 15)).fill(theme.idle).at(Point(x: 24, y: 70), anchor: .leading)
                RoundedRectangle(cornerRadius: 6).size(Canvas.box(84, 28)).fill(theme.idle).at(Point(x: 308, y: 52), anchor: .trailing)
            }
            .opacity(clock.seen(Power.stops + 0.1, Power.back(being), over: 0.15)).at(AppWindow.card(thing))
        }
    }
}

/// The objects of the story, two by two in the pattern: the weather and the agent are both beside the plan, so each tells it
/// the same way.
private enum Being: CaseIterable {
    case weather, plan, list, agent, schedule

    static let step = 500.0
    var cell: (column: Int, row: Int) {
        switch self {
        case .weather: (0, 0)
        case .plan: (1, 0)
        case .agent: (1, 1)
        case .list: (0, 1)
        case .schedule: (2, 0)
        }
    }
    var middle: Point { Self.place(cell.column, cell.row) }
    /// What it's known by, for what goes to where it is.
    var name: String { "\(self)" }
    /// What's one thing from scene to scene: what's written and the list it is, the phone and the agent asked on it,
    /// each object and what's built of it.
    static let same = Namespace("objects")
    static func place(_ column: Int, _ row: Int) -> Point { Point(x: 960 + step * (Double(column) - 0.5), y: 540 + step * (Double(row) - 0.5)) }

    var color: Color {
        switch self {
        case .weather: Paper.yellow
        case .plan: Paper.cobalt
        case .list: Paper.signal
        case .agent: Paper.ink
        case .schedule: Color(sRGB: 0x9db0ff)
        }
    }
    var ink: Color { self == .weather || self == .schedule ? Paper.ink : .white }
    var shape: PartsPattern.Shape {
        switch self {
        case .weather: .circle
        case .plan: .quarter
        case .list: .bar
        case .agent: .square
        case .schedule: .half
        }
    }
    /// How big a part of the pattern is, on its square of 26 points, and how much bigger one that's alive.
    static let side = 300.0
    static let grown = 1.3
    /// From its middle to its edge.
    static let reach = side * grown * 11 / 26
    /// How many of its points one of the concept's is, so that what it says is one of the film's sizes beside the phone, and
    /// the next one up from near. What's only read from near is set for there.
    static var points: Double { Points.film / (View.all.scale * grown) }
    static var nearPoints: Double { Points.film / (View.near.scale * grown) }
}

/// Where the film looks from, inside: how near, and where the middle of the pattern is on the picture then.
private struct View {
    let time, over, scale: Double
    let middle: Point

    private init(_ time: Double, over: Double, _ scale: Double, middle: Point) {
        (self.time, self.over, self.scale, self.middle) = (time, over, scale, middle)
    }
    /// Looking at a point of the pattern.
    private init(_ time: Double, over: Double, at point: Point, _ scale: Double) {
        self.init(
            time, over: over, scale, middle: Point(x: 960 - scale * (point.x - 960), y: 540 - scale * (point.y - 540)))
    }

    /// Where a point of the pattern is on the picture then.
    func onScreen(_ point: Point) -> Point {
        Point(x: middle.x + scale * (point.x - 960), y: middle.y + scale * (point.y - 540))
    }
    /// The point of the pattern that's at a point of the picture then.
    func inScene(_ point: Point) -> Point {
        Point(x: 960 + (point.x - middle.x) / scale, y: 540 + (point.y - middle.y) / scale)
    }
    /// The point of the pattern in the middle of the picture then: what the camera's on.
    var on: Point { inScene(Canvas.middle) }

    /// By themselves, in the middle of the picture.
    static let first = View(0, over: 0, 0.64, middle: Point(x: 960, y: 540))
    /// Beside the phone, from when something's asked for on it: as near, and to the left.
    static let all = View(Told.plan - 0.75, over: 0.95, first.scale, middle: Point(x: 519, y: 540))
    /// Nearer once, for what they tell each other: as much nearer as the film's sizes are apart.
    /// A little to the left, for one more beside the plan.
    static let wide = View(Told.move - 0.9, over: 0.9, all.scale, middle: Point(x: 381, y: 540))
    static let near = View(Told.rain - 0.5, over: 1.4, all.scale * 68 / 48, middle: Point(x: 720, y: 540))
    static func onScreen(_ being: Being) -> Point { all.onScreen(being.middle) }
    /// On the chip, and as small, among the worlds.
    static let far = 0.09
    static let pi = Point(x: 480, y: 540)
    static let chip = Point(x: 480 - 102 * 1.2, y: 540 - 4 * 1.2)
    static let among = (scale: far, middle: Point(x: 960, y: 590))

    static let views = [
        first,
        all,
        near,
        View(Shower.rests - 0.1, over: 1.4, all.scale, middle: all.middle),
        wide,
        View(Told.home - 0.1, over: 1.8, far, middle: chip),
        View(Told.home + 2.3, over: 0.9, far, middle: among.middle),
    ]
    /// The camera's: how close it is, and the point of the pattern it's on.
    static func zooms(on clock: Clock) -> Track<Scale> {
        .steps(on: clock, Scale(clamping: views[0].scale), views.dropFirst().map { ($0.time, Scale(clamping: $0.scale), $0.over) })
    }
    static func points(on clock: Clock) -> Track<Placement> {
        // From its own middle, which is the pattern's.
        func placement(_ view: View) -> Placement { .inLayout + .offset(x: view.on.x - 960, y: view.on.y - 540) }
        return .steps(on: clock, placement(views[0]), views.dropFirst().map { ($0.time, placement($0), $0.over) })
    }
    /// What's only read from near is there while the film is.
    static func prints(on clock: Clock) -> Track<Opacity> { printed(1, 0, on: clock) }
    /// What something is from near, and from where the film mostly is.
    static func printed<Value>(_ near: Value, _ far: Value, on clock: Clock) -> Track<Value> {
        .steps(on: clock, far, [(views[2].time + 0.6, near, 0.5), (views[3].time + 0.2, far, 0.4)])
    }
}

/// What the film's camera sees: the pattern and what's in it, from where the film looks then. What's in it is placed by
/// the pattern's points, and stays in its place there however near the film is.
private struct Filmed<Content: Element>: Element {
    let clock: Clock
    @ElementBuilder let content: () -> Content

    var body: some Element {
        Camera(zoom: View.zooms(on: clock), on: View.points(on: clock)) { Ground(size: Canvas.size) { content() } }
    }
}

/// The site's pattern, one all through the film: everything's on its grid, and its parts turn now and then, as they do there.
private enum Parts {
    static let faint = Color(sRGB: 0x7c8790, alpha: 0.13)

    static func shape(_ column: Int, _ row: Int) -> PartsPattern.Shape { PartsPattern.rows[(row + 6) % 6][(column + 8) % 6] }
    static func part(_ column: Int, _ row: Int) -> Path {
        Path(shape(column, row).path, in: Size(width: 26, height: 26))
    }

    /// Half a turn, and after a while the other, on a scene's clock: as far turned as it starts as it was by then. None
    /// of them turns while the power's off, nor while one scene gives way to the next, where both show it.
    static func turns(_ column: Int, _ row: Int, on clock: Clock) -> Track<Angle> {
        let seed = abs(column * 5 + row * 3 + 20)
        guard shape(column, row) != .circle, seed % 5 < 3 else { return Track(.zero) }
        let still = [
            Power.stops...(Power.returns + 0.4), Asking.turns...(Asking.turns + Asking.changes),
            Landing.gathers...(Landing.gathers + Landing.rows), Clock.others.origin...Clock.others.origin,
            Landing.goes...(Landing.goes + Landing.settles),
        ]
        let times = stride(from: 3.5 + Double(seed * 7 % 10), to: Part.length - 2, by: 10)
            .filter { time in !still.contains { $0.overlaps(time...(time + 1.3)) } }
        let done = times.filter { $0 < clock.origin }.count
        return times.dropFirst(done).enumerated().reduce(Track(.degrees(180 * Double(done)))) { track, turn in
            track.hold(until: clock.at(turn.element))
                .slowInOut(to: .degrees(180 * Double(done + turn.offset + 1)), over: .seconds(1.3))
        }
    }
}

/// The pattern behind the phone, before Turgai's named: the rows the phone and what's written aren't in.
private struct Behind: Element {
    var body: some Element {
        Ground(size: Canvas.size) {
            for row in -4...5 where row != 0 && row != 1 {
                for column in -5...6 {
                    Parts.part(column, row).fill(Parts.faint).size(Canvas.box(Being.side, Being.side))
                        .rotation(Parts.turns(column, row, on: .opening)).at(Being.place(column, row))
                }
            }
        }
        .scale(.constant(Scale(clamping: View.first.scale))).at(Canvas.middle)
    }
}

/// The pattern around the screens at the end, some of it lighting up. The four come onto it before they go to the phone.
private struct Around: Element {
    static func place(_ column: Int, _ row: Int) -> Point {
        let step = Being.step * View.first.scale
        return Point(x: 960 + step * (Double(column) - 0.5), y: 540 + step * Double(row))
    }

    var body: some Element {
        let side = Being.side * View.first.scale
        Ground(size: Canvas.size) {
            for row in -1...1 {
                for column in -2...3 {
                    Parts.part(column, row).fill(color(column, row)).size(Canvas.box(side, side))
                        .rotation(Parts.turns(column, row, on: .row)).opacity(isThere(column, row)).at(Self.place(column, row))
                }
            }
        }
        .opacity(Clock.row.seen(Landing.gathers + 0.2, Landing.goes - 0.1, over: 0.6)).at(Canvas.middle)
    }

    /// None where the four are.
    private func isThere(_ column: Int, _ row: Int) -> Track<Opacity> {
        row == 0 && (-1...2).contains(column) ? Track(0) : Track(1)
    }

    private func color(_ column: Int, _ row: Int) -> Track<Color> {
        let seed = abs(column * 5 + row * 3 + 20)
        guard row != 0, seed % 4 == 1 else { return Track(Parts.faint) }
        // While they're by themselves: beside the screens they'd look like more of them.
        let from = Landing.gathers + 1.0 + Double(seed % 7) * 0.12
        return .steps(on: .row, Parts.faint, [(from, [Paper.yellow, Paper.cobalt, Paper.signal][seed % 3], 0.4), (from + 1.4, Parts.faint, 0.6)])
    }
}

/// Inside: the pattern, and the objects in it.
private struct Within: Element {
    let look: Look
    let clock: Clock

    var body: some Element {
        // Where they run: a Raspberry Pi, with all of them on its chip. It's in the pattern, as big as holds them all.
        let from = Told.home - 0.1
        let times = 1.2 / View.far
        let shown = clock.seen(from, Told.home + 2.3, over: 0.001)
        Ground(size: Canvas.size) {
            Rectangle().size(Canvas.size).fill(Paper.ground)
                .opacity(clock.until(Told.home + 2.4, over: 0.4)).at(Canvas.middle)
            Filmed(clock: clock) {
                Pi().scale(.constant(Scale(clamping: times))).at(Point(x: 960 + 102 * times, y: 540 + 4 * times))
            }
            .opacity(shown)
            // The ground they were on goes, and the chip's under them.
            Rectangle().size(Canvas.size).fill(Paper.ground).opacity(clock.until(from + 0.1, over: 0.5)).opacity(shown)
                .at(Canvas.middle)
            look.set("Raspberry Pi", .text, Points.film, Paper.ink).opacity(clock.seen(from + 1.4)).opacity(shown)
                .at(Point(x: View.pi.x, y: 850))
            Filmed(clock: clock) {
                field
                // The agent's over the others: what it makes comes out from under it.
                for being in Being.allCases where being != .agent { placed(Shape(look: look, clock: clock, being: being)) }
                placed(Shape(look: look, clock: clock, being: .agent))
                notes
            }
        }
        .at(Canvas.middle)
    }

    private func placed(_ shape: Shape) -> some Element { shape.at(shape.comes) }

    /// All the others: some of them come on as it's said that everything is one.
    @ElementBuilder private var field: some Element {
        // The schedule isn't there until the others have these rows to themselves.
        let taken = Being.allCases.filter { $0 != .schedule }.map(\.cell)
        for row in -4...5 {
            for column in -5...6 where !taken.contains(where: { $0.column == column && $0.row == row }) {
                part(column, row)
            }
        }
        // Where the weather and the plan will be.
        for (being, comes) in [(Being.weather, Asking.rises + 0.4), (.plan, View.all.time)] {
            Path(being.shape.path, in: Size(width: 26, height: 26))
                .fill(
                    Track<Color>.steps(on: clock, Self.faint, [(Told.runtime + 3.2, being.color, 0.3), (Told.runtime + 4.6, Self.faint, 0.6)])
                )
                .size(Canvas.box(Being.side, Being.side)).opacity(clock.seen(Asking.turns + 0.1, comes, over: 0.5)).at(being.middle)
        }
    }

    private static let faint = Parts.faint

    private func part(_ column: Int, _ row: Int) -> some Element {
        let place = abs(row * 7 + column * 3)
        let bright = [Paper.yellow, Paper.cobalt, Paper.signal][place / 3 % 3]
        let from = Told.runtime + 2.7 + 0.07 * Double(place % 14)
        let color: Track<Color> =
            place % 3 == 0 ? .steps(on: clock, Self.faint, [(from, bright, 0.3), (Told.runtime + 4.6, Self.faint, 0.6)]) : Track(Self.faint)
        let isNear = (-1...2).contains(column) && (-1...2).contains(row)
        // What's written, and the phone, are where the middle rows will be. Beside the phone the four have those rows to
        // themselves, and room; the others are back for the machine they all run on.
        let comes = Asking.turns + 0.2 + 0.05 * Double(place % 9)
        let isMiddle = row == 0 || row == 1
        // Where one more of them is by then, there's no part to come back.
        let isTaken = Being.schedule.cell == (column, row)
        let middle: [(at: Double, to: Opacity, over: Double)] =
            [(comes, 1, 0.4), (View.all.time, 0, 0.5)] + (isNear && !isTaken ? [(Told.home - 0.1, 1, 0.6)] : [])
        let there = Track<Opacity>.steps(on: clock, isMiddle ? 0 : 1, isMiddle ? middle : isNear ? [] : [(Told.home + 0.2, 0, 0.7)])
        return Parts.part(column, row).fill(color).size(Canvas.box(Being.side, Being.side)).rotation(Parts.turns(column, row, on: clock))
            .opacity(there).at(Being.place(column, row))
    }

    /// What they tell each other: the agent as the others do.
    /// What they tell each other in this scene: the agent as the others do.
    @ElementBuilder private var notes: some Element {
        let told: [(text: String, from: Being, to: Being, at: Double, over: Double)] = [
            ("2 left", .list, .agent, Asking.talks, 1.0), ("6 °C, sunny", .weather, .plan, Planning.follows, 1.0),
            ("It’s raining", .weather, .plan, Shower.gym - 1.2, 1.2), ("Bring a bag", .plan, .list, Shower.packs - 1.2, 1.2),
            ("It’s Sunday", .schedule, .plan, Move.notifies, 0.95), ("Plan next week", .plan, .agent, Move.proposes, 0.95),
            ("Run on Thursday", .agent, .plan, Move.tells, 0.95),
        ]
        for note in told where note.at >= clock.origin { tells(note.text, note.from, note.to, note.at, over: note.over) }
    }

    /// It leaves the one's edge and is taken in by the other, which changes as it lands.
    private func tells(_ text: String, _ from: Being, _ to: Being, _ time: Double, over: Double = 1.0) -> some Element {
        // Which way the other is, by their places in the pattern.
        let (across, down) = (Double(to.cell.column - from.cell.column), Double(to.cell.row - from.cell.row))
        let far = (across * across + down * down).squareRoot()
        let (x, y) = (across / far, down / far)
        let leaves = Placement.place(of: clock.name(from), at: Anchor(x: 0.5 + x * 11 / 26, y: 0.5 + y * 11 / 26))
        let lands = clock.place(to) + .offset(x: -x * 40, y: -y * 40)
        // It's there for its way: it comes out of the one, and goes into the other as it gets there.
        let leaving = clock.at(time)
        return Run(from: leaving, until: Cue("\(to) hears \(from)", after: leaving, by: .seconds(over - 0.15))) {
            Note(look: look, text: text, color: from.color, ink: from.ink, isEdged: true, points: Points.film / View.all.scale)
                .at(Track(leaves).slowInOut(to: lands, over: .seconds(over)))
                .transition(.opacity.combined(with: .scale(Scale(clamping: 0.6))))
        }
        .animation(.slowOut, over: .seconds(0.15))
    }
}

/// What one tells another, on a strip, a bit askew, as in the app's conversations: in the film's size for words, and as
/// wide as what it says.
private struct Note: Element {
    let look: Look
    let text: String
    let color, ink: Color
    /// Whether it has an edge, to be seen on what has its colour.
    var isEdged = false
    var points = Points.film

    var body: some Element {
        Stack(.layered) {
            if isEdged {
                RoundedRectangle(cornerRadius: 6).fill(Paper.ground)
                    .size(Extent(share: 1, fixed: Canvas.box(4 * points, 4 * points))).rotation(.degrees(-0.8))
            }
            RoundedRectangle(cornerRadius: 4).fill(color).size(Extent.natural).rotation(.degrees(-0.8))
            look.set(text, .text, points, ink)
                .padding(Insets(horizontal: Distance(clamping: 14 * points), vertical: 0))
                .frame(height: Distance(clamping: 36 * points))
        }
    }
}

/// An object: its shape, bigger than the parts that aren't alive, and in it how it stands, which only it changes, in place.
private struct Shape: Element {
    let look: Look
    let clock: Clock
    let being: Being

    private static let size = Canvas.box(Being.side, Being.side)
    private static let middle = Point(x: Being.side / 2, y: Being.side / 2)
    /// What it has no colour as, while the server's gone.
    private static let still = Color(sRGB: 0xdad8d1)

    /// When the agent makes it: it comes out of the agent, to its place.
    private var born: Double? {
        switch being {
        case .weather: Asking.rises
        case .plan: Planning.lives
        case .schedule: Move.made
        case .list, .agent: nil
        }
    }
    private var grows: Track<Scale> {
        let grown = Scale(clamping: Being.grown)
        guard let born else { return Track(grown) }
        return .steps(on: clock, Scale(clamping: Being.grown * 0.3), [(born, grown, 0.6)])
    }
    /// Where it is: its place in the pattern, which what's made gets to from the agent's. What holds it places it by this.
    var comes: Track<Placement> {
        guard let born else { return Track(Placement(being.middle)) }
        return clock.steps(clock.place(.agent), [(born, Placement(being.middle), 0.6)])
    }

    var body: some Element {
        let fill = Track<Color>.steps(on: clock, being.color, [(Power.stops, Self.still, 0.3), (Power.back(being), being.color, 0.35)])
        let lit = Track<Opacity>.steps(on: clock, 1, [(Power.stops, 0, 0.25), (Power.back(being) + 0.1, 1, 0.3)])
        // What something turned into says what it is once it has its shape.
        let named = clock.seen(Asking.turns + 0.6, over: 0.35)
        // On the machine they run on they're too small to say anything: what they say goes as the film pulls back.
        let read = clock.until(Told.home + 0.2, over: 0.6)
        Ground(size: Self.size) {
            // Each is one thing with what it was and what's built of it: the list what was written, the agent the phone
            // it was asked on, whose frame its square has as it comes. A schedule is only here.
            if being == .schedule {
                Path(being.shape.path, in: Size(width: 26, height: 26)).fill(fill).size(Self.size).at(Self.middle)
            } else {
                Path(being.shape.path, in: Size(width: 26, height: 26)).fill(fill).size(Self.size).at(Self.middle)
                    .matchedGeometryEffect(
                        id: being.name, in: Being.same, properties: being == .agent ? .geometry : [.geometry, .color])
            }
            Ground(size: Self.size) { says }.opacity(lit).opacity(born == nil ? named : Track(1)).opacity(read).at(Self.middle)
        }
        .scale(grows).opacity(isOn).named(clock.name(being))
    }

    /// The others step back while one of them is named.
    private var isOn: Track<Opacity> {
        let named: [(Being, Double)] = [(.list, Told.runtime + 8.7), (.weather, Told.runtime + 10.0), (.agent, Told.runtime + 11.1)]
        // What something turned into is there as its scene is.
        let from = born ?? Asking.turns
        var steps: [(at: Double, to: Opacity, over: Double)] = [(from, 1, born == nil ? 0.02 : 0.1)]
        steps += named.map { (at: $0.1, to: $0.0 == being ? 1 : 0.18, over: 0.35) as (at: Double, to: Opacity, over: Double) }
        steps += [(Planning.types - 0.6, 1, 0.4)]
        return .steps(on: clock, 0, steps.filter { $0.at >= from })
    }

    /// One of the ways it stands: it comes up into its place as the one before goes.
    private func stands(_ from: Double?, _ to: Double?, @ElementBuilder _ face: () -> some Element) -> some Element {
        let comes = from.map { [(at: $0 + 0.12, over: 0.24)] } ?? []
        let goes = to.map { [(at: $0, over: 0.13)] } ?? []
        let seen: Track<Opacity> = clock.steps(
            from == nil ? 1 : 0, comes.map { ($0.at, 1, $0.over) } + goes.map { ($0.at, 0, $0.over) })
        let place: Track<Point> = clock.steps(
            Point(x: 0, y: from == nil ? 0 : 24),
            comes.map { ($0.at, .zero, $0.over) } + goes.map { ($0.at, Point(x: 0, y: -24), $0.over) })
        let face = face()
        return Ground(size: Self.size) { face }.offset(place).opacity(seen).at(Self.middle)
    }

    @ElementBuilder private var says: some Element {
        switch being {
        case .weather:
            stands(nil, Shower.rains) { sky(Icon.sun, "6°", "Sunny") }
            stands(Shower.rains, nil) { sky(Icon.rain, "4°", "Rain") }
        case .plan:
            stands(nil, Planning.runs) { training("Plan", "") }
            stands(Planning.runs, Shower.gym) { training("Run", "6 km, outside") }
            stands(Shower.gym, nil) { training("Gym", "Indoors") }
            // What's next, under today's.
            look.set("Run on Thu", .small, Being.points, .white).offset(clock.rises(Move.changes + 0.1, by: 24))
                .opacity(clock.seen(Move.changes + 0.1, over: 0.25)).at(Point(x: 42, y: 166), anchor: .leading)
        case .list:
            stands(nil, Asking.saves) { ListFace(look: look, value: "4 left") }
            stands(Asking.saves, View.all.time) { ListFace(look: look, value: "2 left") }
            stands(View.all.time, Shower.packs) { ListFace(look: look, value: "1 left") }
            stands(Shower.packs, nil) { ListFace(look: look, value: "2 left") }
        case .agent:
            look.set("Agent", .value, Being.points, .white).at(Self.middle)
        case .schedule:
            stands(nil, Move.due) { look.set("Sunday", .value, Being.points, being.ink).at(Point(x: 150, y: 116)) }
            stands(Move.due, nil) { look.set("18:00", .value, Being.points, being.ink).at(Point(x: 150, y: 116)) }
            // How often it's due, under when.
            look.set("Weekly", .small, Being.points, being.ink).at(Point(x: 150, y: 172))
        }
    }

    /// The weather's sign over how warm it is; from near, what it's like under that.
    @ElementBuilder private func sky(_ sign: String, _ value: String, _ line: String) -> some Element {
        Icon(path: sign, color: Paper.ink, width: 3.5, side: 38).at(View.printed(Point(x: 150, y: 104), Point(x: 150, y: 120), on: clock))
        look.set(value, .value, Being.points, being.ink).at(View.printed(Point(x: 154, y: 156), Point(x: 154, y: 172), on: clock))
        look.set(line, .text, Being.nearPoints, being.ink).opacity(View.prints(on: clock)).at(Point(x: 150, y: 210))
    }
    /// The plan's sign, what's on today, and from near what that is.
    @ElementBuilder private func training(_ value: String, _ line: String) -> some Element {
        Icon(path: Icon.dumbbell, color: .white, width: 3.5, side: 38).at(Point(x: 61, y: 68))
        look.set(value, .value, Being.points, .white).at(Point(x: 42, y: 118), anchor: .leading)
        look.set(line, .text, Being.nearPoints, .white).opacity(View.prints(on: clock)).at(Point(x: 42, y: 172), anchor: .leading)
    }
}

/// What the list says, on its shape: how much is left.
private struct ListFace: Element {
    let look: Look
    let value: String

    var body: some Element {
        Ground(size: Canvas.box(Being.side, Being.side)) {
            look.set(value, .value, Being.points, .white).at(Point(x: 42, y: 150), anchor: .leading)
            Icon(path: Icon.check, color: .white, width: 3.5, side: 38).at(Point(x: 239, y: 150))
        }
    }
}

/// Whose models the agent works with, over it once it's named: all of them, and then one after another is in it.
private struct Models: Element {
    private static let all: [(name: String, logo: String?)] = [
        ("Anthropic", "anthropic"), ("OpenAI", "openai"), ("Google", "googlegemini"), ("Ollama", "ollama"), ("Apple", nil),
    ]
    private static let comes = Told.runtime + 11.1
    private static func uses(_ place: Int) -> Double { comes + 0.4 + 0.36 * Double(place) }
    private static let goes = View.all.time - 0.3
    private static let height = 68.0
    let look: Look
    let clock: Clock
    let logos: [String: String]

    /// When one of them is used, from its name to the next one's.
    private func used(_ place: Int) -> Track<Double> {
        let next = place + 1 < Self.all.count ? [(at: Self.uses(place + 1), to: 0.0, over: 0.15)] : []
        return .steps(on: clock, 0, [(at: Self.uses(place), to: 1.0, over: 0.15)] + next)
    }

    var body: some Element {
        let side = Being.side * Being.grown * 20 / 26 * View.first.scale
        Ground(size: Canvas.size) {
            Stack(.horizontal, spacing: 16) {
                for (place, model) in Self.all.enumerated() { choice(place, model.name, model.logo) }
            }
            // In the room between the two rows.
            .at(clock.place(.agent) + .offset(y: -Being.step * View.first.scale / 2))
            Ground(size: Canvas.box(side, side)) {
                Rectangle().size(Canvas.box(side, side)).fill(Paper.ink).at(Point(x: side / 2, y: side / 2))
                    .opacity(clock.seen(Self.uses(0) - 0.1, over: 0.1))
                for (place, model) in Self.all.enumerated() {
                    sign(model.logo, Track(Color(sRGB: 0xffffff)), 72).opacity(used(place).map { Opacity(clamping: $0) })
                        .at(Point(x: side / 2, y: side / 2))
                }
            }
            .at(clock.place(.agent))
        }
        .opacity(clock.until(Self.goes, over: 0.25)).at(Canvas.middle)
    }

    private func choice(_ place: Int, _ name: String, _ logo: String?) -> some Element {
        let used = used(place)
        let from = Self.comes + 0.07 * Double(place)
        let ground = used.map { Color.interpolate(Color(sRGB: 0xffffff), Paper.ink, $0) }
        let ink = used.map { Color.interpolate(Paper.ink, Color(sRGB: 0xffffff), $0) }
        return Stack(.horizontal, spacing: 14) {
            sign(logo, ink, 34)
            look.set(name, .text, Points.film).color(ink)
        }
        .padding(Insets(top: 0, leading: 22, bottom: 0, trailing: 24)).frame(height: Distance(clamping: Self.height))
        .background(
            RoundedRectangle(cornerRadius: 20).fill(ground)
        )
        .effect(Shadow(color: Color(sRGB: 0x182c3b, alpha: 0.12), radius: 14, y: 7))
        .offset(clock.rises(from)).opacity(clock.seen(from, over: 0.25))
    }

    @ElementBuilder private func sign(_ logo: String?, _ color: Track<Color>, _ side: Double) -> some Element {
        let square = Size(width: 24, height: 24)
        if let logo {
            Path(logos[logo] ?? "", in: square).fill(color).size(Canvas.box(side, side))
        } else {
            Path("M5 5h14v10H5zM2 19h20", in: square).stroke(color, width: 3.6).size(Canvas.box(side, side))
        }
    }
}

/// In the agent, as it makes the plan: it opens over the others, beside the phone it was asked on, and writes.
private struct Thinking: Element {
    private static let lines = [
        "actor Training: Page {", "    var today: String?", "    func hears(_ weather: Weather) { … }", "    var layout: Layout { … }", "}",
    ]
    let look: Look
    let clock: Clock
    let code: Typeface

    private func opens<Value>(_ closed: Value, _ open: Value) -> Track<Value> {
        .steps(on: clock, closed, [(Planning.hears + 0.55, open, 0.45), (Planning.closes, closed, 0.5)])
    }

    var body: some Element {
        let side = Being.side * Being.grown * 20 / 26 * View.all.scale
        // Where the four are, as high as the phone beside it.
        let (width, height) = (847.0, Handheld.foot - Handheld.top)
        let place = opens(clock.place(.agent), Placement(Point(x: 96 + width / 2, y: 540)))
        Ground(size: Canvas.size) {
            Rectangle().size(opens(Canvas.box(side, side), Canvas.box(width, height))).fill(Paper.ink).at(place)
            look.set("Agent", .value, Points.film, .white)
                .opacity(Track<Opacity>.steps(on: clock, 1, [(Planning.hears + 0.55, 0, 0.15), (Planning.closes + 0.25, 1, 0.25)])).at(place)
            Ground(size: Canvas.size) {
                Note(look: look, text: Making(.gym).asks, color: Paper.yellow, ink: Paper.ink)
                    .at(Point(x: 96 + width - 48, y: Handheld.top + 84), anchor: .trailing)
                for (place, line) in Self.lines.enumerated() {
                    Text(line).font(.custom(code, size: 28)).color(Color(sRGB: 0xf2f5f7))
                        .reveal(
                            by: .words,
                            Track(0.0).hold(until: clock.at(Planning.writes + 0.18 * Double(place))).linear(to: 1, over: .seconds(0.18))
                        )
                        .at(Point(x: 144, y: Handheld.top + 200 + 52 * Double(place)), anchor: .leading)
                }
            }
            .opacity(clock.seen(Planning.hears + 0.85, Planning.closes - 0.05, over: 0.15)).at(Canvas.middle)
        }
        .opacity(Track<Opacity>.steps(on: clock, 0, [(Planning.hears + 0.54, 1, 0.02), (Planning.closes + 0.55, 0, 0.05)])).at(Canvas.middle)
    }
}

/// What could be built of them: they come out of the pattern, bigger, and then go to the concept's phone, where three are its
/// widgets, and the agent is the key it's talked to with.
private struct Lands: Element {
    let look: Look

    var body: some Element {
        let says = [Being.weather: "4°", .plan: "Gym", .list: "2 left", .agent: "Agent"]
        Ground(size: Canvas.size) {
            for (place, being) in [Being.weather, .plan, .list, .agent].enumerated() {
                let at = Around.place(place - 1, 0)
                RoundedRectangle(cornerRadius: being == .weather ? 125 : 0).size(Canvas.box(250, 250)).fill(being.color)
                    .at(at)
                    .matchedGeometryEffect(id: being.name, in: Being.same, properties: [.geometry, .color])
                look.set(says[being] ?? "", .value, Points.film, being.ink)
                    .opacity(Clock.row.seen(Landing.gathers + 0.6, over: 0.3)).at(at)
            }
        }
        .at(Canvas.middle)
    }
}

/// What's beside Turgai once the film's pulled back: the site's worlds, slowly going by as they do there, the nearer the
/// faster, and what's told between them. One of them, a product, is asked for something, and has it.
private struct Beside: Element {
    let look: Look
    let clock: Clock

    private struct World {
        var name: String?
        let kind: Outside.Kind
        /// Where it is halfway through, how wide it is, and how far it goes by.
        let at: Point
        let side, goes: Double
        var strength: Opacity = 0.32
    }

    private static let from = Told.home + 2.3
    private static let there = from + 0.9
    private static let ends = Told.screen + 0.5

    private static let site = World(name: "Your website", kind: .lines, at: Point(x: 330, y: 390), side: 200, goes: 90)
    private static let telegram = World(name: "Telegram", kind: .diamonds, at: Point(x: 380, y: 815), side: 190, goes: 120)
    private static let gym = World(name: "The gym", kind: .triangles, at: Point(x: 1500, y: 860), side: 170, goes: 65)
    private static let app = World(name: "Your app", kind: .pluses, at: Point(x: 1580, y: 480), side: 260, goes: 170)
    private static let far = [
        World(kind: .dots, at: Point(x: 770, y: 190), side: 96, goes: 34, strength: 0.16),
        World(kind: .triangles, at: Point(x: 1180, y: 250), side: 84, goes: 28, strength: 0.16),
        World(kind: .pluses, at: Point(x: 1130, y: 950), side: 84, goes: 26, strength: 0.16),
        World(kind: .lines, at: Point(x: 110, y: 640), side: 90, goes: 30, strength: 0.16),
        World(kind: .dots, at: Point(x: 2000, y: 1010), side: 620, goes: 420, strength: 0.08),
    ]

    var body: some Element {
        let asks = Told.home + 3.6
        Ground(size: Canvas.size) {
            for world in Self.far + [Self.site, Self.telegram, Self.gym] { goes(world) { drawn(world) } }
            goes(Self.app) { product(asks) }
            look.set("Turgai", .text, Points.film, Paper.ink).at(Point(x: 960, y: 590 + 140)).opacity(clock.seen(Self.there + 0.3))
            passes(Self.site, true, Self.there + 0.4, Paper.signal)
            passes(Self.telegram, false, Self.there + 0.8, Paper.cobalt)
            passes(Self.gym, true, Self.there + 1.2, Paper.yellow)
            passes(Self.app, true, asks + 0.4, Paper.yellow)
            passes(Self.app, false, asks + 1.0, Paper.yellow)
            passes(Self.site, false, asks + 1.5, Paper.cobalt)
            passes(Self.telegram, true, asks + 2.0, Paper.signal)
        }
        .opacity(clock.until(Told.screen + 0.1, over: 0.35)).at(Canvas.middle)
    }

    /// Where a world is then: up the picture.
    private func place(_ world: World, _ time: Double) -> Point {
        let part = (time - Self.there) / (Self.ends - Self.there)
        return Point(x: world.at.x, y: world.at.y + world.goes * (0.5 - part))
    }

    /// They come in from the edges, as what's in the middle gets smaller, and go on.
    private func goes(_ world: World, @ElementBuilder _ drawn: () -> some Element) -> some Element {
        let first = place(world, Self.there)
        let out = Point(x: 960 + 1.7 * (first.x - 960), y: 590 + 1.7 * (first.y - 590))
        let drawn = drawn()
        return Ground(size: Canvas.box(world.side, world.side)) { drawn }
            .opacity(clock.seen(Self.from, over: 0.5))
            .at(
                Track(out).hold(until: clock.at(Self.from)).slowOut(to: first, over: .seconds(Self.there - Self.from))
                    .linear(to: place(world, Self.ends), over: .seconds(Self.ends - Self.there)))
    }

    @ElementBuilder private func drawn(_ world: World) -> some Element {
        let side = world.side
        Path(Outside.pattern(world.kind), in: Size(width: 100, height: 100))
            .fill(Color(sRGB: 0x182c3b, alpha: world.strength)).size(Canvas.box(side, side)).at(Point(x: side / 2, y: side / 2))
        if let name = world.name {
            look.set(name, .text, Points.film, Paper.ink).at(Point(x: side / 2, y: side + 32))
        }
    }

    @ElementBuilder private func product(_ asks: Double) -> some Element {
        let middle = Self.app.side / 2
        drawn(Self.app)
        Bubble(look: look, text: "Show the weather here", mine: true).scale(Scale(clamping: 4.0 / 3))
            .offset(clock.rises(asks)).opacity(clock.seen(asks)).at(Point(x: middle, y: middle - 184))
        Ground(size: Canvas.box(120, 120)) {
            RoundedRectangle(cornerRadius: 60).size(Canvas.box(120, 120)).fill(Paper.ground).at(Point(x: 60, y: 60))
            RainMark().at(Point(x: 60, y: 60))
        }
        .scale(Settling.grows(asks + 1.45, on: clock)).at(Point(x: middle, y: middle))
    }

    /// A message between Turgai and a world, one way or the other.
    private func passes(_ world: World, _ isIncoming: Bool, _ time: Double, _ color: Color) -> some Element {
        func by(_ time: Double, _ share: Double) -> Point {
            let there = place(world, time)
            return Point(x: 960 + (there.x - 960) * share, y: 590 + (there.y - 590) * share)
        }
        let (start, end) = isIncoming ? (0.76, 0.2) : (0.2, 0.76)
        return Circle().size(Canvas.box(24, 24)).fill(color).opacity(clock.seen(time, time + 0.45, over: 0.1))
            .at(Track(by(time, start)).hold(until: clock.at(time)).slowInOut(to: by(time + 0.6, end), over: .seconds(0.6)))
    }
}

/// The concept's screens, with the same three on each: the phone they land on, then the others.
private struct Screens: Element {
    let look: Look
    let clock: Typeface
    let photos: Photos

    var body: some Element {
        let next = Landing.others
        let middle = Point(x: ConceptPhone.place.x + Landing.alone, y: ConceptPhone.place.y)
        let phone = Scale(clamping: ConceptPhone.scale)
        // The phone's there as the four get to it; the others come out of it, each to its place.
        let forms: Track<Scale> = .steps(on: .concept, Scale(clamping: ConceptPhone.scale * 0.3), [(Landing.goes, phone, 0.7)])
        Ground(size: Canvas.size) {
            Tablet(look: look, clock: clock, photos: photos, from: Clock.concept.local(next + 0.6)).named("concept-tablet")
                .scale(leaves(Scale(clamping: 0.2), Scale(clamping: 0.66), next)).opacity(Clock.concept.seen(next, over: 0.15)).at(leaves(middle, Point(x: 496, y: 709), next))
            HomeScreen(look: look, from: Clock.concept.local(Landing.small + 0.5)).named("concept-home")
                .scale(leaves(Scale(clamping: 0.3), Scale(clamping: 1), Landing.small)).opacity(Clock.concept.seen(Landing.small, over: 0.15))
                .at(leaves(ConceptPhone.place, Point(x: 1111, y: 817), Landing.small))
            ConceptPhone(
                look: look, photos: photos, lands: nil, stays: Clock.concept.local(Landing.lands + 0.5), carried: Being.same)
                .named("concept-phone")
                .scale(forms).opacity(Clock.concept.seen(Landing.goes, over: 0.05))
                .at(Track(middle).hold(until: Clock.concept.at(next - 0.1)).slowInOut(to: ConceptPhone.place, over: .seconds(0.9)))
        }
    }

    private func leaves<Value>(_ from: Value, _ to: Value, _ time: Double) -> Track<Value> {
        Track(from).hold(until: Clock.concept.at(time)).slowOut(to: to, over: .seconds(0.9))
    }
}
