import BlinkCoreText
import BlinkWeb
import Foundation

/// What an object is, for the page on how Turgai works, told inside the home page's pattern: its parts are the objects.
/// Some say what they are; one circle comes nearer, with its state in it, which it changes when it's told something, and
/// keeps each change. It opens until we're in it, the weather, and it answers what it's asked; it closes, and the square beside it opens,
/// a coach, which is an agent: a model writes its answers, and can be another. Asked for something that isn't
/// there, it writes it: an object too, the next part of the pattern. It moves with the page's section of its name.
struct ObjectStory {
    let look: Look
    let form: WeatherStory.Form

    private var plan: Plan { form == .wide ? .wide : .phone }

    /// The parts in focus.
    var parts: Scene {
        scene {
            Worlds(look: look, plan: plan)
            Kinds(look: look, plan: plan)
            WeatherPart(look: look, plan: plan)
            Inside(look: look, plan: plan)
            AgentPart(look: look, plan: plan)
            WorkoutsPart(look: look, plan: plan)
            Together(look: look, plan: plan)
            Spaces(look: look, plan: plan)
            Outside(look: look, plan: plan)
        }
    }

    /// All the others, which the page has behind them, out of focus.
    var field: Scene {
        scene { Field(look: look, plan: plan) }
    }

    private func scene<Content: Element>(@ElementBuilder _ content: @escaping () -> Content) -> Scene {
        Scene(size: plan.size, length: .milliseconds(Moment.end), background: Color(sRGB: 0xffffff, alpha: 0)) {
            Ground(size: plan.size, content: content).font(look.font(24))
        }
    }

    /// The story on each screen in each theme.
    static func write(to folder: URL) throws {
        let font = URL(fileURLWithPath: "scripts/ConceptMotion/Geist/Geist-Latin.ttf")
        let typeface = try Typeface(name: "Geist", bytes: [UInt8](try Data(contentsOf: font)))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for form in WeatherStory.Form.allCases {
            for theme in Theme.all {
                let story = ObjectStory(look: Look(typeface: typeface, theme: theme), form: form)
                for (name, scene) in [("object", story.parts), ("field", story.field)] {
                    let drawing = SceneSVG(
                        Composition(scene, measure: .coreText), playing: .scrolling(ScrollSection("object"))
                    ).render()
                    // The page it's in has the typeface already.
                    try drawing.replacing(/@font-face\{[^}]*\}/, with: "")
                        .write(
                            to: folder.appending(path: "\(name)-\(form.rawValue)-\(theme.name).html"), atomically: true,
                            encoding: .utf8)
                }
            }
        }
    }
}

/// When things happen, in thousandths of a screen scrolled.
private enum Moment {
    static let kinds = 1350
    static let kindsGo = 2780
    static let circleLights = 2800
    static let comesNearer = 2950
    static let toldFirst = 3500
    static let savedShows = 4450
    static let toldAgain = 4800
    static let crashes = 5500
    static let isBack = 6250
    static let weatherOpens = 7200
    static let weatherAsked = 7740
    static let weatherCloses = 8540
    static let agentLights = 8840
    static let agentOpens = 8940
    static let agentAsked = 9480
    static let changesModel = 10060
    static let askedAgain = 10520
    static let agentWrites = 11090
    static let marked = 12140
    static let mended = 12590
    static let agentCloses = 13040
    static let workoutsLight = 13340
    static let workoutsOpen = 13460
    static let workoutsClose = 14400
    static let rains = 15200
    static let tells = 15300
    static let gym = 15760
    static let backInPattern = 16700
    static let spacesPart = 17300
    static let wantsOut = 18200
    static let mayIt = 18500
    static let itMay = 19050
    static let goesOut = 19250
    static let comesIn = 19650
    static let zoomsOut = 20600
    static let end = 23300
    static let zooming = 650
    /// How long a part takes to open or close, and when after it was asked it answers.
    static let opening = 400
    static let closing = 320
    static let answers = 260
    /// How long after it's told something it has changed.
    static let changes = 260
}

private func moment(_ time: Int) -> Cue { Cue("at \(time)", at: .milliseconds(time)) }

private func size(_ width: Double, _ height: Double) -> Size {
    Size(width: Distance(clamping: width), height: Distance(clamping: height))
}

private func shown(from start: Int, to end: Int? = nil) -> Track<Opacity> {
    let come = Track<Opacity>(0).hold(until: moment(start)).linear(to: 1, over: .milliseconds(90))
    guard let end else { return come }
    return come.hold(until: moment(end)).linear(to: 0, over: .milliseconds(70))
}

/// Where the pattern is on a screen, how its parts open there, and where what's in them is.
private struct Plan {
    let size: Size
    /// Where a part is before it opens.
    let focus: Point
    /// How much bigger the pattern is than on the home page, and how much bigger as a part opens.
    let far, nearer, near: Double
    /// The circle as its state is shown, whole, and how big what it's told, its state and its small words are.
    let ring: (middle: Point, side: Double)
    let told, state, small: Double
    /// The circle and the square, open: bigger than the screen, but for the edge at the words' side.
    let circle, square: (middle: Point, size: Size)
    let sky, value: (at: Point, size: Double)
    let name, about, model: (at: Point, size: Double)
    /// Where what it's asked is, and its answer under it, and how big their words are.
    let question, answer: Point
    let words: Double
    /// Where the code it writes starts, how big it is, and how far its lines are apart; what it was asked, and what the
    /// check says of it.
    let code: (at: Point, size: Double, step: Double)
    let ordered, verdict: Point
    /// The quarter, open: where its corner is, and how far its curve is from it; then what's in it.
    let quarter: (corner: Point, radius: Double)
    let runner, next, title: (at: Point, size: Double)
    /// The three side by side, each this big, with this much between their middles; how big what's in them is.
    let three: (middle: Point, step: Double, side: Double, words: Double)
    /// The pattern as spaces: from a part to the next, how far spaces are apart, how big their words are,
    /// and which columns of them there are: none behind the page's words.
    let spaces: (step: Double, gap: Double, words: Double, columns: ClosedRange<Int>)
    /// How small Turgai is among the other worlds, and those: how many of the screen's points one of theirs is.
    let outside: (turgai: Double, unit: Double)
    /// How many parts there are around the weather.
    let columns, rows: ClosedRange<Int>

    /// Between a part and the next, and how wide one is.
    static let cell = 80.0
    static let part = 22.0

