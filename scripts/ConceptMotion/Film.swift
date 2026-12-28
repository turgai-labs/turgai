import BlinkCoreText
import BlinkVideo
import CoreText
import Foundation

/// What Turgai is, as a film: what it's for, that every part of it is an object, where it runs, which models it uses, three
/// things asked for and kept, what's left of them when the power goes, what they do together, and why that could matter.
/// The site's own drawing (`ObjectStory`) says what an object is; from then on they all live on one stage, the server, the
/// agent first, beside the app in its wide window.
struct Film {
    let look: Look
    /// What the concept sets its clock in.
    let clock: Typeface
    /// What code's set in: the system's, until the concept chooses one.
    let code: Typeface
    let bird: String
    let logos: [String: String]
    let sky: VideoAsset
    let photos: Photos

    /// Where an object's name is, under it.
    static let names = 646.0

    /// The 124 BPM GarageBand bounce starts with a short MP3 encoder delay.
    /// Count beats from zero, with four beats per bar. Keep the final cut at two minutes.
    enum Part {
        static let beat = 60.0 / 124
        static func cue(_ beats: Int) -> Double { 0.025 + Double(beats) * beat }

        static let headline = cue(5)
        static let runtime = cue(17)
        static let mac = cue(32)
        static let server = cue(40)
        static let models = cue(52)
        static let todo = cue(72)
        static let weather = cue(94)
        static let durable = cue(108)
        static let gym = cue(128)
        static let together = cue(144)
        static let cluster = cue(162)
        static let why = cue(182)
        static let knows = cue(190)
        static let shaped = cue(198)
        static let concept = cue(208)
        static let everywhere = cue(218)
        static let end = cue(230)
        static let sky = cue(242)
        static let length = 120.0
    }

    var scene: Scene {
        Scene(length: .seconds(Part.length), background: Paper.ground) {
            Ground(size: Canvas.size) {
                Backdrop()
                Computer(look: look, sky: sky)
                Machines(look: look, bird: bird)
                Stage(look: look, bird: bird)
                Agent(look: look, logos: logos)
                Marks(look: look)
                Saved(look: look)
                Code(look: look, typeface: code)
                Handset(look: look)
                Couriers()
                ConceptDevices(look: look, clock: clock, photos: photos)
                Island.all(look: look)
                Lines(look: look)
                Told(look: look)
                Opening(look: look, sky: sky)
                Ending(look: look, sky: sky, bird: bird)
            }
            .font(look.font(.text, Points.film))
        }
    }

    /// The film with everything it shows, read from the repository it's run in.
    static func read() throws -> Film {
        func text(_ path: String) throws -> String { try String(contentsOfFile: path, encoding: .utf8) }
        func bytes(_ path: String) throws -> [UInt8] { [UInt8](try Data(contentsOf: URL(fileURLWithPath: path))) }
        func outline(_ svg: String) throws -> String {
            guard let path = svg.firstMatch(of: /<path[^>]*\sd="([^"]+)"/) else { throw CocoaError(.fileReadCorruptFile) }
            return String(path.1)
        }
        let geist = try Typeface(name: "Geist", bytes: bytes("scripts/ConceptMotion/Geist/Geist-Latin.ttf"))
        var logos: [String: String] = [:]
        for name in ["ollama", "anthropic", "openai", "googlegemini"] {
            logos[name] = try outline(text("Sources/TurgaiSite/Resources/Logos/\(name).svg"))
        }
        return Film(
            look: Look(typeface: geist, theme: .light),
            clock: try Typeface(name: "Archivo", bytes: bytes("scripts/ConceptMotion/Archivo/Archivo-Clock.ttf")),
            code: try Typeface(name: "SF Mono", bytes: bytes("/System/Library/Fonts/SFNSMono.ttf")),
            bird: try outline(text("Sources/TurgaiBrand/Resources/Public/skylark.svg")), logos: logos,
            sky: try VideoAsset(name: "sky", bytes: bytes("Sources/TurgaiSite/Resources/sky.mp4")), photos: try .read())
    }
}

private typealias Part = Film.Part

/// When the steps of making something happen: the first is followed from what's asked to its page; the others are quick, as
/// it's known by then.
struct Making {
    let thing: Thing
    let start, end: Double

    init(_ thing: Thing) {
        self.thing = thing
        (start, end) =
            switch thing {
            case .todo: (Part.todo, Part.weather)
            case .weather: (Part.weather, Part.durable)
            case .gym: (Part.gym, Part.together)
            }
    }
    private var slow: Bool { thing == .todo }

    var types: Double { start + 0.8 }
    var sends: Double { types + (slow ? 1.0 : 0.4) }
    var writes: Double { sends + (slow ? 0.5 : 0.35) }
    var checks: Double { writes + 1.8 }
    var lives: Double { slow ? checks + 0.6 : writes + 0.45 }
    /// When it's seen on the server: the first is its code until then.
    var shows: Double { slow ? lives + 0.45 : lives }
    var replies: Double { lives + 0.2 }
    var leaves: Double { replies + (slow ? 0.6 : 0.55) }
    var lands: Double { leaves + 0.5 }
    var opens: Double { lands + (slow ? 0.4 : 0.3) }
    var closes: Double { end - 0.5 }

    var asks: String {
        switch thing {
        case .todo: "Make me a to-do list"
        case .weather: "Show the weather in Munich"
        case .gym: "Plan my training for me"
        }
    }
}

/// When what's told in the part where they work together happens.
enum Rain {
    static let opens = Film.Part.together + 0.3
    /// When the agent, which has made them all, steps back.
    static let rests = Film.Part.together + 1.5
    static let rains = Film.Part.cue(150)
    static let tells = rains + 0.5
    static let gym = tells + 0.8
    static let asks = gym + 0.9
    static let packs = Film.Part.cue(156)
}

/// When the film steps back from the server, to show others beside it, and the objects living across them.
enum Several {
    static let steps = Film.Part.cluster + 0.2
    /// When a machine is there: the Pi is already.
    static func comes(_ place: Int) -> Double { steps + 0.7 + 0.35 * Double(place) }
    static let spreads = Film.Part.cluster + 4.6
    static let talks = spreads + 1.4

    /// How much smaller everything is from further back, and what stays where it is: the corner the Pi stands in.
    static let scale = 0.7
    static func seen(_ point: Point) -> Point { Point(x: 96 + scale * (point.x - 96), y: 932 + scale * (point.y - 932)) }

    /// How far a machine is from the one before it.
    static let step = 300.0
    static func left(_ place: Int) -> Double { 96 + step * Double(place) }
    /// The middle of a machine, and so of the object over it.
    static func middle(_ place: Int) -> Double { left(place) + [118.0, 118, 122, 90][place] }
    /// Where an object is, the agent first, once each is on a server of its own.
    static func seat(_ place: Int) -> Point { Point(x: middle(place), y: seen(Point(x: 0, y: 566)).y) }
    static var names: Double { seat(0).y + 72 }

    /// Something where it was, then as it is from further back.
    static func among<Value>(_ track: Track<Value>, _ value: Value) -> Track<Value> {
        track.hold(until: Motion.at(steps)).slowInOut(to: value, over: .seconds(0.9))
    }
    /// An object's way from its place over the Pi to its own server: the last goes first, out of the others' way.
    static func goes(_ track: Track<Point>, from slot: Point, _ place: Int) -> Track<Point> {
        among(track, seen(slot)).hold(until: Motion.at(spreads + 0.3 + 0.2 * Double(3 - place)))
            .slowInOut(to: seat(place), over: .seconds(0.9))
    }
    /// Its name's way, under it.
    static func names(_ slot: Point, _ place: Int) -> Track<Point> {
        among(Track(Point(x: slot.x, y: Film.names)), Point(x: seen(slot).x, y: names))
            .hold(until: Motion.at(spreads + 0.3 + 0.2 * Double(3 - place)))
            .slowInOut(to: Point(x: seat(place).x, y: names), over: .seconds(0.9))
    }
}

/// When what's told of the agent and its models happens: told something on one, it knows it on another.
enum Meeting {
    static let comes = Film.Part.models + 0.8
    static let models = comes + 0.6
    static let told = models + 1.2
    static let knows = told + 1.1
    static let switches = knows + 1.2
    static let asked = switches + 1.4
    static let answers = asked + 1.1
}

