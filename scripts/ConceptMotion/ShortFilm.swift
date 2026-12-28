import BlinkCoreText
import BlinkVideo
import Foundation

/// What Turgai is, in a minute: one thing's asked for and made, two come to stand beside it, it rains and they see to the
/// rest, each on a machine of its own; then Turgai among all else there is, and the same three on every screen of the
/// concept. The three are the same cards all the way through, and the sky it starts in goes into one of them and comes back
/// out of it.
struct ShortFilm {
    /// What it's drawn with, the same as the longer film's.
    let film: Film

    /// On the longer film's beat, for the same song.
    enum Part {
        static func cue(_ beats: Int) -> Double { Film.Part.cue(beats) }
        static let headline = cue(4)
        static let objects = cue(15)
        static let ask = cue(28)
        static let others = cue(41)
        static let rain = cue(50)
        static let machines = cue(71)
        static let world = cue(80)
        static let concept = cue(95)
        static let end = cue(112)
        static let length = 60.0
    }

    var scene: Scene {
        let look = film.look
        return Scene(length: .seconds(Part.length), background: Paper.ground) {
            Ground(size: Canvas.size) {
                Backdrop()
                Asked(look: look)
                Screens(look: look, clock: film.clock, photos: film.photos)
                for thing in Thing.allCases { Tile(look: look, code: film.code, thing: thing).at(Canvas.middle) }
                Homes(look: look, bird: film.bird)
                Passing()
                Title(look: look, title: "You ask. The agent writes it.", from: Part.ask, to: Part.others)
                Title(look: look, title: "Each is an object of its own.", from: Part.others, to: Part.rain)
                Title(look: look, title: "They tell each other.", from: Part.rain, to: Part.machines)
                Title(look: look, title: "Each can be on a machine of its own.", from: Part.machines, to: Part.world)
                Title(look: look, title: "TurgaiOS", says: "A design concept", from: Part.concept, to: Part.end)
                Tale(
                    look: look, from: Part.objects, to: Part.ask, alive: Part.objects + 0.3,
                    times: [
                        (1.2, Part.objects + 0.2), (1.35, Part.objects + 0.6), (2.0, Part.objects + 3.0), (2.7, Part.ask + 0.4),
                    ]
                ) {
                    Title(
                        look: look, title: "Your agent is one.\nSo is a shopping list.", from: Part.objects, to: Part.ask,
                        at: Point(x: 96, y: 472))
                }
                Tale(
                    look: look, from: Part.world, to: Part.concept, alive: Part.world - 1,
                    times: [(20.4, Part.world + 0.2), (20.6, Part.world + 0.4), (23.2, Part.concept + 0.3)]
                ) {
                    Title(
                        look: look, title: "One world\namong many.", from: Part.world, to: Part.concept,
                        at: Point(x: 96, y: 472))
                }
                Opens(look: look, sky: film.sky)
                Closes(look: look, sky: film.sky)
            }
            .font(look.font(.text, Points.film))
        }
    }
}

private typealias Part = ShortFilm.Part

/// When the first thing's asked for, written, and used.
private enum Ask {
    static let types = Part.ask + 0.35
    static let sends = types + 0.8
    static let writes = sends + 0.3
    static let lives = writes + 1.3
    static let opens = lives + 0.7
    /// When two of its lines are done, as the app has it.
    static let done = opens + 2.1
}

/// When what the rain changes does.
private enum Shower {
    static let rains = Part.rain + 1.95
    static let tells = rains + 0.85
    static let gym = tells + 0.7
    static let asks = gym + 1.8
    static let packs = asks + 0.7
}

/// When the cards go to the concept's phone, and the other screens come.
private enum Landing {
    static let goes = Part.concept + 0.5
    static let lands = goes + 1.0
    static let others = Part.concept + 4.7
    /// How far from its own place the phone is while it's alone: in the middle.
    static let alone = Canvas.middle.x - ConceptPhone.place.x

    static func onScreen(_ thing: Thing) -> Point {
        let point = ConceptPhone.onScreen(BoardConcept.widget(thing).middle)
        return Point(x: point.x + alone, y: point.y)
    }
}