    static var wide: Plan {
        Plan(
            size: Size(width: 1440, height: 900), focus: Point(x: 1010, y: 450), far: 1.6, nearer: 2.4, near: 3.4,
            ring: (Point(x: 1035, y: 460), 560), told: 32, state: 180, small: 24,
            circle: (Point(x: 1640, y: 450), Size(width: 2000, height: 2000)),
            square: (Point(x: 1260, y: 450), Size(width: 1200, height: 1200)),
            sky: (Point(x: 1080, y: 210), 170), value: (Point(x: 1095, y: 420), 260),
            name: (Point(x: 734, y: 200), 120), about: (Point(x: 740, y: 296), 34), model: (Point(x: 740, y: 402), 92),
            question: Point(x: 1068, y: 640), answer: Point(x: 1008, y: 742), words: 32,
            code: (Point(x: 740, y: 262), 32, 54),
            ordered: Point(x: 970, y: 150), verdict: Point(x: 1030, y: 740), quarter: (Point(x: 660, y: -60), 1010),
            runner: (Point(x: 806, y: 190), 130), next: (Point(x: 736, y: 390), 210),
            title: (Point(x: 744, y: 540), 34),
            three: (Point(x: 965, y: 450), 220, 176, 50), spaces: (100, 130, 24, 0...1), outside: (0.23, 1),
            columns: -8...7, rows: -4...4)
    }
    static var phone: Plan {
        Plan(
            size: Size(width: 390, height: 844), focus: Point(x: 195, y: 250), far: 1.1, nearer: 1.6, near: 2.2,
            ring: (Point(x: 195, y: 262), 330), told: 18, state: 104, small: 14,
            circle: (Point(x: 195, y: -80), Size(width: 1040, height: 1040)),
            square: (Point(x: 195, y: -120), Size(width: 1100, height: 1100)),
            sky: (Point(x: 122, y: 132), 82), value: (Point(x: 248, y: 132), 112),
            name: (Point(x: 24, y: 92), 52), about: (Point(x: 26, y: 136), 18), model: (Point(x: 26, y: 190), 46),
            question: Point(x: 208, y: 276), answer: Point(x: 182, y: 336), words: 18,
            code: (Point(x: 26, y: 112), 17, 27),
            ordered: Point(x: 158, y: 60), verdict: Point(x: 195, y: 364), quarter: (Point(x: -30, y: -50), 500),
            runner: (Point(x: 60, y: 92), 66), next: (Point(x: 24, y: 190), 100), title: (Point(x: 28, y: 262), 18),
            three: (Point(x: 195, y: 236), 122, 100, 28), spaces: (52, 70, 14, -1...1), outside: (0.23, 0.46),
            columns: -5...7, rows: -4...7)
    }
}

/// The pattern around them: nearer as a part opens, and back as it closes, when it moves on by one part.
private struct Field: Element {
    let look: Look
    let plan: Plan

    var body: some Element {
        let faint =
            look.theme.name == "dark" ? Color(sRGB: 0xffffff, alpha: 0.1) : Color(sRGB: 0x182c3b, alpha: 0.1)
        let all = PartsPattern.rows
        let side = Plan.cell * 24
        let (far, near) = (Scale(clamping: plan.far), Scale(clamping: plan.near))
        Ground(size: plan.size) {
            Ground(size: size(side, side)) {
                for row in plan.rows {
                    for column in plan.columns where !(row == 0 && column == 0) {
                        Path(all[(row + 14) % 6][(column + 12) % 6].path, in: Size(width: 26, height: 26)).fill(faint)
                            .at(Point(x: side / 2 + Plan.cell * Double(column), y: side / 2 + Plan.cell * Double(row)))
                    }
                }
            }
            .scale(
                Track(far).hold(until: moment(Moment.comesNearer))
                    .slowInOut(to: Scale(clamping: plan.nearer), over: .milliseconds(Moment.opening))
                    .hold(until: moment(Moment.weatherOpens)).slowInOut(to: near, over: .milliseconds(Moment.opening))
                    .hold(until: moment(Moment.weatherCloses)).slowInOut(to: far, over: .milliseconds(Moment.closing))
                    .hold(until: moment(Moment.agentOpens)).slowInOut(to: near, over: .milliseconds(Moment.opening))
                    .hold(until: moment(Moment.agentCloses)).slowInOut(to: far, over: .milliseconds(Moment.closing))
                    .hold(until: moment(Moment.workoutsOpen)).slowInOut(to: near, over: .milliseconds(Moment.opening))
                    .hold(until: moment(Moment.workoutsClose))
                    .slowInOut(to: Scale(clamping: plan.three.step / Plan.cell), over: .milliseconds(Moment.opening))
                    .hold(until: moment(Moment.backInPattern))
                    .slowInOut(to: Scale(clamping: plan.spaces.step / Plan.cell), over: .milliseconds(Moment.opening))
            )
            .opacity(
                Track(1).hold(until: moment(Moment.backInPattern + Moment.opening))
                    .linear(to: 0, over: .milliseconds(100))
            )
            .at(
                Track(plan.focus).hold(until: moment(Moment.weatherCloses))
                    .slowInOut(to: plan.besides(1, plan.far), over: .milliseconds(Moment.closing))
                    .hold(until: moment(Moment.agentOpens))
                    .slowInOut(to: plan.besides(1, plan.near), over: .milliseconds(Moment.opening))
                    .hold(until: moment(Moment.agentCloses))
                    .slowInOut(to: plan.besides(2, plan.far), over: .milliseconds(Moment.closing))
                    .hold(until: moment(Moment.workoutsOpen))
                    .slowInOut(to: plan.besides(2, plan.near), over: .milliseconds(Moment.opening))
                    .hold(until: moment(Moment.workoutsClose))
                    .slowInOut(to: plan.third(0), over: .milliseconds(Moment.opening))
                    .hold(until: moment(Moment.backInPattern))
                    .slowInOut(to: plan.inSpace(0), over: .milliseconds(Moment.opening)))
        }
    }
}

/// Some of the parts, and what each is: all of them are objects.
private struct Kinds: Element {
    let look: Look
    let plan: Plan

    private struct Kind {
        let name: String
        /// Where it is in the pattern, from the part in the middle.
        let column, row: Int
        let shape: PartsPattern.Shape
        let color: Color
    }