/// When the power goes, and what was saved is back.
enum Outage {
    static let opens = Film.Part.durable + 0.3
    static let saves = opens + 0.8
    static let ticks = saves + 1.2
    static let stops = Film.Part.cue(117)
    static let returns = Film.Part.cue(121)
    /// When an object is as it was: the agent first, then the others in the order they were made.
    static func back(_ place: Int) -> Double { returns + 0.4 + 0.25 * Double(place) }
    static let connects = back(3) + 0.1
    static let closes = Film.Part.gym - 0.5

    /// There but for the time from a moment to another.
    static func alive(_ from: Double, _ to: Double, low: Opacity = 0) -> Track<Opacity> {
        Track<Opacity>(1).hold(until: Motion.at(from)).linear(to: low, over: .seconds(0.15))
            .hold(until: Motion.at(to)).slowInOut(to: 1, over: .seconds(0.3))
    }
}

/// Where the server and the app are.
private enum Place {
    /// The film's margin, on every side.
    static let margin = 96.0
    static let pi = Point(x: 264, y: 823)
    static let piScale = 0.6
    static let chip = Point(x: 203, y: 820.6)
    static let agent = Point(x: 148, y: 566)
    static let duo = Point(x: 1350, y: 610)
    static let duoScale = 0.82
    /// The Mac, and the server in it.
    static let mac = Point(x: 960, y: 618)
    static let macScale = 0.9
    static let server = Point(x: 1342, y: 618)
    /// The Pi and the app from further back, on the same ground as the other machines.
    static let piAmong = Point(x: 214, y: 856)
    static let piAmongScale = piScale * Several.scale
    static let chipAmong = Point(x: 171, y: 854)
    static let duoAmong = Point(x: 1589, y: 767)
    static let duoAmongScale = 0.42
    /// What's between the server and the app.
    static let link = (from: Point(x: 440, y: 823), to: Point(x: 870, y: 823))
}

/// Parts of the pattern Turgai's site has, hardly there, and slowly passing.
struct Backdrop: Element {
    var body: some Element {
        let faint = Color(sRGB: 0x182c3b, alpha: 0.045)
        Ground(size: Canvas.size) {
            // More than the picture has room for, for when it's seen from further back.
            for row in -3..<11 {
                for column in -4..<20 {
                    Path(PartsPattern.rows[(row + 6) % 6][(column + 6) % 6].path, in: Size(width: 26, height: 26)).fill(faint)
                        .size(Canvas.box(38, 38))
                        .at(Point(x: 40 + 150 * Double(column), y: 30 + 150 * Double(row)))
                }
            }
        }
        .scale(Several.among(Track<Scale>(1), Scale(clamping: Several.scale)))
        .at(Track(Point(x: 960, y: 540)).linear(to: Point(x: 760, y: 500), over: .seconds(Part.length)))
        // Clear ground under the film's words.
        Rectangle().size(Canvas.box(1920, 400))
            .fill(
                LinearGradient.linearGradient(
                    stops: [.init(Paper.ground, at: 0.62), .init(Color(sRGB: 0xf8f7f2, alpha: 0), at: 1)], from: .top, to: .bottom)
            )
            .at(Point(x: 960, y: 200))
    }
}

/// What the film says: a title, and close under it a line or two on it.
private struct Words: Element {
    let look: Look
    let title: String
    let says: String
    let from, to: Double
    var at = Point(x: Place.margin, y: 72)

    var body: some Element {
        let titled = [Lettering.Part.line(title, .headline, Paper.ink)]
        Ground(size: Canvas.size) {
            Lettering(look, Points.film, width: 1728, titled).at(at, anchor: .topLeading)
                .offset(Motion.rises(from)).opacity(Motion.seen(from, to))
            Lettering(look, Points.film, width: 1728, [.line(says, .text, Paper.quiet)])
                .at(Point(x: at.x, y: at.y + Lettering.height(titled + [.room(4)], Points.film)), anchor: .topLeading)
                .offset(Motion.rises(from + 0.18)).opacity(Motion.seen(from + 0.18, to))
        }
        .at(Canvas.middle)
    }
}

private struct Lines: Element {
    let look: Look

    var body: some Element {
        Group {
            line("On a Mac, it’s one app.", "The app has the whole server inside it.", Part.mac, Part.server)
            line(
                "Or on a server of yours.", "Here Turgai runs on a Raspberry Pi, and the iPhone app connects to it.",
                Part.server, Part.models)
            line(
                "Ask for a to-do list.", "The agent writes it. Turgai checks the code, then runs it as a live object.",
                Part.todo, Part.weather)
            line("Then the weather.", "Another object, beside the first.", Part.weather, Part.durable)
            line("It starts with an agent.", "A model writes its answers. Switch the model, and the agent still knows you.",
                Part.models, Part.todo)
            line("Every change is saved.", "What an object knows is written down as it changes.", Part.durable, Outage.stops)
            line(
                "So a power cut loses nothing.", "The server comes back, and each object carries on where it left off.",
                Outage.stops, Part.gym)
            line("Then a gym app.", "This one follows the weather you already have.", Part.gym, Part.together)
            line(
                "Now they run on their own.",
                "The agent made them, but it isn’t needed to run them. It rains, and they tell each other.", Part.together, Part.cluster)
            line(
                "It doesn’t have to be one server.", "Add another Pi, a Mac or a server in the cloud, and it’s still one Turgai.",
                Part.cluster, Several.spreads)
            line(
                "Each can live on a different one.", "They still reach each other the same way, and nothing changes in the app.",
                Several.spreads, Part.why)
            line(
                "Today, every app is on its own.", "It rains. One of them knows, and the rest is up to you.",
                Part.why, Part.knows)
            line(
                "With Turgai, they know each other.",
                "Training moves indoors, and the bag goes on your list.", Part.knows, Part.shaped)
            line(
                "And it’s made for you.",
                "Ask for what you need, change it by asking, and keep it.",
                Part.shaped, Part.concept)
            line(
                "What if your whole screen\nworked like this?",
                "No apps to look through. The things you made,\nshowing what matters now.", Part.concept, Part.everywhere)
            line(
                "TurgaiOS", "A design concept: the same things on every screen you have,\neach as big as it matters there.",
                Part.everywhere, Part.end)
        }
    }

    private func line(_ title: String, _ says: String, _ from: Double, _ to: Double) -> some Element {
        Words(look: look, title: title, says: says, from: from + 0.35, to: to - 0.05).at(Canvas.middle)
    }
}

/// What Turgai is made of, told by the site's own drawing: every part of it is an object.
private struct Told: Element {
    let look: Look

    var body: some Element {
        let from = Part.runtime
        Tale(
            look: look, from: from, to: Part.mac, alive: from + 0.3,
            times: [(1.2, from + 0.2), (1.35, from + 0.6), (2.0, from + 3.0), (2.7, Part.mac + 0.4)]
        ) {
            words("Every part of it\nis an object.", "Your agent is an object in Turgai.\nSo is the conversation you have,\nand the list you make together.",
                from, Part.mac)
        }
    }

    private func words(_ title: String, _ says: String, _ from: Double, _ to: Double) -> some Element {
        Words(look: look, title: title, says: says, from: from + 0.35, to: to - 0.05, at: Point(x: Place.margin, y: 376))
            .at(Canvas.middle)
    }
}

/// A part of the site's story of objects over the whole picture, its moments at the film's: it's drawn as the page on how
/// Turgai works has it, with the pattern behind it out of focus and clear ground under the words.
struct Tale<Content: Element>: Element {
    let look: Look
    let from, to: Double
    /// Until when the pattern goes about its own business, before it stands still for the story.
    let alive: Double
    /// A second of the story, and the film's second it's told at.
    let times: [(story: Double, film: Double)]
    @ElementBuilder let content: () -> Content

    private var time: Track<Moment> {
        let first = times[0]
        return times.dropFirst().reduce(Track(Moment.seconds(first.story)).hold(until: Motion.at(first.film))) { track, next in
            track.linear(to: .seconds(next.story), over: .seconds(next.film - track.length.seconds))
        }
    }