/// The few words over a scene.
private struct Title: Element {
    let look: Look
    let title: String
    var says: String?
    let from, to: Double
    var at = Point(x: 96, y: 72)

    var body: some Element {
        Ground(size: Canvas.size) {
            Lettering(
                look, Points.film, width: 1728,
                [.line(title, .headline, Paper.ink)] + (says.map { [.room(4), .line($0, .text, Paper.quiet)] } ?? [])
            )
            .at(at, anchor: .topLeading).offset(Motion.rises(from + 0.35)).opacity(Motion.seen(from + 0.35, to - 0.05))
        }
        .at(Canvas.middle)
    }
}

/// The name in its sky, which goes into the weather, one of the things in a product.
private struct Opens: Element {
    let look: Look
    let sky: VideoAsset

    var body: some Element {
        let goes = Part.headline
        let product = Point(x: 1514, y: 540)
        // Where the weather is in it.
        let weather = Point(x: product.x, y: product.y - 280 + 434)
        Ground(size: Canvas.size) {
            Ground(size: Canvas.size) {
                Rectangle().size(Canvas.size).fill(Paper.ground).at(Canvas.middle)
                Poster(
                    look: look, label: nil, first: "Turgai extends", marked: "your product.", stroke: Poster.product, says: nil,
                    from: goes + 0.6
                )
                .at(Canvas.middle)
                Product(from: goes - 0.75).at(product)
            }
            .opacity(Motion.until(Part.objects, over: 0.4)).at(Canvas.middle)
            Ground(size: Canvas.size) {
                Rectangle().fill(sky).size(Canvas.size).at(Canvas.middle)
                Name(look: look, from: 0.2).opacity(Motion.until(goes, over: 0.35)).at(Point(x: 960, y: 510))
            }
            .mask {
                RoundedRectangle(cornerRadius: Track<Distance>(0).hold(until: Motion.at(goes)).slowInOut(to: 52, over: .seconds(1.1)))
                    .size(Track(Canvas.size).hold(until: Motion.at(goes)).slowInOut(to: Canvas.box(104, 104), over: .seconds(1.1)))
                    .at(Track(Canvas.middle).hold(until: Motion.at(goes)).slowInOut(to: weather, over: .seconds(1.1)))
            }
            .opacity(Motion.until(goes + 1.1, over: 0.3)).at(Canvas.middle)
        }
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
        Run(from: Motion.at(Part.end)) {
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

/// The iPhone Duo with the app, as the longer film has them: its to-do list is asked for and used at this film's moments.
private struct Asked: Element {
    let look: Look

    /// The longer film's seconds the app is at.
    private var time: Track<Moment> {
        let made = Making(.todo)
        let times = [
            (made.types, Ask.types), (made.sends, Ask.sends), (made.writes, Ask.writes), (made.lives, Ask.lives),
            (made.opens, Ask.opens), (made.closes - 0.1, Ask.opens + 0.8 * (made.closes - 0.1 - made.opens)),
        ]
        return times.dropFirst().reduce(Track(Moment.seconds(times[0].0)).hold(until: Motion.at(times[0].1))) { track, next in
            track.linear(to: .seconds(next.0), over: .seconds(next.1 - track.length.seconds))
        }
    }

    var body: some Element {
        Ground(size: Canvas.size) {
            Duo(opens: 0) {
                Rectangle().size(Canvas.box(1, 1)).fill(Paper.clear).at(Point(x: 560, y: 394))
            } inner: {
                Stack(.layered) { AppWindow(look: look, isLive: true) }.currentTime(time).scale(1.12).at(Point(x: 560, y: 394))
            }
            .scale(0.82)
            .at(
                Track(Point(x: 1350, y: 1700)).hold(until: Motion.at(Part.ask - 0.1))
                    .slowOut(to: Point(x: 1350, y: 610), over: .seconds(0.7))
                    .hold(until: Motion.at(Part.others - 0.1)).slowIn(to: Point(x: 1350, y: 1700), over: .seconds(0.5)))
        }
        .at(Canvas.middle)
    }
}

/// One of the three, as a card: the first is its code until it lives. What leads on it is how it stands.
private struct Tile: Element {
    static let size = Canvas.box(560, 440)
    static let row = 580.0
    private static let code = [
        "actor ToDo: Page {", "    var items: [String] = []", "    func add(_ item: String) { … }",
        "    var layout: Layout { … }", "}",
    ]
    let look: Look
    let code: Typeface
    let thing: Thing

    /// Its middle in the row, in the order the news goes.
    static func middle(_ thing: Thing) -> Point {
        let place: Double =
            switch thing {
            case .weather: 0
            case .gym: 1
            case .todo: 2
            }
        return Point(x: 96 + 280 + 584 * place, y: row)
    }

    private var comes: Double {
        switch thing {
        case .todo: Ask.lives
        case .weather: Part.others + 0.5
        case .gym: Part.others + 2.7
        }
    }
    /// Where it is before it's in the row: the first is made at its start, beside the phone.
    private var place: Track<Point> {
        let own = Self.middle(thing)
        guard thing == .todo else { return Self.raises(Track(own)) }
        return Self.raises(
            Track(Self.middle(.weather)).hold(until: Motion.at(Part.others - 0.05)).slowInOut(to: own, over: .seconds(0.8)))
    }
    /// The row goes up to make room for the machines under it.
    static let raised = 116.0
    static func raises(_ track: Track<Point>) -> Track<Point> {
        let end = track.end
        return track.hold(until: Motion.at(Part.machines)).slowInOut(to: Point(x: end.x, y: end.y - raised), over: .seconds(0.7))
    }
    private var born: Track<Scale> { thing == .todo ? Track(1) : Motion.pops(comes) }

    var body: some Element {
        let widget = BoardConcept.widget(thing)
        let shown = Canvas.box(widget.size.width.points * ConceptPhone.scale, widget.size.height.points * ConceptPhone.scale)
        let (goes, isFirst) = (Motion.at(Landing.goes), thing == .todo)
        let (opens, lives) = (Motion.at(Ask.writes), Motion.at(Ask.lives))
        let written = Canvas.box(712, 296)
        let start = Point(x: 96 + 356, y: Self.row)
        Ground(size: Canvas.size) {
            RoundedRectangle(cornerRadius: Track<Distance>(36).hold(until: goes).slowInOut(to: Distance(clamping: 19 * ConceptPhone.scale), over: .seconds(0.9)))
                .size(
                    (isFirst
                        ? Track(Canvas.box(60, 40)).hold(until: opens).slowOut(to: written, over: .seconds(0.4))
                            .hold(until: lives).slowInOut(to: Self.size, over: .seconds(0.45)) : Track(Self.size))
                        .hold(until: goes).slowInOut(to: shown, over: .seconds(0.9))
                )
                .fill(
                    (isFirst ? Track(Paper.ink).hold(until: lives).slowInOut(to: .white, over: .seconds(0.45)) : Track(Color.white))
                        .hold(until: goes).slowInOut(to: thing.color, over: .seconds(0.5))
                )
                .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.1), radius: 24, y: 12)
                .scale(born)
                .at(
                    Self.raises(isFirst
                        ? Track(start).hold(until: lives).slowInOut(to: Self.middle(.weather), over: .seconds(0.45))
                            .hold(until: Motion.at(Part.others - 0.05)).slowInOut(to: Self.middle(.todo), over: .seconds(0.8))
                        : Track(Self.middle(thing)))
                        .hold(until: goes).slowInOut(to: Landing.onScreen(thing), over: .seconds(0.9))
                )
                .opacity(Motion.seen(isFirst ? Ask.writes : comes, Landing.lands + 0.25, over: 0.1))
            if isFirst {
                Ground(size: written) {
                    for (place, line) in Self.code.enumerated() {
                        Text(line).font(.custom(code, size: 28)).color(Color(sRGB: 0xf2f5f7))
                            .reveal(by: .words, Self.writes(place)).at(Point(x: 40, y: 56 + 46 * Double(place)), anchor: .leading)
                    }
                }
                .at(start).opacity(Motion.seen(Ask.writes + 0.2, Ask.lives - 0.1, over: 0.1))
            }
            Ground(size: Self.size) {
                Ground(size: Canvas.box(104, 104)) {
                    ThingMark(thing: thing).at(Point(x: 52, y: 52))
                    if thing == .weather { RainMark().opacity(Motion.seen(Shower.rains, over: 0.3)).at(Point(x: 52, y: 52)) }
                }
                .scale(beat).at(Point(x: 100, y: 100))
                says
            }
            .scale(born).at(place).opacity(Motion.seen(isFirst ? Ask.lives + 0.3 : comes, Landing.goes - 0.1, over: 0.2))
        }
    }

    /// It answers what it hears with a beat.
    private var beat: Track<Scale> {
        let hears: Double =
            switch thing {
            case .weather: Shower.rains
            case .gym: Shower.gym
            case .todo: Shower.packs
            }
        return Track<Scale>(1).hold(until: Motion.at(hears)).slowOut(to: 1.18, over: .seconds(0.16))
            .spring(to: 1, over: .seconds(0.5), bounce: 0.4)
    }

    /// Its lines one after another, all there a little before it lives.
    private static func writes(_ place: Int) -> Track<Double> {
        let each = (Ask.lives - Ask.writes - 0.6) / Double(code.count)
        return Track(0).hold(until: Motion.at(Ask.writes + 0.35 + each * Double(place))).linear(to: 1, over: .seconds(each))
    }

    @ElementBuilder private var says: some Element {
        switch thing {
        case .weather:
            told("6 °C", "Sunny").opacity(Motion.until(Shower.rains, over: 0.2))
            told("4 °C", "Rain").opacity(Motion.seen(Shower.rains + 0.25, over: 0.25))
        case .gym:
            told("Run", "6 km, outside").opacity(Motion.until(Shower.gym, over: 0.2))
            told("Yoga", "Indoors").opacity(Motion.seen(Shower.gym + 0.25, over: 0.25))
        case .todo:
            told("4 left", "Buy oat milk").opacity(Motion.until(Ask.done, over: 0.2))
            told("2 left", "Book the train").opacity(Motion.seen(Ask.done + 0.25, Part.rain + 0.2, over: 0.25))
            told("1 left", "Water the plants").opacity(Motion.seen(Part.rain + 0.5, Shower.packs, over: 0.25))
            told("2 left", "Pack gym bag").opacity(Motion.seen(Shower.packs + 0.3, over: 0.25))
        }
    }

    private func told(_ value: String, _ line: String) -> some Element {
        Ground(size: Self.size) {
            Lettering(
                look, Points.film, width: 464, [.line(value, .hero, Paper.ink), .room(4), .line(line, .text, Paper.quiet)]
            )
            .at(Point(x: 48, y: Self.size.height.points - 40), anchor: .bottomLeading)
        }
        .at(Point(x: Self.size.width.points / 2, y: Self.size.height.points / 2))
    }
}

/// The machines the three can be on, one under each, and what's still told over them.
private struct Homes: Element {
    static let row = 838.0
    let look: Look
    let bird: String