    var body: some Element {
        let ink = look.theme.name == "dark" ? Color(sRGB: 0xf8f7f2) : Color(sRGB: 0x182c3b)
        let kinds = [
            Kind(name: "Agent", column: 1, row: 0, shape: .square, color: ink),
            Kind(name: "Space", column: 0, row: -1, shape: .bar, color: Color(sRGB: 0x3155e7)),
            Kind(name: "Conversation", column: -1, row: 0, shape: .half, color: Color(sRGB: 0xff5345)),
            Kind(name: "Person", column: 1, row: -2, shape: .circle, color: Color(sRGB: 0xffd340)),
            Kind(name: "Shopping list", column: 1, row: 1, shape: .quarter, color: Color(sRGB: 0x3155e7)),
        ]
        let side = 26 * plan.far
        let step = Plan.cell * plan.far
        Ground(size: plan.size) {
            for (place, kind) in kinds.enumerated() {
                let middle = Point(
                    x: plan.focus.x + step * Double(kind.column), y: plan.focus.y + step * Double(kind.row))
                Ground(size: plan.size) {
                    Path(kind.shape.path, in: Size(width: 26, height: 26)).fill(kind.color).size(size(side, side))
                        .at(middle)
                    look.text(kind.name, Distance(clamping: plan.small * 0.8), .bold, ink)
                        .at(Point(x: middle.x, y: middle.y + step * 0.32))
                }
                .opacity(shown(from: Moment.kinds + place * 130, to: Moment.kindsGo)).at(plan.middle)
            }
        }
    }
}

/// The circle's state, which only it changes: what it's told stops at its edge. Under it is every change it has saved.
private struct Inside: Element {
    let look: Look
    let plan: Plan

    private static let states = ["12°", "9°", "6°"]

    var body: some Element {
        let first = Moment.toldFirst + Moment.changes
        let second = Moment.toldAgain + Moment.changes
        let last = Self.states.count - 1
        Ground(size: plan.size) {
            words("State", at: -0.32, from: Moment.comesNearer + 310, to: Moment.crashes)
            state(0, from: Moment.comesNearer + 310, to: first)
            state(1, from: first + 40, to: second)
            state(2, from: second + 40, to: Moment.crashes)
            words("Saved", at: 0.2, from: Moment.savedShows, to: Moment.crashes)
            saved(0, from: Moment.savedShows + 60, to: Moment.crashes)
            saved(1, from: Moment.savedShows + 130, to: Moment.crashes)
            saved(2, from: second + 100, to: Moment.crashes)
            look.text("Crashed", Distance(clamping: plan.state * 0.42), .bold, .white)
                .opacity(shown(from: Moment.crashes + 75, to: Moment.isBack)).at(place(-0.08))
            // What's saved stays through it.
            words("Saved", at: 0.2, from: Moment.crashes, to: Moment.isBack, color: .white)
            for index in Self.states.indices { saved(index, from: Moment.crashes, to: Moment.isBack, color: .white) }
            words("Saved", at: 0.2, from: Moment.isBack, to: Moment.weatherOpens)
            // Back, it goes through what's saved, and is as it was.
            words("State", at: -0.32, from: Moment.isBack, to: Moment.weatherOpens)
            for index in Self.states.indices {
                let turn = Moment.isBack + 80 + index * 130
                saved(index, from: Moment.isBack, to: Moment.weatherOpens)
                saved(index, from: turn, to: turn + 130)
                state(index, from: turn, to: index == last ? Moment.weatherOpens : turn + 100)
            }
            told("It’s 9° now", at: Moment.toldFirst)
            told("It’s 6° now", at: Moment.toldAgain)
        }
    }

    /// So far under its middle, in as many of its width.
    private func place(_ down: Double, aside: Double = 0) -> Point {
        Point(x: plan.ring.middle.x + aside, y: plan.ring.middle.y + plan.ring.side * down)
    }

    private func words(
        _ words: String, at down: Double, from start: Int, to end: Int, color: Color = Theme.onYellow
    ) -> some Element {
        look.text(words, Distance(clamping: plan.small), .regular, color)
            .opacity(shown(from: start, to: end)).at(place(down))
    }

    private func state(_ index: Int, from start: Int, to end: Int) -> some Element {
        look.text(Self.states[index], Distance(clamping: plan.state), .bold, Theme.onYellow)
            .opacity(shown(from: start, to: end)).at(place(-0.08))
    }

    private func saved(_ index: Int, from start: Int, to end: Int, color: Color = Theme.onYellow) -> some Element {
        let all = size(plan.small * 3.6, plan.small * 1.9)
        let middle = Point(x: plan.small * 1.8, y: plan.small * 0.95)
        return Ground(size: all) {
            Rectangle().size(all).fill(Theme.onYellow).opacity(color == .white ? 0.34 : 0.14).at(middle)
            look.text(Self.states[index], Distance(clamping: plan.small), .bold, color).at(middle)
        }
        .opacity(shown(from: start, to: end))
        .at(place(0.3, aside: plan.small * 4 * Double(index - 1)))
    }

    /// It comes from above, as far as the edge.
    private func told(_ words: String, at time: Int) -> some Element {
        let isDark = look.theme.name == "dark"
        let edge = place(-0.5)
        return Strip(
            look: look, words: words, type: plan.told, width: 8, color: isDark ? .white : Color(sRGB: 0x182c3b),
            ink: isDark ? Color(sRGB: 0x182c3b) : .white
        )
        .opacity(shown(from: time, to: time + Moment.changes + 120))
        .at(
            Track(Point(x: edge.x, y: -plan.told * 2)).hold(until: moment(time))
                .slowOut(to: edge, over: .milliseconds(220)))
    }
}

/// The weather: what it knows is in it.
private struct WeatherPart: Element {
    let look: Look
    let plan: Plan