    var body: some Element {
        let story = ObjectStory(look: look, form: .wide)
        let page = story.parts.size
        Ground(size: Canvas.size) {
            Rectangle().size(Canvas.size).fill(Paper.ground).at(Canvas.middle)
            Pattern(theme: look.theme, from: from - 0.6).opacity(Motion.until(alive, over: 0.4)).at(Canvas.middle)
            Stack(.layered) {
                Ground(size: page) { for node in story.field.nodes { node } }.blur(radius: 3).currentTime(time)
            }
            .scale(1.3334).opacity(Motion.seen(alive)).at(Canvas.middle)
            Rectangle().size(Canvas.size)
                .fill(
                    LinearGradient.linearGradient(
                        stops: [.init(Paper.ground, at: 0.4), .init(Color(sRGB: 0xf8f7f2, alpha: 0), at: 0.6)],
                        from: .leading, to: .trailing)
                )
                .at(Canvas.middle)
            Stack(.layered) { Ground(size: page) { for node in story.parts.nodes { node } }.currentTime(time) }
                .scale(1.3334).at(Canvas.middle)
            content()
        }
        .opacity(Motion.seen(from, to)).at(Canvas.middle)
    }
}

/// The site's pattern, going about its own business, with its parts where the story has them.
struct Pattern: Element {
    let theme: Theme
    let from: Double

    var body: some Element {
        let pattern = PartsPattern(theme: theme).scene
        Ground(size: Canvas.size) {
            for column in -1...1 {
                for row in -1...1 {
                    Run(from: Motion.at(from)) {
                        Ground(size: pattern.size) { for node in pattern.nodes { node } }
                    }
                    .scale(2.1334)
                    .at(Point(x: 749.3 + 1024 * Double(column), y: 625.3 + 1024 * Double(row)))
                }
            }
        }
    }
}

/// The agent, the first object on the server: the model that writes its answers is in it, and over it are those it can use.
private struct Agent: Element {
    let look: Look
    let logos: [String: String]

    private static let all: [(name: String, logo: String?)] = [
        ("Anthropic", "anthropic"), ("Ollama", "ollama"), ("OpenAI", "openai"), ("Gemini", "googlegemini"), ("Apple", nil),
    ]

    private func used(_ place: Int) -> Track<Double> {
        switch place {
        case 0:
            Track(0).hold(until: Motion.at(Meeting.models + 0.7)).slowInOut(to: 1, over: .seconds(0.35))
                .hold(until: Motion.at(Meeting.switches)).slowInOut(to: 0, over: .seconds(0.25))
        case 1: Track(0).hold(until: Motion.at(Meeting.switches + 0.2)).slowInOut(to: 1, over: .seconds(0.35))
        default: Track(0)
        }
    }

    var body: some Element {
        let at = Place.agent
        Ground(size: Canvas.size) {
            for (place, model) in Self.all.enumerated() { choice(place, model) }
            Ground(size: Canvas.box(104, 104)) {
                RoundedRectangle(cornerRadius: 12).size(Canvas.box(104, 104)).fill(Paper.edge).at(Point(x: 52, y: 52))
                Ground(size: Canvas.box(104, 104)) {
                    RoundedRectangle(cornerRadius: 12).size(Canvas.box(104, 104)).fill(Paper.ink).at(Point(x: 52, y: 52))
                    sign("anthropic", .white, 54).at(Point(x: 52, y: 52))
                        .opacity(Motion.seen(Meeting.models + 1.0, Meeting.switches))
                    sign("ollama", .white, 58).at(Point(x: 52, y: 52)).opacity(Motion.seen(Meeting.switches + 0.5))
                }
                .opacity(Outage.alive(Outage.stops, Outage.back(0))).at(Point(x: 52, y: 52))
            }
            .scale(Several.among(Motion.pops(Meeting.comes), Scale(clamping: Several.scale))).opacity(Self.present)
            .at(
                Several.goes(
                    Track(Place.chip).hold(until: Motion.at(Meeting.comes)).slowOut(to: at, over: .seconds(0.5)), from: at, 0))
            look.set("Agent", .small, Points.film, Paper.ink).at(Several.names(at, 0))
                .opacity(Motion.seen(Meeting.comes + 0.3)).opacity(Self.present)
        }
    }

    /// It's hardly there while what it made runs without it, until the film steps back to all of them.
    private static var present: Track<Opacity> {
        Track<Opacity>(1).hold(until: Motion.at(Rain.rests)).slowInOut(to: 0.2, over: .seconds(0.6))
            .hold(until: Motion.at(Part.cluster)).slowInOut(to: 1, over: .seconds(0.5))
            .hold(until: Motion.at(Part.why)).slowInOut(to: 0, over: .seconds(0.3))
    }

    private func sign(_ logo: String, _ color: Color, _ side: Double) -> some Element {
        Path(logos[logo] ?? "", in: Size(width: 24, height: 24)).fill(color).size(Canvas.box(side, side))
    }

    private func choice(_ place: Int, _ model: (name: String, logo: String?)) -> some Element {
        let x = 142 + 150 * Double(place)
        let (comes, used) = (Meeting.models + 0.1 * Double(place), used(place))
        let ground = used.map { Color.interpolate(Color(sRGB: 0xffffff), Paper.ink, $0) }
        let sign = used.map { Color.interpolate(Paper.ink, Color(sRGB: 0xffffff), $0) }
        return Ground(size: Canvas.size) {
            Line(
                from: Placement(Point(x: x, y: 422)), through: Placement(Point(x: x - 0.3 * (x - Place.agent.x), y: 466)),
                to: Placement(Point(x: Place.agent.x, y: 506))
            )
            .stroke(Paper.cobalt, width: 6).trim(to: used)
            Ground(size: Canvas.box(92, 92)) {
                RoundedRectangle(cornerRadius: 20).size(Canvas.box(92, 92)).fill(ground)
                    .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.12), radius: 14, y: 7).at(Point(x: 46, y: 46))
                if let logo = model.logo.flatMap({ logos[$0] }) {
                    Path(logo, in: Size(width: 24, height: 24)).fill(sign).size(Canvas.box(46, 46)).at(Point(x: 46, y: 46))
                } else {
                    Path("M5 5h14v10H5zM2 19h20", in: Size(width: 24, height: 24)).stroke(sign, width: 3.6)
                        .size(Canvas.box(46, 46)).at(Point(x: 46, y: 46))
                }
            }
            .scale(Motion.pops(comes)).at(Point(x: x, y: 318))
            look.set(model.name, .small, Points.film, Paper.ink).at(Point(x: x, y: 390)).opacity(Motion.seen(comes + 0.2))
        }
        .opacity(Motion.until(Part.todo)).at(Canvas.middle)
    }
}

/// Turgai's name alone in its sky, which goes up to show what it's for, on clear ground.
private struct Opening: Element {
    let look: Look
    let sky: VideoAsset

    var body: some Element {
        let (goes, ends) = (Part.headline, Part.runtime)
        Ground(size: Canvas.size) {
            Ground(size: Canvas.size) {
                Rectangle().size(Canvas.size).fill(Paper.ground).at(Canvas.middle)
                Poster(
                    look: look, label: "AN AGENT HARNESS BUILT ON OBJECTS", first: "Turgai extends", marked: "your product.",
                    stroke: Poster.product,
                    says: "In Turgai, you and your agent\nbuild things together. They keep\nrunning after the chat ends.",
                    from: goes + 0.5
                )
                .at(Canvas.middle)
                Product(from: goes + 0.7).at(Point(x: 1514, y: 540))
            }
            .opacity(Motion.until(ends, over: 0.4)).at(Canvas.middle)
            Run(from: Motion.at(0), until: Motion.at(goes + 0.9)) {
                NameInSky(look: look, sky: sky, from: 0.2)
                    .at(
                        Track(Canvas.middle).hold(until: Motion.at(goes))
                            .slowInOut(to: Point(x: 960, y: -560), over: .seconds(0.9)))
            }
        }
    }
}

/// Turgai's name in its sky, and nothing else in it: its mark, as big as the sky has room for.
struct NameInSky: Element {
    let look: Look
    let sky: VideoAsset
    let from: Double

    var body: some Element {
        Ground(size: Canvas.size) {
            Rectangle().fill(sky).size(Canvas.size).at(Canvas.middle)
            Name(look: look, from: from).at(Point(x: 960, y: 510))
        }
    }
}

/// Turgai's name, as big as the sky has room for.
struct Name: Element {
    let look: Look
    let from: Double