    var body: some Element {
        let (one, two, three) = (Tile.middle(.weather).x, Tile.middle(.gym).x, Tile.middle(.todo).x)
        Ground(size: Canvas.size) {
            link(from: one + 172, to: two - 190, 0)
            link(from: two + 190, to: three - 136, 1)
            machine(0, one, "Raspberry Pi") {
                Pi().scale(0.5).at(Point(x: one, y: Self.row))
                Bird(path: bird, color: Paper.ink, side: 60).at(Point(x: one - 51, y: Self.row - 2))
            }
            machine(1, two, "Mac") {
                MacBook { Rectangle().size(Canvas.box(1120, 700)).fill(Paper.ground).at(Point(x: 560, y: 350)) }
                    .scale(0.25).at(Point(x: two, y: Self.row - 6))
                Bird(path: bird, color: Paper.ink, side: 72).at(Point(x: two, y: Self.row - 6))
            }
            machine(2, three, "Cloud server") {
                for block in 0..<3 {
                    Block(size: Canvas.box(204, 54), corner: 14, front: Track(Paper.edge), back: Track(Color(sRGB: 0xc9c4b8)))
                        .at(Point(x: three, y: Self.row + 64 - 62 * Double(block)))
                }
                Bird(path: bird, color: Paper.ink, side: 44).at(Point(x: three, y: Self.row - 60))
            }
        }
        .opacity(Motion.until(Part.world + 0.4, over: 0.05))
    }