    var body: some Element {
        let small = size(Plan.part * plan.far, Plan.part * plan.far)
        let changes = Moment.weatherAsked + 180
        Ground(size: plan.size) {
            Circle()
                .size(
                    Track(small).hold(until: moment(Moment.comesNearer))
                        .slowInOut(to: size(plan.ring.side, plan.ring.side), over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.weatherOpens))
                        .slowInOut(to: plan.circle.size, over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.weatherCloses))
                        .slowInOut(to: small, over: .milliseconds(Moment.closing))
                        .hold(until: moment(Moment.workoutsClose))
                        .slowInOut(to: size(plan.three.side, plan.three.side), over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.backInPattern))
                        .slowInOut(
                            to: size(
                                Plan.part * plan.spaces.step / Plan.cell, Plan.part * plan.spaces.step / Plan.cell),
                            over: .milliseconds(Moment.opening)
                        ).hold(until: moment(Moment.zoomsOut)).slowInOut(
                            to: size(
                                Plan.part * plan.spaces.step / Plan.cell * plan.outside.turgai,
                                Plan.part * plan.spaces.step / Plan.cell * plan.outside.turgai),
                            over: .milliseconds(Moment.zooming))
                )
                .fill(
                    Track(Color(sRGB: 0xffd340)).hold(until: moment(Moment.crashes))
                        .linear(to: Color(sRGB: 0xff5345), over: .milliseconds(40))
                        .hold(until: moment(Moment.isBack)).slowOut(to: Color(sRGB: 0xffd340), over: .milliseconds(140))
                )
                .opacity(shown(from: Moment.circleLights))
                .at(
                    Track(plan.focus).hold(until: moment(Moment.comesNearer))
                        .slowInOut(to: plan.ring.middle, over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.weatherOpens))
                        .slowInOut(to: plan.circle.middle, over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.weatherCloses))
                        .slowInOut(to: plan.besides(1, plan.far), over: .milliseconds(Moment.closing))
                        .hold(until: moment(Moment.agentCloses))
                        .slowInOut(to: plan.besides(2, plan.far), over: .milliseconds(Moment.closing))
                        .hold(until: moment(Moment.workoutsClose))
                        .slowInOut(to: plan.third(0), over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.backInPattern))
                        .slowInOut(to: plan.inSpace(0), over: .milliseconds(Moment.opening)).hold(
                            until: moment(Moment.zoomsOut)
                        ).slowInOut(to: plan.zoomedOut(plan.inSpace(0)), over: .milliseconds(Moment.zooming)))
            knows(Icon.sun, "6°").opacity(shown(from: Moment.weatherOpens + 310, to: changes)).at(plan.middle)
            knows(Icon.fog, "3°").opacity(shown(from: changes + 50, to: Moment.weatherCloses)).at(plan.middle)
            Exchange(
                look: look, plan: plan, asked: Moment.weatherAsked, until: Moment.weatherCloses,
                question: "What’s it like now?", answer: "3° and fog", on: Theme.onYellow, color: Theme.onYellow,
                ink: .white)
        }
    }

    private func knows(_ icon: String, _ value: String) -> some Element {
        Ground(size: plan.size) {
            Icon(path: icon, color: Theme.onYellow, side: Distance(clamping: plan.sky.size)).at(plan.sky.at)
            look.text(value, Distance(clamping: plan.value.size), .bold, Theme.onYellow).at(plan.value.at)
        }
    }
}

extension Plan {
    /// Where a part is that's so many before the one in the middle, this much bigger than on the home page.
    fileprivate func besides(_ parts: Double, _ scale: Double) -> Point {
        Point(x: focus.x - Plan.cell * scale * parts, y: focus.y)
    }
    /// Where the first, the second and the third are, side by side.
    fileprivate func third(_ index: Int) -> Point {
        Point(x: three.middle.x + three.step * Double(index - 1), y: three.middle.y)
    }
    /// Where each of the three is in its space, back in the pattern.
    fileprivate func inSpace(_ index: Int) -> Point {
        Point(x: three.middle.x + spaces.step * Double(index - 1), y: three.middle.y)
    }
    /// Where what's at `place` is once Turgai is small, among the others.
    fileprivate func zoomedOut(_ place: Point) -> Point {
        Point(
            x: three.middle.x + (place.x - three.middle.x) * outside.turgai,
            y: three.middle.y + (place.y - three.middle.y) * outside.turgai)
    }
    fileprivate var middle: Point { Point(x: size.width.points / 2, y: size.height.points / 2) }
}

/// An agent: what it's called, what it knows, and the model that writes its answers.
private struct AgentPart: Element {
    let look: Look
    let plan: Plan

    private struct Model {
        let name: String
        let color, ink: Color
    }

    private static var first: Model { Model(name: "Claude", color: Color(sRGB: 0xff5345), ink: Theme.onYellow) }
    private static var second: Model { Model(name: "Qwen", color: Color(sRGB: 0x3155e7), ink: .white) }

    var body: some Element {
        let isDark = look.theme.name == "dark"
        let ink = isDark ? Color(sRGB: 0x182c3b) : Color.white
        Ground(size: plan.size) {
            Rectangle()
                .size(
                    Track(size(20 * plan.far, 20 * plan.far)).hold(until: moment(Moment.agentOpens))
                        .slowInOut(to: plan.square.size, over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.agentCloses))
                        .slowInOut(to: size(20 * plan.far, 20 * plan.far), over: .milliseconds(Moment.closing))
                        .hold(until: moment(Moment.workoutsClose))
                        .slowInOut(
                            to: size(plan.three.side * 0.9, plan.three.side * 0.9), over: .milliseconds(Moment.opening)
                        )
                        .hold(until: moment(Moment.backInPattern))
                        .slowInOut(
                            to: size(20 * plan.spaces.step / Plan.cell, 20 * plan.spaces.step / Plan.cell),
                            over: .milliseconds(Moment.opening)
                        ).hold(until: moment(Moment.zoomsOut)).slowInOut(
                            to: size(
                                20 * plan.spaces.step / Plan.cell * plan.outside.turgai,
                                20 * plan.spaces.step / Plan.cell * plan.outside.turgai),
                            over: .milliseconds(Moment.zooming))
                )
                .fill(Color(sRGB: isDark ? 0xf8f7f2 : 0x182c3b))
                .opacity(shown(from: Moment.agentLights))
                .at(
                    Track(plan.focus).hold(until: moment(Moment.agentOpens))
                        .slowInOut(to: plan.square.middle, over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.agentCloses))
                        .slowInOut(to: plan.besides(1, plan.far), over: .milliseconds(Moment.closing))
                        .hold(until: moment(Moment.workoutsClose))
                        .slowInOut(to: plan.third(1), over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.backInPattern))
                        .slowInOut(to: plan.inSpace(1), over: .milliseconds(Moment.opening)).hold(
                            until: moment(Moment.zoomsOut)
                        ).slowInOut(to: plan.zoomedOut(plan.inSpace(1)), over: .milliseconds(Moment.zooming)))
            knows(ink).opacity(shown(from: Moment.agentOpens + 310, to: Moment.agentWrites)).at(plan.middle)
            Exchange(
                look: look, plan: plan, asked: Moment.agentAsked, until: Moment.changesModel + 60,
                question: "Plan my week", answer: "Run Tue and Sat, gym Thu", on: ink, color: Self.first.color,
                ink: Self.first.ink)
            Exchange(
                look: look, plan: plan, asked: Moment.askedAgain, until: Moment.agentWrites,
                question: "I’m away on Thursday",
                answer: "Then gym on Friday", on: ink, color: Self.second.color, ink: Self.second.ink)
            Writing(look: look, plan: plan, on: ink).at(plan.middle)
        }
    }

    private func knows(_ ink: Color) -> some Element {
        let height = plan.model.size
        let slot = Point(x: plan.model.at.x + height * 2, y: plan.model.at.y)
        let away = Point(x: plan.size.width.points + height * 8, y: slot.y)
        return Ground(size: plan.size) {
            look.text("Coach", Distance(clamping: plan.name.size), .bold, ink).at(plan.name.at, anchor: .leading)
            look.text("Two runs and one gym day a week", Distance(clamping: plan.about.size), .regular, ink)
                .at(plan.about.at, anchor: .leading)
            RoundedRectangle(cornerRadius: Distance(clamping: height / 2)).size(size(height * 4, height)).fill(ink)
                .opacity(0.16).at(slot)
            pill(Self.first)
                .at(
                    Track(slot).hold(until: moment(Moment.changesModel + 120))
                        .slowInOut(to: away, over: .milliseconds(180)))
            pill(Self.second)
                .at(
                    Track(away).hold(until: moment(Moment.changesModel + 250))
                        .slowInOut(to: slot, over: .milliseconds(180)))
        }
    }

    private func pill(_ model: Model) -> some Element {
        let height = plan.model.size
        let inner = size(height * 3.84, height * 0.84)
        let middle = Point(x: height * 1.92, y: height * 0.42)
        return Ground(size: inner) {
            RoundedRectangle(cornerRadius: Distance(clamping: height * 0.42)).size(inner).fill(model.color).at(middle)
            look.text(model.name, Distance(clamping: height * 0.42), .bold, model.ink).at(middle)
        }
    }
}