    var body: some Element {
        Stack(.layered) {
            Text("turgai").font(look.font(330, .bold).tracking(Step.hero.tracking)).color(.white)
                .shadow(color: Color(sRGB: 0x0f2c4a, alpha: 0.3), radius: 26, y: 5)
        }
        .scale(Track<Scale>(0.95).hold(until: Motion.at(from)).slowOut(to: 1, over: .seconds(2.2)))
        .opacity(Motion.seen(from, over: 0.9))
    }
}

/// The few words that lead, as the site sets them: big from the margin, with a stroke of the highlighter behind what
/// matters, and apart from them what they mean.
struct Poster: Element {
    /// A corner of the site's own stroke: whether it's by the start or the end, how far in it is by the type's size, and
    /// how far down.
    typealias Corner = (start: Bool, inset: Double, down: Double)
    static let product: [Corner] = [(true, 0.273, 0.116), (true, 0.424, 0.000), (false, 0.352, 0.000), (false, 0.209, 0.116), (false, 0.027, 0.884), (false, 0.116, 1.000), (true, 0.116, 1.000), (true, 0.036, 0.884)]
    static let possibilities: [Corner] = [(true, 0.189, 0.072), (true, 0.276, 0.000), (false, 0.309, 0.000), (false, 0.22, 0.072), (false, 0.017, 0.928), (false, 0.072, 1.000), (true, 0.072, 1.000), (true, 0.015, 0.928)]

    let look: Look
    let label: String?
    let first, marked: String
    let stroke: [Corner]
    let says: String?
    let from: Double

    var body: some Element {
        let size = Step.hero.size * Points.film
        // The marker needs room between the lines, as on the site.
        let line = size * 1.1
        let under = says.map { 32 * Points.film + Double($0.split(separator: "\n").count) * Step.title.height * Points.film } ?? 0
        let above = label == nil ? 0 : (Step.sign.height + 8) * Points.film
        let top = 540 - (above + 2 * line + under) / 2
        let (one, two) = (top + above + line / 2, top + above + line * 1.5)
        let width = look.width(marked, .hero, Points.film)
        Ground(size: Canvas.size) {
            if let label {
                look.set(label, .sign, Points.film, Paper.quiet)
                    .at(Point(x: Place.margin, y: top + Step.sign.height * Points.film / 2), anchor: .leading)
                    .offset(Motion.rises(from)).opacity(Motion.seen(from))
            }
            look.set(first, .hero, Points.film, Paper.ink).at(Point(x: Place.margin, y: one), anchor: .leading)
                .offset(Motion.rises(from + 0.1)).opacity(Motion.seen(from + 0.1))
            // Where the site has it: a little lower than the middle of its line.
            marker(width, size).at(Point(x: Place.margin + width / 2, y: two + 0.08 * size))
            look.set(marked, .hero, Points.film, Paper.ink).at(Point(x: Place.margin, y: two), anchor: .leading)
                .offset(Motion.rises(from + 0.25)).opacity(Motion.seen(from + 0.25))
            if let says {
                Lettering(look, Points.film, width: 1000, [.line(says, .title, Paper.quiet)])
                    .at(Point(x: Place.margin, y: top + above + 2 * line + 32 * Points.film), anchor: .topLeading)
                    .offset(Motion.rises(from + 0.9)).opacity(Motion.seen(from + 0.9))
            }
        }
    }

    /// The stroke, drawn from its start as a hand would.
    private func marker(_ width: Double, _ size: Double) -> some Element {
        let (over, high) = (0.16 * size, 0.82 * size)
        let wide = width + 2 * over
        let corners = stroke.map { corner in
            let x = corner.inset * size
            return "\(corner.start ? x : wide - x) \(corner.down * high)"
        }
        let box = Canvas.box(wide, high)
        return Ground(size: box) {
            Path("M" + corners.joined(separator: "L") + "Z", in: box).fill(Paper.yellow).size(box).at(Point(x: wide / 2, y: high / 2))
        }
        .mask {
            Rectangle().size(Canvas.box(wide, high * 2))
                .at(
                    Track(Point(x: -wide / 2, y: high / 2)).hold(until: Motion.at(from + 0.65))
                        .slowInOut(to: Point(x: wide / 2, y: high / 2), over: .seconds(0.5)))
        }
    }
}

/// A product as anyone has one, and what's new in it.
struct Product: Element {
    let from: Double

    var body: some Element {
        let size = Canvas.box(620, 560)
        Ground(size: size) {
            RoundedRectangle(cornerRadius: 36).size(size).fill(.white)
                .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.12), radius: 30, y: 18).at(Point(x: 310, y: 280))
            Circle().size(Canvas.box(64, 64)).fill(Paper.edge).at(Point(x: 80, y: 80))
            bar(200, 24, Point(x: 136, y: 64))
            bar(120, 16, Point(x: 136, y: 98))
            bar(524, 24, Point(x: 48, y: 184))
            bar(524, 24, Point(x: 48, y: 224))
            bar(340, 24, Point(x: 48, y: 264))
            for (place, thing) in Thing.allCases.enumerated() {
                let middle = Point(x: 48 + 78 + 184 * Double(place), y: 434)
                RoundedRectangle(cornerRadius: 28).size(Canvas.box(156, 156)).fill(Paper.ground).at(middle)
                ThingMark(thing: thing).scale(Motion.pops(from + 1.3 + 0.35 * Double(place))).at(middle)
            }
        }
        .offset(Motion.rises(from, by: 60)).opacity(Motion.seen(from))
    }

    private func bar(_ width: Double, _ height: Double, _ at: Point) -> some Element {
        RoundedRectangle(cornerRadius: Distance(clamping: height / 2)).size(Canvas.box(width, height)).fill(Paper.edge)
            .opacity(0.6).at(at, anchor: .leading)
    }
}

/// A Mac with the app on it, and the server that's in the app.
private struct Computer: Element {
    let look: Look
    let sky: VideoAsset

    var body: some Element {
        Ground(size: Canvas.size) {
            MacBook {
                Rectangle().fill(sky).size(Canvas.box(1244, 700)).at(Point(x: 560, y: 350))
                Ground(size: AppWindow.size) {
                    AppWindow(look: look, isLive: false).at(Point(x: 500, y: 352))
                    for (place, color) in [0xff5f57, 0xfebc2e, 0x28c840].enumerated() {
                        Circle().size(Canvas.box(13, 13)).fill(Color(sRGB: UInt32(color)))
                            .at(Point(x: 26 + 21 * Double(place), y: 18))
                    }
                }
                .mask { RoundedRectangle(cornerRadius: 18) }.scale(0.82).at(Point(x: 445, y: 350))
                Ground(size: Canvas.box(210, 300)) {
                    RoundedRectangle(cornerRadius: 18).size(Canvas.box(210, 300)).fill(Paper.ink).at(Point(x: 105, y: 150))
                    look.set("Turgai server", .small, Points.film, .white).at(Point(x: 105, y: 250))
                }
                .scale(Motion.pops(Part.mac + 0.8)).at(Point(x: 985, y: 350))
                Line(from: Placement(Point(x: 855, y: 350)), to: Placement(Point(x: 880, y: 350))).stroke(Paper.ink, width: 6)
                    .trim(to: Track(0).hold(until: Motion.at(Part.mac + 1.3)).slowInOut(to: 1, over: .seconds(0.3)))
            }
            .scale(.constant(Scale(clamping: Place.macScale))).opacity(Motion.seen(Part.mac - 0.3, Part.server, over: 0.1)).at(Place.mac)
        }
    }
}

/// The server, once it's there, with Turgai on its chip, and its link to the app.
private struct Stage: Element {
    let look: Look
    let bird: String