    private func comes(_ place: Int) -> Double { Part.machines + 0.5 + 0.35 * Double(place) }

    private func machine<Content: Element>(
        _ place: Int, _ x: Double, _ name: String, @ElementBuilder _ content: @escaping () -> Content
    ) -> some Element {
        Ground(size: Canvas.size) {
            content()
            look.set(name, .small, Points.film, Paper.ink).at(Point(x: x, y: 984))
        }
        .opacity(Motion.seen(comes(place), over: 0.25))
        .at(Track(Point(x: 960, y: 740)).hold(until: Motion.at(comes(place))).slowOut(to: Canvas.middle, over: .seconds(0.6)))
    }

    private func link(from: Double, to: Double, _ place: Int) -> some Element {
        Line(from: Placement(Point(x: from, y: Self.row)), to: Placement(Point(x: to, y: Self.row))).stroke(Paper.edge, width: 6)
            .trim(to: Track(0).hold(until: Motion.at(comes(place + 1) + 0.3)).slowInOut(to: 1, over: .seconds(0.35)))
    }
}

/// What one card tells the next: from its sign to the other's, and the same again once they're on machines of their own.
private struct Passing: Element {
    var body: some Element {
        Ground(size: Canvas.size) {
            goes(from: .weather, to: .gym, at: Shower.tells, again: Part.machines + 2.0, color: Paper.yellow)
            goes(from: .gym, to: .todo, at: Shower.asks, again: Part.machines + 2.7, color: Paper.cobalt)
        }
        .at(Tile.raises(Track(Canvas.middle)))
    }