/// What it's asked, and its answer under it, as in a conversation.
private struct Exchange: Element {
    let look: Look
    let plan: Plan
    let asked: Int
    /// When both go.
    let until: Int
    let question, answer: String
    /// What's readable on the part, for the question; then the answer's own colours.
    let on: Color
    let color, ink: Color

    var body: some Element {
        Ground(size: plan.size) {
            Ground(size: plan.size) {
                Strip(look: look, words: question, type: plan.words, color: on, ink: on, opacity: 0.14).at(
                    rises(to: plan.question, at: asked))
            }
            .opacity(shown(from: asked, to: until)).at(plan.middle)
            Ground(size: plan.size) {
                Strip(look: look, words: answer, type: plan.words, color: color, ink: ink).at(
                    rises(to: plan.answer, at: asked + Moment.answers))
            }
            .opacity(shown(from: asked + Moment.answers, to: until)).at(plan.middle)
        }
    }

    private func rises(to place: Point, at time: Int) -> Track<Point> {
        Track(Point(x: place.x, y: place.y + plan.words)).hold(until: moment(time))
            .slowOut(to: place, over: .milliseconds(150))
    }
}

/// Words on a strip, a bit askew, as in the app's conversations.
private struct Strip: Element {
    let look: Look
    let words: String
    /// How big its words are, and how wide it is, in as many of them.
    let type: Double
    var width: Double = 14.4
    let color, ink: Color
    var opacity: Opacity = 1

    var body: some Element {
        let all = size(type * width, type * 2.3)
        let middle = Point(x: type * width / 2, y: type * 1.15)
        Ground(size: all) {
            Rectangle().size(all).fill(color).opacity(opacity).rotation(.degrees(-1)).at(middle)
            look.text(words, Distance(clamping: type), .bold, ink).at(middle)
        }
    }
}

/// An object it writes when it's asked for one: Turgai checks its code, and says which line is wrong and why.
private struct Writing: Element {
    let look: Look
    let plan: Plan
    let on: Color

    private struct CodeLine {
        let indent: Double
        let words: String
    }

    /// Workouts, as Turgai's own check passes it.
    private static var lines: [CodeLine] {
        [
            CodeLine(indent: 0, words: "actor Workouts {"),
            CodeLine(indent: 1, words: "var days = [\"Run\", \"Gym\", \"Run\"]"),
            CodeLine(indent: 1, words: "var done = 0"), CodeLine(indent: 1, words: "func next() -> String {"),
            CodeLine(indent: 2, words: "days[done % 3]"), CodeLine(indent: 1, words: "}"),
            CodeLine(indent: 1, words: "func finish() { done += 1 }"), CodeLine(indent: 0, words: "}"),
        ]
    }
    /// The line it got wrong first, and what the check said of it.
    private static let wrong = 4
    private static let wrongWords = "days[done % 3].name"
    private static let problem = "Value of type 'String' has no member 'name'"

    var body: some Element {
        let red = Color(sRGB: 0xff5345)
        Ground(size: plan.size) {
            Strip(look: look, words: "Show my next workout", type: plan.words, color: on, ink: on, opacity: 0.14)
                .opacity(shown(from: Moment.agentWrites + 120, to: Moment.agentCloses)).at(plan.ordered)
            Rectangle().size(size(plan.code.size * 18, plan.code.step)).fill(red)
                .opacity(shown(from: Moment.marked, to: Moment.mended))
                .at(Point(x: plan.code.at.x + plan.code.size * 10.4, y: height(of: Self.wrong)))
            for (place, line) in Self.lines.enumerated() where place != Self.wrong {
                code(line, at: place, color: on)
                    .opacity(shown(from: Moment.agentWrites + 280 + place * 80, to: Moment.agentCloses))
                    .at(plan.middle)
            }
            code(CodeLine(indent: 2, words: Self.wrongWords), at: Self.wrong, color: on)
                .opacity(shown(from: Moment.agentWrites + 280 + Self.wrong * 80, to: Moment.marked)).at(plan.middle)
            code(CodeLine(indent: 2, words: Self.wrongWords), at: Self.wrong, color: Theme.onYellow)
                .opacity(shown(from: Moment.marked, to: Moment.mended)).at(plan.middle)
            code(Self.lines[Self.wrong], at: Self.wrong, color: on)
                .opacity(shown(from: Moment.mended + 40, to: Moment.agentCloses)).at(plan.middle)
            verdict(Self.problem, color: red, ink: Theme.onYellow)
                .opacity(shown(from: Moment.marked + 40, to: Moment.mended)).at(plan.verdict)
            verdict("Checked. It can run.", color: Color(sRGB: 0x3155e7), ink: .white)
                .opacity(shown(from: Moment.mended + 90, to: Moment.agentCloses)).at(plan.verdict)
        }
    }

    private func verdict(_ words: String, color: Color, ink: Color) -> some Element {
        Strip(look: look, words: words, type: plan.words * 0.75, width: 24.5, color: color, ink: ink)
    }

    private func height(of line: Int) -> Double { plan.code.at.y + plan.code.step * Double(line) }

    private func code(_ line: CodeLine, at place: Int, color: Color) -> some Element {
        Ground(size: plan.size) {
            look.text(line.words, Distance(clamping: plan.code.size), .regular, color)
                .at(
                    Point(x: plan.code.at.x + plan.code.size * 1.1 * line.indent, y: height(of: place)),
                    anchor: .leading)
        }
    }
}