    var body: some Element {
        let (starts, comes) = (Part.server, Part.server + 0.35)
        let chip = Point(x: Place.chip.x, y: Place.chip.y)
        let from = Point(x: Place.server.x, y: Place.server.y - 40)
        Ground(size: Canvas.size) {
            Line(from: Placement(Place.link.from), to: Placement(Place.link.to)).stroke(Paper.edge, width: 6)
                .trim(to: Track(0).hold(until: Motion.at(starts + 3.6)).slowInOut(to: 1, over: .seconds(0.4))
                        .hold(until: Motion.at(Several.steps - 0.2)).slowInOut(to: 0, over: .seconds(0.2)))
                .opacity(present)
            Pi().scale(Several.among(Track(Scale(clamping: Place.piScale)), Scale(clamping: Place.piAmongScale)))
                .at(
                    Several.among(
                        Track(Point(x: Place.pi.x, y: 1300)).hold(until: Motion.at(comes)).slowOut(to: Place.pi, over: .seconds(0.7)),
                        Place.piAmong))
                .opacity(present)
            for (color, shown) in [
                (Color(sRGB: 0xffffff), Motion.seen(Part.mac + 1.0, starts + 0.1)), (
                    Paper.ink,
                    Motion.seen(starts + 0.1).hold(until: Motion.at(Outage.stops)).linear(to: 0.15, over: .seconds(0.15))
                        .hold(until: Motion.at(Outage.returns)).slowInOut(to: 1, over: .seconds(0.3))
                        .hold(until: Motion.at(Part.why)).linear(to: 0, over: .seconds(0.3))
                ),
            ] {
                Bird(path: bird, color: color, side: 130)
                    .at(
                        Several.among(
                            Track(from).hold(until: Motion.at(starts))
                                .move(to: chip, through: Point(x: 760, y: 440), over: .seconds(1.05), .slowInOut),
                            Place.chipAmong)
                    )
                    .scale(
                        Several.among(
                            Track<Scale>(1).hold(until: Motion.at(starts)).slowInOut(to: 0.53, over: .seconds(1.05)), 0.371))
                    .opacity(shown)
            }
            look.set("Raspberry Pi", .small, Points.film, Paper.ink)
                .at(
                    Several.among(
                        Track(Point(x: Place.margin, y: 964)),
                        Point(x: Several.middle(0) - look.width("Raspberry Pi", .small, Points.film) / 2, y: 964)),
                    anchor: .leading
                )
                .offset(Motion.rises(starts + 1.2))
                .opacity(
                    Motion.seen(starts + 1.2, Outage.stops).hold(until: Motion.at(Outage.returns)).linear(to: 1, over: .seconds(0.3))
                        .hold(until: Motion.at(Part.why)).linear(to: 0, over: .seconds(0.3)))
            look.set("No power", .small, Points.film, Paper.signal).at(Point(x: Place.margin, y: 964), anchor: .leading)
                .opacity(Motion.seen(Outage.stops + 0.2, Outage.returns - 0.3, over: 0.2))
        }
    }

    /// It's hardly there without power, and gone after the last of it.
    private var present: Track<Opacity> {
        Outage.alive(Outage.stops, Outage.returns, low: 0.25).hold(until: Motion.at(Part.why)).slowInOut(to: 0, over: .seconds(0.3))
    }
}

/// The machines beside the Pi, seen from further back, all of them one Turgai: they come one after another, each object
/// gets one of its own, and they still tell each other what they did on one.
private struct Machines: Element {
    let look: Look
    let bird: String

    var body: some Element {
        Ground(size: Canvas.size) {
            // Each is linked to the one before it, and the last to the app.
            for (place, gap) in [(332.0, 396.0), (632, 688), (940, 996), (1172, 1346)].enumerated() {
                Line(from: Placement(Point(x: gap.0, y: 856)), to: Placement(Point(x: gap.1, y: 856)))
                    .stroke(Paper.edge, width: 6)
                    .trim(
                        to: Track(0).hold(until: Motion.at(place < 3 ? Several.comes(place) + 0.4 : Several.comes(3)))
                            .slowInOut(to: 1, over: .seconds(0.35))
                    )
                    .opacity(Motion.until(Part.why))
            }
            machine(1, "Raspberry Pi") {
                Pi().scale(.constant(Scale(clamping: Place.piAmongScale))).at(Point(x: Several.middle(1), y: 856))
                mark(Point(x: Several.middle(1) - 43, y: 854))
            }
            machine(2, "Mac") {
                MacBook {
                    Rectangle().size(Canvas.box(1120, 700)).fill(Paper.ground).at(Point(x: 560, y: 350))
                }
                .scale(0.2).at(Point(x: Several.middle(2), y: 852))
                mark(Point(x: Several.middle(2), y: 852))
            }
            machine(3, "Cloud server") {
                // The site's servers, as high as the machines beside them.
                for block in 0..<3 {
                    Block(
                        size: Canvas.box(164, 44), corner: 12, front: Track(Paper.edge), back: Track(Color(sRGB: 0xc9c4b8))
                    )
                    .at(Point(x: Several.middle(3), y: 910 - 51 * Double(block)))
                }
                mark(Point(x: Several.middle(3), y: 808), side: 36)
            }
            told(from: 2, to: 3, at: Several.talks, color: Paper.yellow)
            told(from: 3, to: 1, at: Several.talks + 0.8, color: Paper.cobalt)
        }
    }

    private func machine<Content: Element>(
        _ place: Int, _ name: String, @ElementBuilder _ content: @escaping () -> Content
    ) -> some Element {
        let comes = Several.comes(place - 1)
        return Ground(size: Canvas.size) {
            content()
            look.set(name, .small, Points.film, Paper.ink).at(Point(x: Several.middle(place), y: 964))
        }
        .opacity(Motion.seen(comes, Part.why, over: 0.25))
        .at(Track(Point(x: 960, y: 760)).hold(until: Motion.at(comes)).slowOut(to: Canvas.middle, over: .seconds(0.6)))
    }

    /// Turgai's sign: it runs on each of them.
    private func mark(_ at: Point, side: Double = 48) -> some Element { Bird(path: bird, color: Paper.ink, side: side).at(at) }

    /// What one tells another, over the machines between them, as it did on one.
    private func told(from: Int, to: Int, at time: Double, color: Color) -> some Element {
        let (start, end) = (Several.seat(from), Several.seat(to))
        let (out, into) = (Point(x: start.x, y: start.y - 48), Point(x: end.x, y: end.y - 48))
        let over = Point(x: (start.x + end.x) / 2, y: 540 - 0.08 * abs(end.x - start.x))
        return Ground(size: Canvas.size) {
            Line(from: Placement(out), through: Placement(over), to: Placement(into)).stroke(color, width: 7)
                .trim(to: Track(0).hold(until: Motion.at(time)).slowInOut(to: 1, over: .seconds(0.8)))
            Circle().size(Canvas.box(24, 24)).fill(Paper.ink)
                .at(Track(out).hold(until: Motion.at(time)).move(to: into, through: over, over: .seconds(0.8), .slowInOut))
        }
        .opacity(Motion.seen(time - 0.05, time + 1.1, over: 0.1)).at(Canvas.middle)
    }
}

/// What the agent writes, out of it and over the server: its code, checked, then as small as the object it is.
private struct Code: Element {
    /// The first thing asked for is the one whose code is seen.
    private let making = Making(.todo)
    private let code = [
        "actor ToDo: Page {", "    var items: [String] = []", "    func add(_ item: String) { … }",
        "    var layout: Layout { … }", "}",
    ]

    let look: Look
    let typeface: Typeface

    var body: some Element {
        let (opens, lives) = (Motion.at(making.writes), Motion.at(making.lives))
        let tall = 64 + 31 * Double(code.count)
        let middle = Point(x: Place.margin + 356, y: 272 + tall / 2)
        let gone = Track<Opacity>(1).hold(until: lives).linear(to: 0, over: .seconds(0.15))
        Ground(size: Canvas.size) {
            RoundedRectangle(
                cornerRadius: Track<Distance>(20).hold(until: lives).slowInOut(to: making.thing.corner, over: .seconds(0.45))
            )
            .size(
                Track(Canvas.box(60, 40)).hold(until: opens).slowOut(to: Canvas.box(712, tall), over: .seconds(0.4))
                    .hold(until: lives).slowInOut(to: Canvas.box(104, 104), over: .seconds(0.45))
            )
            .fill(Track(Paper.ink).hold(until: lives).slowInOut(to: making.thing.color, over: .seconds(0.45)))
            .at(
                Track(Place.agent).hold(until: opens).slowOut(to: middle, over: .seconds(0.4))
                    .hold(until: lives).slowInOut(to: making.thing.slot, over: .seconds(0.45))
            )
            .opacity(
                Track<Opacity>(0).hold(until: opens).linear(to: 1, over: .seconds(0.12))
                    .hold(until: Motion.at(making.lives + 0.5)).linear(to: 0, over: .seconds(0.05)))
            Ground(size: Canvas.box(712, tall)) {
                Ground(size: Canvas.box(712, tall)) {
                    for (place, line) in code.enumerated() {
                        Text(line).font(.custom(typeface, size: 21)).color(Color(sRGB: 0xf2f5f7))
                            .reveal(by: .words, written(place)).at(Point(x: 32, y: 47.5 + 31 * Double(place)), anchor: .leading)
                    }
                }
                .at(Point(x: 356, y: tall / 2))
                Ground(size: Canvas.box(170, 44)) {
                    Capsule().size(Canvas.box(170, 44)).fill(Paper.green).at(Point(x: 85, y: 22))
                    Icon(path: Icon.check, color: Color(sRGB: 0xffffff), width: 3, side: 24).at(Point(x: 32, y: 22))
                    look.set("Checked", .small, 1.7, .white).at(Point(x: 54, y: 22), anchor: .leading)
                }
                .scale(Motion.pops(making.checks)).at(Point(x: 603, y: tall - 46))
            }
            .at(middle).opacity(gone)
        }
    }