    private func goes(from: Thing, to: Thing, at time: Double, again: Double, color: Color) -> some Element {
        let y = Tile.row - 120
        let left = { (thing: Thing) in Tile.middle(thing).x - 280 + 48 }
        let (start, end) = (Point(x: left(from) + 104 + 20, y: y), Point(x: left(to) - 20, y: y))
        return Ground(size: Canvas.size) {
            Line(from: Placement(start), to: Placement(end)).stroke(color, width: 8)
                .trim(to: Track(0).hold(until: Motion.at(time)).slowInOut(to: 1, over: .seconds(0.7)))
            for time in [time, again] {
                Circle().size(Canvas.box(28, 28)).fill(Paper.ink)
                    .at(Track(start).hold(until: Motion.at(time)).slowInOut(to: end, over: .seconds(0.7)))
                    .opacity(Motion.seen(time, time + 0.65, over: 0.1))
            }
        }
        .opacity(Motion.seen(time - 0.05, Part.world + 0.4, over: 0.05)).at(Canvas.middle)
    }
}

/// The concept's screens, with the same three on each: the phone they land on, then the others.
private struct Screens: Element {
    let look: Look
    let clock: Typeface
    let photos: Photos

    var body: some Element {
        let next = Landing.others
        Ground(size: Canvas.size) {
            Tablet(look: look, clock: clock, photos: photos, from: next + 0.6).scale(0.66).at(comes(Point(x: 496, y: 709), next))
            HomeScreen(look: look, from: next + 1.8).at(comes(Point(x: 1111, y: 817), next + 1.2))
            ConceptPhone(look: look, photos: photos, lands: Landing.lands, stays: Landing.lands + 0.5)
                .scale(.constant(Scale(clamping: ConceptPhone.scale)))
                .at(
                    comes(Point(x: ConceptPhone.place.x + Landing.alone, y: ConceptPhone.place.y), Landing.goes)
                        .hold(until: Motion.at(next - 0.1)).slowInOut(to: ConceptPhone.place, over: .seconds(0.9)))
        }
    }

    private func comes(_ to: Point, _ time: Double) -> Track<Point> {
        Track(Point(x: to.x, y: to.y + 1150)).hold(until: Motion.at(time)).slowOut(to: to, over: .seconds(0.9))
    }
}