/// The object it wrote: the part of the pattern after it, a quarter of a circle.
private struct WorkoutsPart: Element {
    let look: Look
    let plan: Plan

    var body: some Element {
        // The quarter is 22 of the 26 points it's drawn on.
        let small = 26 * plan.far
        let open = plan.quarter.radius * 26 / 22
        let half = plan.quarter.radius / 2
        let third = plan.three.side * 26 / 22
        let middle = Point(x: plan.quarter.corner.x + half, y: plan.quarter.corner.y + half)
        Ground(size: plan.size) {
            Path(PartsPattern.Shape.quarter.path, in: Size(width: 26, height: 26)).fill(Color(sRGB: 0x3155e7))
                .size(
                    Track(size(small, small)).hold(until: moment(Moment.workoutsOpen))
                        .slowInOut(to: size(open, open), over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.workoutsClose))
                        .slowInOut(to: size(third, third), over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.backInPattern))
                        .slowInOut(
                            to: size(26 * plan.spaces.step / Plan.cell, 26 * plan.spaces.step / Plan.cell),
                            over: .milliseconds(Moment.opening)
                        ).hold(until: moment(Moment.zoomsOut)).slowInOut(
                            to: size(
                                26 * plan.spaces.step / Plan.cell * plan.outside.turgai,
                                26 * plan.spaces.step / Plan.cell * plan.outside.turgai),
                            over: .milliseconds(Moment.zooming))
                )
                .opacity(shown(from: Moment.workoutsLight))
                .at(
                    Track(plan.focus).hold(until: moment(Moment.workoutsOpen))
                        .slowInOut(to: middle, over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.workoutsClose))
                        .slowInOut(to: plan.third(2), over: .milliseconds(Moment.opening))
                        .hold(until: moment(Moment.backInPattern))
                        .slowInOut(to: plan.inSpace(2), over: .milliseconds(Moment.opening)).hold(
                            until: moment(Moment.zoomsOut)
                        ).slowInOut(to: plan.zoomedOut(plan.inSpace(2)), over: .milliseconds(Moment.zooming)))
            Ground(size: plan.size) {
                Icon(path: Icon.runner, color: .white, side: Distance(clamping: plan.runner.size)).at(plan.runner.at)
                look.text("Run", Distance(clamping: plan.next.size), .bold, .white).at(plan.next.at, anchor: .leading)
                look.text("Your next workout", Distance(clamping: plan.title.size), .regular, .white)
                    .at(plan.title.at, anchor: .leading)
            }
            .opacity(shown(from: Moment.workoutsOpen + 310, to: Moment.workoutsClose)).at(plan.middle)
        }
    }
}

/// The three side by side: it starts to rain, the weather tells who follows it, and the next workout is another.
private struct Together: Element {
    let look: Look
    let plan: Plan

    var body: some Element {
        let isDark = look.theme.name == "dark"
        let ink = isDark ? Color(sRGB: 0xf8f7f2) : Color(sRGB: 0x182c3b)
        let come = Moment.workoutsClose + 320
        Ground(size: plan.size) {
            for (index, name) in ["Weather", "Coach", "Workouts"].enumerated() {
                look.text(name, Distance(clamping: plan.three.words * 0.5), .bold, ink)
                    .opacity(shown(from: come + index * 40, to: Moment.backInPattern)).at(place(index, down: 0.68))
            }
            weather(Icon.fog).opacity(shown(from: come, to: Moment.rains)).at(place(0))
            weather(Icon.rain).opacity(shown(from: Moment.rains + 40, to: Moment.backInPattern)).at(place(0))
            workout("Run").opacity(shown(from: come + 80, to: Moment.gym)).at(place(2, aside: -0.13, down: -0.2))
            workout("Gym").opacity(shown(from: Moment.gym + 40, to: Moment.backInPattern)).at(
                place(2, aside: -0.1, down: -0.2))
            Strip(
                look: look, words: "It’s raining", type: plan.three.words * 0.56, width: 7.6, color: ink,
                ink: isDark ? Color(sRGB: 0x182c3b) : .white
            )
            .opacity(shown(from: Moment.tells, to: Moment.gym + 60))
            .at(
                Track(place(0, down: -0.72)).hold(until: moment(Moment.tells + 120))
                    .slowInOut(to: place(2, down: -0.72), over: .milliseconds(300)))
        }
    }

    /// In one of them, so far from its middle, in as many of its width.
    private func place(_ index: Int, aside: Double = 0, down: Double = 0) -> Point {
        let middle = plan.third(index)
        return Point(x: middle.x + plan.three.side * aside, y: middle.y + plan.three.side * down)
    }

    private func weather(_ icon: String) -> some Element {
        Icon(path: icon, color: Theme.onYellow, side: Distance(clamping: plan.three.side * 0.5))
    }

    private func workout(_ name: String) -> some Element {
        look.text(name, Distance(clamping: plan.three.words), .bold, .white)
    }
}

/// The pattern again, as at first: its parts drift apart into spaces, with nothing between them.
private struct Worlds: Element {
    let look: Look
    let plan: Plan

    private var isDark: Bool { look.theme.name == "dark" }
    private var step: Double { plan.spaces.step }
    /// How wide a space's parts are: three of them.
    private var side: Double { step * 3 }

    var body: some Element {
        Ground(size: plan.size) {
            for row in -1...1 {
                for column in -1...1 { space(column, row) }
            }
        }
    }

    /// Its parts, where they are in the pattern, then as far from the others as spaces are.
    private func space(_ column: Int, _ row: Int) -> some Element {
        let faint = isDark ? Color(sRGB: 0xffffff, alpha: 0.12) : Color(sRGB: 0x182c3b, alpha: 0.12)
        // From outside it's plainer than the others.
        let plain = isDark ? Color(sRGB: 0xffffff, alpha: 0.75) : Color(sRGB: 0x182c3b, alpha: 0.7)
        let shade = Track(faint).hold(until: moment(Moment.zoomsOut)).linear(
            to: plain, over: .milliseconds(Moment.zooming))
        let part = size(26 * step / Plan.cell, 26 * step / Plan.cell)
        let isHome = column == 0 && row == 0
        let gap = plan.spaces.gap
        let close = Point(
            x: plan.three.middle.x + side * Double(column), y: plan.three.middle.y + side * Double(row))
        let apart = Point(x: close.x + gap * Double(column), y: close.y + gap * Double(row))
        let small = plan.zoomedOut(apart)
        return Ground(size: size(side, side)) {
            for across in 0...2 {
                for down in 0...2 where !(isHome && down == 1) {
                    let shape = PartsPattern.rows[(row * 3 + down + 13) % 6][(column * 3 + across + 12) % 6]
                    Path(shape.path, in: Size(width: 26, height: 26)).fill(shade).size(part)
                        .at(Point(x: step * (Double(across) + 0.5), y: step * (Double(down) + 0.5)))
                }
            }
        }
        .scale(
            Track(1).hold(until: moment(Moment.zoomsOut))
                .slowInOut(to: Scale(clamping: plan.outside.turgai), over: .milliseconds(Moment.zooming))
        )
        .opacity(
            shown(
                from: plan.spaces.columns.contains(column)
                    ? Moment.backInPattern + Moment.opening - 20 : Moment.zoomsOut + 250)
        )
        .at(
            Track(close).hold(until: moment(Moment.spacesPart)).slowInOut(to: apart, over: .milliseconds(400))
                .hold(until: moment(Moment.zoomsOut)).slowInOut(to: small, over: .milliseconds(Moment.zooming)))
    }
}