    /// Its lines one after another, all there by the time it's checked.
    private func written(_ place: Int) -> Track<Double> {
        let each = (making.checks - making.writes - 0.5) / Double(code.count)
        return Track(0).hold(until: Motion.at(making.writes + 0.35 + each * Double(place))).linear(to: 1, over: .seconds(each))
    }
}

/// The objects as they live on the server, and what goes between them.
private struct Marks: Element {
    let look: Look

    var body: some Element {
        Ground(size: Canvas.size) {
            for thing in Thing.allCases {
                let shows = Making(thing).shows
                Ground(size: Canvas.box(104, 104)) {
                    if thing != .gym {
                        RoundedRectangle(cornerRadius: thing.corner).size(Canvas.box(104, 104)).fill(Paper.edge)
                            .at(Point(x: 52, y: 52)).opacity(Motion.until(Part.gym))
                    }
                    ThingMark(thing: thing).at(Point(x: 52, y: 52))
                        .opacity(
                            thing == .gym ? Track(1)
                                : Outage.alive(Outage.stops, Outage.back(thing.rawValue + 1))
                                    .hold(until: Motion.at(thing == .weather ? Rain.rains : Part.end)).linear(to: 0, over: .seconds(0.3)))
                    if thing == .weather {
                        RainMark().opacity(Motion.seen(Rain.rains, over: 0.3)).at(Point(x: 52, y: 52))
                    }
                }
                .scale(Several.among(beat(thing), Scale(clamping: Several.scale)))
                .opacity(
                    Track<Opacity>(0).hold(until: Motion.at(shows)).linear(to: 1, over: .seconds(0.05))
                        .hold(until: Motion.at(Part.why)).linear(to: 0, over: .seconds(0.05))
                )
                .at(Several.goes(comes(thing), from: thing.slot, thing.rawValue + 1))
                look.set(thing.name, .small, Points.film, Paper.ink).at(Several.names(thing.slot, thing.rawValue + 1))
                    .opacity(Motion.seen(shows, Part.why))
            }
            told(from: .weather, to: .gym, at: Rain.tells, color: Paper.yellow)
            told(from: .gym, to: .todo, at: Rain.asks, color: Paper.cobalt)
        }
    }

    /// The first is where its code was; the others come out of the agent, which makes them, over those
    /// already there.
    private func comes(_ thing: Thing) -> Track<Point> {
        guard thing != .todo else { return Track(thing.slot) }
        return Track(Place.agent).hold(until: Motion.at(Making(thing).shows))
            .move(
                to: thing.slot, through: Point(x: (Place.agent.x + thing.slot.x) / 2, y: 400), over: .seconds(0.6), .slowInOut)
    }

    /// It answers what it's told with a beat.
    private func beat(_ thing: Thing) -> Track<Scale> {
        let told: Double =
            switch thing {
            case .weather: Rain.rains
            case .gym: Rain.gym
            case .todo: Rain.packs
            }
        return (thing == .todo ? Track<Scale>(1) : Motion.pops(Making(thing).shows)).hold(until: Motion.at(told)).slowOut(to: 1.18, over: .seconds(0.16))
            .spring(to: 1, over: .seconds(0.5), bounce: 0.4)
    }

    private func told(from: Thing, to: Thing, at time: Double, color: Color) -> some Element {
        let (start, end) = (Point(x: from.slot.x, y: 500), Point(x: to.slot.x, y: 500))
        let over = Point(x: (start.x + end.x) / 2, y: from == .gym ? 370 : 420)
        return Ground(size: Canvas.size) {
            Line(from: Placement(start), through: Placement(over), to: Placement(end)).stroke(color, width: 7)
                .trim(to: Track(0).hold(until: Motion.at(time)).slowInOut(to: 1, over: .seconds(0.8)))
            Circle().size(Canvas.box(26, 26)).fill(Paper.ink)
                .at(Track(start).hold(until: Motion.at(time)).move(to: end, through: over, over: .seconds(0.8), .slowInOut))
        }
        .opacity(Motion.seen(time - 0.05, time + 1.0, over: 0.1)).at(Canvas.middle)
    }
}

/// What the objects have saved, over each: it's written down as they change, stays when they go, and is what they're back from.
private struct Saved: Element {
    let look: Look

    var body: some Element {
        let (from, to) = (Outage.saves, Part.gym)
        Ground(size: Canvas.size) {
            RoundedRectangle(cornerRadius: 22).size(Canvas.box(496, 160)).fill(.white)
                .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.12), radius: 16, y: 8).at(Point(x: 344, y: 352))
            look.set("SAVED", .sign, Points.film, Paper.quiet).at(Point(x: 120, y: 316), anchor: .leading)
            chip("Mon, Thu", 0, Paper.ink, .white).opacity(Motion.seen(from + 0.3))
            chip("2 left", 1, Paper.signal, .white).opacity(Motion.seen(from + 0.45, Outage.ticks + 0.2, over: 0.2))
            chip("1 left", 1, Paper.signal, .white).opacity(Motion.seen(Outage.ticks + 0.4, over: 0.2))
                .scale(
                    Track<Scale>(1).hold(until: Motion.at(Outage.ticks + 0.4)).slowOut(to: 1.15, over: .seconds(0.15))
                        .slowOut(to: 1, over: .seconds(0.25)))
            chip("6 °C", 2, Paper.yellow, Paper.ink).opacity(Motion.seen(from + 0.6))
            // A change goes up to be saved; then what's saved comes down, and the object is as it was.
            passes(1, at: Outage.ticks, up: true)
            for place in 0..<3 { passes(place, at: Outage.back(place) - 0.4, up: false) }
        }
        .opacity(Motion.seen(from, to)).at(Canvas.middle)
    }

    private func chip(_ text: String, _ place: Int, _ color: Color, _ ink: Color) -> some Element {
        Ground(size: Canvas.box(144, 56)) {
            RoundedRectangle(cornerRadius: 10).size(Canvas.box(144, 56)).fill(color).at(Point(x: 72, y: 28))
            look.set(text, .small, Points.film, ink).at(Point(x: 72, y: 28))
        }
        .at(Point(x: Self.chip(place), y: 380))
    }

    private static func chip(_ place: Int) -> Double { 192 + 152 * Double(place) }

    private func passes(_ place: Int, at time: Double, up: Bool) -> some Element {
        let (high, low) = (Point(x: Self.chip(place), y: 420), Point(x: 148 + 168 * Double(place), y: 528))
        return Circle().size(Canvas.box(22, 22)).fill(Paper.ink).opacity(Motion.seen(time, time + 0.36, over: 0.08))
            .at(Track(up ? low : high).hold(until: Motion.at(time)).slowInOut(to: up ? high : low, over: .seconds(0.42)))
    }
}

/// What goes between the app and the server: a message there, and the answer back.
private struct Couriers: Element {
    var body: some Element {
        let (server, app) = Place.link
        Ground(size: Canvas.size) {
            for time in [Meeting.told, Meeting.asked] {
                dot(app, server, time + 0.1, Color(sRGB: 0xe0aa1c))
                dot(server, app, (time == Meeting.told ? Meeting.knows : Meeting.answers) - 0.45, Paper.cobalt)
            }
            dot(app, server, Outage.ticks - 0.45, Color(sRGB: 0xe0aa1c))
            for thing in Thing.allCases {
                let making = Making(thing)
                dot(app, server, making.sends + 0.05, Color(sRGB: 0xe0aa1c))
                dot(server, app, making.lives, Paper.cobalt)
            }
        }
    }

    private func dot(_ from: Point, _ to: Point, _ time: Double, _ color: Color) -> some Element {
        Circle().size(Canvas.box(24, 24)).fill(color).opacity(Motion.seen(time, time + 0.45, over: 0.1))
            .at(Track(from).hold(until: Motion.at(time)).slowInOut(to: to, over: .seconds(0.5)))
    }
}

/// The iPhone Duo: closed while it connects, then open, with room for the pages beside the conversation.
private struct Handset: Element {
    let look: Look

    var body: some Element {
        Ground(size: Canvas.size) {
            Duo(opens: Part.server + 3.1) {
                Connecting(look: look).at(Point(x: 560, y: 394))
            } inner: {
                AppWindow(look: look, isLive: true).scale(1.12).at(Point(x: 560, y: 394))
            }
            .scale(Several.among(Track(Scale(clamping: Place.duoScale)), Scale(clamping: Place.duoAmongScale)))
            .at(
                Several.among(
                    Track(Point(x: Place.duo.x, y: 1700)).hold(until: Motion.at(Part.server + 0.35))
                        .slowOut(to: Place.duo, over: .seconds(0.8)),
                    Place.duoAmong
                )
                    .hold(until: Motion.at(Part.why)).slowIn(to: Point(x: 2600, y: Place.duo.y), over: .seconds(0.55)))
        }
    }
}

/// The app's first screen: the server's address, and the way in.
private struct Connecting: Element {
    let look: Look

    var body: some Element {
        let theme = look.theme
        let points = 1.7
        let joins = Part.server + 2.0
        Ground(size: Canvas.box(410, 658)) {
            Rectangle().size(Canvas.box(410, 658)).fill(Color(sRGB: 0xf4f4f5)).scale(3).at(Point(x: 205, y: 329))
            look.set("turgai", .hero, 1.2).at(Point(x: 205, y: 190))
            look.set("Your server’s address", .small, points, theme.quiet).at(Point(x: 10, y: 317), anchor: .leading)
            RoundedRectangle(cornerRadius: 14).size(Canvas.box(390, 68)).fill(theme.surface).at(Point(x: 205, y: 376))
            RoundedRectangle(cornerRadius: 14).size(Canvas.box(390, 68)).stroke(theme.fieldEdge, width: 1.5).at(Point(x: 205, y: 376))
            look.set("raspberrypi.local:3333", .text, points).at(Point(x: 32, y: 376), anchor: .leading)
            RoundedRectangle(cornerRadius: 14).size(Canvas.box(390, 68))
                .fill(Track(theme.blue).hold(until: Motion.at(joins + 0.6)).linear(to: Paper.green, over: .seconds(0.25)))
                .scale(
                    Track<Scale>(1).hold(until: Motion.at(joins)).slowOut(to: 0.95, over: .seconds(0.1))
                        .slowOut(to: 1, over: .seconds(0.15))
                )
                .at(Point(x: 205, y: 485))
            look.set("Connect", .text, points, .white).at(Point(x: 205, y: 485)).opacity(Motion.until(joins + 0.6, over: 0.15))
            look.set("Connected", .text, points, .white).at(Point(x: 205, y: 485)).opacity(Motion.seen(joins + 0.7, over: 0.2))
        }
    }
}

/// Something made, on its own: as the apps of today are, then as Turgai's things are, knowing the others and changed by
/// asking, and last as a widget on the concept's phone, where it is what it was all along.
private struct Island: Element {
    static let size = Canvas.box(544, 400)
    /// Where the row of three is.
    static let row = 548.0
    /// When it goes to the phone, and is there.
    static let goes = Film.Part.concept + 0.4
    static let lands = goes + 1.0
    /// When the change asked for is sent, and is made.
    static let asks = Film.Part.shaped + 1.1
    static let changes = asks + 0.8

    let look: Look
    let thing: Thing

    @ElementBuilder static func all(look: Look) -> some Element {
        for thing in Thing.allCases { Island(look: look, thing: thing).at(Canvas.middle) }
        News(look: look).at(Canvas.middle)
    }

    /// Its place in the row, in the order the news goes.
    static func place(_ thing: Thing) -> Double {
        switch thing {
        case .weather: 0
        case .gym: 1
        case .todo: 2
        }
    }
    /// Its middle: apart from the others, or beside them.
    static func middle(_ thing: Thing, apart: Bool) -> Point {
        Point(x: Place.margin + size.width.points / 2 + place(thing) * (size.width.points + (apart ? 48 : 24)), y: row)
    }

    /// When it hears of the rain.
    private var hears: Double { News.rains + 0.6 * Self.place(thing) }

    var body: some Element {
        let widget = BoardConcept.widget(thing)
        let (apart, beside) = (Self.middle(thing, apart: true), Self.middle(thing, apart: false))
        let comes = Part.why + 0.6
        let (width, height) = (Self.size.width.points, Self.size.height.points)
        // Where its sign is on it.
        let sign = Point(x: 48 + 52 - width / 2, y: 48 + 52 - height / 2)
        let landed = ConceptPhone.onScreen(widget.middle)
        let shown = Canvas.box(widget.size.width.points * ConceptPhone.scale, widget.size.height.points * ConceptPhone.scale)
        Ground(size: Canvas.size) {
            RoundedRectangle(
                cornerRadius: Track<Distance>(36).hold(until: Motion.at(Self.goes))
                    .slowInOut(to: Distance(clamping: 19 * ConceptPhone.scale), over: .seconds(0.9))
            )
            .size(Track(Self.size).hold(until: Motion.at(Self.goes)).slowInOut(to: shown, over: .seconds(0.9)))
            .fill(Track(Color(sRGB: 0xffffff)).hold(until: Motion.at(Self.goes)).slowInOut(to: thing.color, over: .seconds(0.5)))
            .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.1), radius: 24, y: 12)
            .at(
                Track(apart).hold(until: Motion.at(Part.knows + 0.3)).slowInOut(to: beside, over: .seconds(0.7))
                    .hold(until: Motion.at(Self.goes)).slowInOut(to: landed, over: .seconds(0.9))
            )
            .opacity(Motion.seen(comes, Self.lands + 0.25))
            Ground(size: Self.size) { says }
                .at(
                    Track(apart).hold(until: Motion.at(Part.knows + 0.3)).slowInOut(to: beside, over: .seconds(0.7))
                )
                .opacity(Motion.seen(comes + 0.3, Self.goes - 0.1))
            Ground(size: Canvas.box(104, 104)) {
                ThingMark(thing: thing).at(Point(x: 52, y: 52))
                if thing == .weather { RainMark().at(Point(x: 52, y: 52)) }
            }
            .scale(
                Track(Scale(clamping: Several.scale)).hold(until: Motion.at(Part.why + 0.05)).slowInOut(to: 1, over: .seconds(0.8))
            )
            .opacity(
                Track<Opacity>(0).hold(until: Motion.at(Part.why)).linear(to: 1, over: .seconds(0.05))
                    .hold(until: Motion.at(Self.goes)).linear(to: 0, over: .seconds(0.35)))
            .at(
                Track(Several.seat(thing.rawValue + 1)).hold(until: Motion.at(Part.why + 0.05))
                    .slowInOut(to: Point(x: apart.x + sign.x, y: apart.y + sign.y), over: .seconds(0.8))
                    .hold(until: Motion.at(Part.knows + 0.3))
                    .slowInOut(to: Point(x: beside.x + sign.x, y: beside.y + sign.y), over: .seconds(0.7)))
        }
    }

    /// What it knows, under its sign: first only its own, then what the others told it.
    @ElementBuilder private var says: some Element {
        switch thing {
        case .weather: told("Rain", "4 °C in Munich")
        case .gym:
            told("Run", "Outside, as planned").opacity(Motion.until(hears, over: 0.2))
            told("Strength", "Indoors").opacity(Motion.seen(hears + 0.25, Self.changes, over: 0.25))
            told("Yoga", "Indoors").opacity(Motion.seen(Self.changes + 0.3, over: 0.25))
        case .todo:
            told("1 left", "Water the plants").opacity(Motion.until(hears, over: 0.2))
            told("2 left", "Pack gym bag").opacity(Motion.seen(hears + 0.25, over: 0.25))
        }
    }

    private func told(_ value: String, _ line: String) -> some Element {
        Ground(size: Self.size) {
            Lettering(
                look, Points.film, width: 448, [.line(value, .headline, Paper.ink), .room(4), .line(line, .text, Paper.quiet)]
            )
            .at(Point(x: 48, y: Self.size.height.points - 48), anchor: .bottomLeading)
        }
        .at(Point(x: Self.size.width.points / 2, y: Self.size.height.points / 2))
    }
}