/// What one of the three wants outside stops at the border until someone says it may; only then does anything come in.
private struct Spaces: Element {
    let look: Look
    let plan: Plan

    private var isDark: Bool { look.theme.name == "dark" }
    private var ink: Color { isDark ? Color(sRGB: 0xf8f7f2) : Color(sRGB: 0x182c3b) }
    private var paper: Color { isDark ? Color(sRGB: 0x182c3b) : .white }
    private var step: Double { plan.spaces.step }
    /// How wide a space's parts are: three of them.
    private var side: Double { step * 3 }

    var body: some Element {
        Ground(size: plan.size) {
            names
            asking
        }
    }

    /// What the three are, under each.
    @ElementBuilder private var names: some Element {
        for (index, name) in ["Weather", "Coach", "Workouts"].enumerated() {
            let part = plan.inSpace(index)
            look.text(name, Distance(clamping: plan.spaces.words * 0.8), .bold, ink)
                .opacity(shown(from: Moment.spacesPart + 200, to: Moment.zoomsOut)).at(
                    Point(x: part.x, y: part.y + step * 0.34))
        }
    }

    /// Outside: beyond all the spaces, out of the picture.
    private var outside: Point {
        Point(x: plan.size.width.points + plan.spaces.words * 9, y: edge + plan.spaces.gap * 0.45)
    }

    private var asking: some Element {
        let words = plan.spaces.words
        let part = plan.inSpace(2)
        let inside = Point(x: part.x - step * 0.6, y: part.y + step * 0.78)
        let waiting = Point(x: plan.three.middle.x, y: edge - words * 1.5)
        let below = Point(x: waiting.x, y: outside.y)
        return Ground(size: plan.size) {
            line(-1)
            line(1)
            Strip(look: look, words: "Book the gym", type: words, width: 8.4, color: ink, ink: paper)
                .opacity(shown(from: Moment.wantsOut, to: Moment.goesOut + 370))
                .at(
                    Track(inside).hold(until: moment(Moment.wantsOut + 60))
                        .slowInOut(to: waiting, over: .milliseconds(200))
                        .hold(until: moment(Moment.goesOut)).linear(to: below, over: .milliseconds(150))
                        .linear(to: outside, over: .milliseconds(220)))
            choice("Once", chosen: false).opacity(shown(from: Moment.mayIt, to: Moment.goesOut - 60))
                .at(Point(x: waiting.x - words * 2.4, y: edge + words * 1.7))
            choice("Once", chosen: true).opacity(shown(from: Moment.itMay, to: Moment.goesOut - 60))
                .at(Point(x: waiting.x - words * 2.4, y: edge + words * 1.7))
            choice("Always", chosen: false).opacity(shown(from: Moment.mayIt, to: Moment.goesOut - 60))
                .at(Point(x: waiting.x + words * 2.4, y: edge + words * 1.7))
            Strip(
                look: look, words: "Booked for 18:00", type: words, width: 10, color: Color(sRGB: 0x3155e7), ink: .white
            )
            .opacity(shown(from: Moment.comesIn, to: Moment.zoomsOut))
            .at(
                Track(outside).hold(until: moment(Moment.comesIn + 60)).linear(to: below, over: .milliseconds(220))
                    .slowOut(to: waiting, over: .milliseconds(170)))
        }
    }

    /// Where the space ends, under its parts.
    private var edge: Double { plan.three.middle.y + side / 2 + plan.spaces.words * 0.4 }

    /// Half of its edge, which only shows as something comes to it: it opens in the middle once it may pass, and closes.
    private func line(_ direction: Double) -> some Element {
        let thick = max(1.5, plan.spaces.words * 0.09)
        let middle = plan.three.middle.x
        let half = side / 2
        let ajar = half - plan.spaces.words * 5.3
        let closed = Point(x: middle + direction * half / 2, y: edge)
        let open = Point(x: middle + direction * (half - ajar / 2), y: edge)
        return Rectangle()
            .size(
                Track(size(0, thick)).hold(until: moment(Moment.wantsOut + 160))
                    .slowOut(to: size(half, thick), over: .milliseconds(180))
                    .hold(until: moment(Moment.goesOut - 120)).slowInOut(
                        to: size(ajar, thick), over: .milliseconds(120)
                    )
                    .hold(until: moment(Moment.comesIn + 500)).slowInOut(
                        to: size(half, thick), over: .milliseconds(150))
            )
            .fill(ink)
            .opacity(shown(from: Moment.wantsOut + 160, to: Moment.zoomsOut))
            .at(
                Track(Point(x: middle, y: edge)).hold(until: moment(Moment.wantsOut + 160))
                    .slowOut(to: closed, over: .milliseconds(180))
                    .hold(until: moment(Moment.goesOut - 120)).slowInOut(to: open, over: .milliseconds(120))
                    .hold(until: moment(Moment.comesIn + 500)).slowInOut(to: closed, over: .milliseconds(150)))
    }

    private func choice(_ words: String, chosen: Bool) -> some Element {
        let type = plan.spaces.words
        let all = size(type * 4.4, type * 1.9)
        let middle = Point(x: type * 2.2, y: type * 0.95)
        return Ground(size: all) {
            RoundedRectangle(cornerRadius: Distance(clamping: type * 0.95)).size(all)
                .fill(chosen ? Color(sRGB: 0xffd340) : paper).at(middle)
            RoundedRectangle(cornerRadius: Distance(clamping: type * 0.95)).size(all)
                .stroke(chosen ? Color(sRGB: 0xffd340) : ink, width: .constant(Distance(clamping: type * 0.08)))
                .at(middle)
            look.text(words, Distance(clamping: type * 0.85), .bold, chosen ? Theme.onYellow : ink).at(middle)
        }
    }
}

/// Turgai from outside: a world among others, each with a pattern of its own. The nearer one is, the bigger it is and the
/// faster it goes by; between them go messages.
private struct Outside: Element {
    let look: Look
    let plan: Plan

    private enum Kind { case pluses, lines, diamonds, triangles, dots }

    private struct World {
        var name: String?
        let kind: Kind
        /// Where it is from Turgai halfway through, how wide it is, and how far it goes by.
        let x, y, side, goes: Double
        let strength: Opacity
    }

    private static var worlds: [World] {
        [
            World(name: nil, kind: .dots, x: 20, y: -345, side: 70, goes: 40, strength: 0.16),
            World(name: nil, kind: .triangles, x: 372, y: -40, side: 64, goes: 34, strength: 0.16),
            World(name: nil, kind: .pluses, x: 40, y: 330, side: 60, goes: 30, strength: 0.16),
            World(name: "Your website", kind: .lines, x: -262, y: -205, side: 124, goes: 120, strength: 0.3),
            World(name: "The gym", kind: .triangles, x: -250, y: 225, side: 104, goes: 80, strength: 0.3),
            World(name: "Telegram", kind: .diamonds, x: 262, y: 215, side: 132, goes: 170, strength: 0.3),
            World(name: "Your app", kind: .pluses, x: 250, y: -215, side: 160, goes: 250, strength: 0.3),
            World(name: nil, kind: .dots, x: 575, y: 330, side: 460, goes: 900, strength: 0.08),
        ]
    }

    private static let start = Moment.zoomsOut + 150

    var body: some Element {
        let isDark = look.theme.name == "dark"
        let ink = isDark ? Color(sRGB: 0xf8f7f2) : Color(sRGB: 0x182c3b)
        let words = plan.spaces.words * 0.8
        Ground(size: plan.size) {
            for world in Self.worlds { draw(world, words: words, ink: ink, isDark: isDark) }
            look.text("Turgai", Distance(clamping: words), .bold, ink)
                .opacity(shown(from: Moment.zoomsOut + Moment.zooming))
                .at(Point(x: plan.three.middle.x, y: plan.three.middle.y + reach + words * 1.5))
            message(5, true, at: 21450, Color(sRGB: 0xff5345))
            message(3, false, at: 21600, Color(sRGB: 0x3155e7))
            message(4, false, at: 21780, Color(sRGB: 0xffd340))
            message(6, true, at: 21920, Color(sRGB: 0x3155e7))
            message(5, false, at: 22100, Color(sRGB: 0xff5345))
            message(4, true, at: 22250, Color(sRGB: 0xffd340))
            message(3, true, at: 22450, Color(sRGB: 0x3155e7))
            message(6, false, at: 22580, Color(sRGB: 0xff5345))
        }
    }

    /// How far Turgai goes from its middle.
    private var reach: Double { (plan.spaces.step * 4.2 + plan.spaces.gap) * plan.outside.turgai }

    private func draw(_ world: World, words: Double, ink: Color, isDark: Bool) -> some Element {
        let side = world.side * plan.outside.unit
        let color =
            isDark ? Color(sRGB: 0xffffff, alpha: world.strength) : Color(sRGB: 0x182c3b, alpha: world.strength)
        return Ground(size: size(side, side)) {
            Path(Self.pattern(world.kind), in: Size(width: 100, height: 100)).fill(color).size(size(side, side))
                .at(Point(x: side / 2, y: side / 2))
            if let name = world.name {
                look.text(name, Distance(clamping: words), .bold, ink)
                    .at(Point(x: side / 2, y: side + words * 0.9))
            }
        }
        .opacity(shown(from: Self.start + 100))
        .at(
            Track(place(world, at: Self.start, zooming: true)).hold(until: moment(Self.start))
                .slowOut(
                    to: place(world, at: Moment.zoomsOut + Moment.zooming + 100),
                    over: .milliseconds(Moment.zooming - 50)
                )
                .linear(
                    to: place(world, at: Moment.end),
                    over: .milliseconds(Moment.end - Moment.zoomsOut - Moment.zooming - 100)))
    }

    /// Where a world is then: up the screen, as the page goes. Before Turgai is small it's farther out.
    private func place(_ world: World, at time: Int, zooming: Bool = false) -> Point {
        let first = Double(Moment.zoomsOut + Moment.zooming + 100)
        let part = max(0, (Double(time) - first) / (Double(Moment.end) - first))
        let out = zooming ? 2.6 : 1
        let unit = plan.outside.unit
        return Point(
            x: plan.three.middle.x + world.x * unit * out,
            y: plan.three.middle.y + (world.y * out + world.goes * (0.5 - part)) * unit)
    }

    /// A message between Turgai and one of the worlds, one way or the other.
    private func message(_ index: Int, _ isIncoming: Bool, at time: Int, _ color: Color) -> some Element {
        let side = max(7, 13 * plan.outside.unit)
        let world = Self.worlds[index]
        let lasts = 420
        func by(_ time: Int, _ share: Double) -> Point {
            let there = place(world, at: time)
            let middle = plan.three.middle
            return Point(x: middle.x + (there.x - middle.x) * share, y: middle.y + (there.y - middle.y) * share)
        }
        let (from, to) = isIncoming ? (0.74, 0.1) : (0.1, 0.74)
        return Circle().size(size(side, side)).fill(color)
            .opacity(shown(from: time, to: time + lasts - 60))
            .at(
                Track(by(time, from)).hold(until: moment(time))
                    .slowInOut(to: by(time + lasts, to), over: .milliseconds(lasts)))
    }

    /// Five by five of its kind, on a square of 100 points.
    private static func pattern(_ kind: Kind) -> String {
        var path = ""
        for row in 0..<5 {
            for column in 0..<5 {
                let (x, y) = (10 + column * 20, 10 + row * 20)
                switch kind {
                case .pluses: path += "M\(x - 5) \(y - 1)h10v2h-10zM\(x - 1) \(y - 5)h2v10h-2z"
                case .lines: if column < 5 - (row * 2) % 3 { path += "M\(x - 8) \(y - 2)h16v4h-16z" }
                case .diamonds: path += "M\(x) \(y - 5)l5 5l-5 5l-5 -5z"
                case .triangles: path += "M\(x) \(y - 5)l5 9h-10z"
                case .dots: path += "M\(x - 3) \(y)a3 3 0 1 0 6 0a3 3 0 1 0-6 0z"
                }
            }
        }
        return path
    }
}