/// What goes from one thing to the next once they know each other, and what's asked of one of them.
private struct News: Element {
    static let rains = Film.Part.knows + 1.1
    let look: Look

    var body: some Element {
        let ask = "Make it yoga"
        let width = look.width(ask, .text, Points.film) + 48
        Ground(size: Canvas.size) {
            goes(from: .weather, to: .gym, at: Self.rains + 0.1, color: Paper.yellow)
            goes(from: .gym, to: .todo, at: Self.rains + 0.7, color: Paper.cobalt)
            Ground(size: Canvas.box(width, 80)) {
                RoundedRectangle(cornerRadius: 6).size(Canvas.box(width, 80)).fill(look.theme.yours).rotation(.degrees(-0.8))
                    .at(Point(x: width / 2, y: 40))
                look.set(ask, .text, Points.film, Theme.onYellow).at(Point(x: 24, y: 40), anchor: .leading)
            }
            .offset(Motion.rises(Island.asks)).opacity(Motion.seen(Island.asks, Part.concept))
            .at(Point(x: Island.middle(.gym, apart: false).x, y: Island.row + 200 + 48 + 40))
        }
    }

    private func goes(from: Thing, to: Thing, at time: Double, color: Color) -> some Element {
        // From one's sign to the next's, at the height of their middles.
        let y = Island.row - 200 + 100
        let left = { (thing: Thing) in Island.middle(thing, apart: false).x - Island.size.width.points / 2 + 48 }
        let (start, end) = (Point(x: left(from) + 104 + 16, y: y), Point(x: left(to) - 16, y: y))
        return Ground(size: Canvas.size) {
            Line(from: Placement(start), to: Placement(end)).stroke(color, width: 6)
                .trim(to: Track(0).hold(until: Motion.at(time)).slowInOut(to: 1, over: .seconds(0.7)))
            Circle().size(Canvas.box(24, 24)).fill(Paper.ink)
                .at(Track(start).hold(until: Motion.at(time)).slowInOut(to: end, over: .seconds(0.7)))
                .opacity(Motion.seen(time, time + 0.65, over: 0.1))
        }
        .opacity(Motion.seen(time - 0.05, Part.concept, over: 0.05)).at(Canvas.middle)
    }
}

/// The concept's devices, with the same three objects on each: the phone they land on, then the others.
private struct ConceptDevices: Element {
    let look: Look
    let clock: Typeface
    let photos: Photos

    var body: some Element {
        let next = Part.everywhere + 0.2
        Ground(size: Canvas.size) {
            Tablet(look: look, clock: clock, photos: photos, from: next + 0.6).scale(0.66)
                .at(comes(Point(x: Place.margin + 400, y: 709), next))
            HomeScreen(look: look, from: next + 1.0).at(comes(Point(x: 1111, y: 817), next + 0.4))
            ConceptPhone(look: look, photos: photos, lands: Island.lands, stays: Island.lands + 0.5).scale(.constant(Scale(clamping: ConceptPhone.scale)))
                .at(comes(ConceptPhone.place, Island.goes))
        }
        .opacity(Motion.until(Part.end + 1))
    }

    private func comes(_ to: Point, _ time: Double) -> Track<Point> {
        Track(Point(x: to.x, y: to.y + 1150)).hold(until: Motion.at(time)).slowOut(to: to, over: .seconds(0.9))
    }
}

/// The concept's tablet: the same Board beside its photo, and the time, which leads from margin to margin.
struct Tablet: Element {
    let look: Look
    let clock: Typeface
    let photos: Photos
    let from: Double

    /// The clock's digits, as big as fills the room beside the Board.
    private var time: Font {
        let font = { (size: Double) in Font.custom(clock, size: Distance(clamping: size)).tracking(-0.05) }
        let line = CTLineCreateWithAttributedString(
            CFAttributedStringCreate(nil, "16:42" as CFString, Font.attributes(font(100).coreText, tracking: -5)))
        return font(100 * 634 / (CTLineGetTypographicBounds(line, nil, nil, nil) + 5))
    }

    var body: some Element {
        let size = Canvas.box(1180, 800)
        Ground(size: size) {
            RoundedRectangle(cornerRadius: 46).size(Canvas.box(1212, 832)).fill(Color(sRGB: 0x0b1014))
                .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.3), radius: 44, y: 34).at(Point(x: 590, y: 400))
            Ground(size: size) {
                Rectangle().fill(photos.mountains).size(size).at(Point(x: 590, y: 400))
                Ground(size: Canvas.box(450, 800)) {
                    BoardConcept(look: look, photos: photos, stays: from).scale(1.2).at(Point(x: 225, y: 400))
                }
                .at(Point(x: 225, y: 400))
                // The colour the concept measured for a clock on this photo.
                Text("16:42").font(time).color(Color(sRGB: 0x10171b)).at(Point(x: 815, y: 200))
            }
            .mask { RoundedRectangle(cornerRadius: 32) }.at(Point(x: 590, y: 400))
        }
    }
}

/// The concept's home device: one object, to be read across a room.
struct HomeScreen: Element {
    let look: Look
    let from: Double

    var body: some Element {
        Ground(size: Canvas.box(310, 310)) {
            RoundedRectangle(cornerRadius: 44).size(Canvas.box(334, 334)).fill(Color(sRGB: 0xd6d0c5))
                .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.3), radius: 34, y: 26).at(Point(x: 155, y: 155))
            RoundedRectangle(cornerRadius: 34).size(Canvas.box(310, 310)).fill(Paper.cobalt).at(Point(x: 155, y: 155))
            Ground(size: Canvas.box(310, 310)) {
                look.set("GYM", .sign, Points.home, .white).at(Point(x: 28, y: 42), anchor: .leading)
                Icon(path: Icon.dumbbell, color: .white, width: 5, side: 60).at(Point(x: 252, y: 58))
                Lettering(
                    look, Points.home, width: 260,
                    [.line("Strength", .headline, .white), .room(4), .line("Indoors", .small, .white)]
                )
                .at(Point(x: 28, y: 284), anchor: .bottomLeading)
            }
            .opacity(Motion.seen(from)).at(Point(x: 155, y: 155))
        }
    }
}

/// The promise, set as the opening is, with the small bird in all its room; then the name in its sky again.
private struct Ending: Element {
    let look: Look
    let sky: VideoAsset
    let bird: String

    var body: some Element {
        let says = Part.end + 0.4
        Ground(size: Canvas.size) {
            Ground(size: Canvas.size) {
                Rectangle().size(Canvas.size).fill(Paper.ground).at(Canvas.middle)
            }
            .opacity(Motion.seen(Part.end, over: 0.4)).at(Canvas.middle)
            Poster(
                look: look, label: nil, first: "Small bird.", marked: "Big possibilities.", stroke: Poster.possibilities,
                says: "Build with the models you choose.\nRun Turgai where you choose.", from: says
            )
            .at(Canvas.middle)
            Bird(path: bird, color: Paper.ink, side: 240)
                .at(
                    Track(Point(x: 1380, y: 860)).hold(until: Motion.at(says)).slowOut(to: Point(x: 1600, y: 400), over: .seconds(1.3))
                )
                .opacity(Motion.seen(says, over: 0.4))
            look.set("turg.ai · early alpha", .small, Points.film, Paper.quiet)
                .at(Point(x: Place.margin, y: 964), anchor: .leading).opacity(Motion.seen(says + 1.4))
            Run(from: Motion.at(Part.sky)) {
                NameInSky(look: look, sky: sky, from: 0.5)
                    .at(Track(Point(x: 960, y: -540)).slowInOut(to: Canvas.middle, over: .seconds(0.9)))
            }
        }
    }
}
