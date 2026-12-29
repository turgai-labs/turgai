import BlinkCoreText
import BlinkVideo
import Foundation

/// The film's canvas, and sizes on it.
enum Canvas {
    static let size = Size(width: 1920, height: 1080)
    static let middle = Point(x: 960, y: 540)

    static func box(_ width: Double, _ height: Double) -> Size {
        Size(width: Distance(clamping: width), height: Distance(clamping: height))
    }
}

/// How things in the film come and go, by its seconds.
enum Motion {
    static func at(_ time: Double) -> Cue { Cue("at \(time)", at: .seconds(time)) }

    /// There from a moment, and gone after another.
    static func seen(_ from: Double, _ to: Double? = nil, over length: Double = 0.4) -> Track<Opacity> {
        let come = Track<Opacity>(0).hold(until: at(from)).slowInOut(to: 1, over: .seconds(length))
        guard let to else { return come }
        return come.hold(until: at(to)).slowInOut(to: 0, over: .seconds(0.3))
    }

    /// There at the start, and gone after a moment.
    static func until(_ to: Double, over length: Double = 0.3) -> Track<Opacity> {
        Track<Opacity>(1).hold(until: at(to)).slowInOut(to: 0, over: .seconds(length))
    }

    /// Popping up at a moment.
    static func pops(_ from: Double) -> Track<Scale> {
        Track<Scale>(0).hold(until: at(from)).spring(to: 1, over: .seconds(0.55), bounce: 0.3)
    }

    /// Coming up into its place from a little under it.
    static func rises(_ from: Double, by distance: Double = 28) -> Track<Point> {
        Track(Point(x: 0, y: distance)).hold(until: at(from)).slowOut(to: .zero, over: .seconds(0.55))
    }
}

/// A colour the concept names.
enum Paper {
    static let ground = Color(sRGB: 0xf8f7f2)
    static let edge = Color(sRGB: 0xe2dfd6)
    static let ink = Color(sRGB: 0x182c3b)
    static let quiet = Color(sRGB: 0x5b6873)
    static let yellow = Color(sRGB: 0xffd340)
    static let cobalt = Color(sRGB: 0x3155e7)
    static let signal = Color(sRGB: 0xff5345)
    static let green = Color(sRGB: 0x2fa866)
    static let clear = Color(sRGB: 0xffffff, alpha: 0)
}

/// The three objects the film makes, each in its colour with its sign.
enum Thing: Int, CaseIterable {
    case todo, weather, gym

    var color: Color {
        switch self {
        case .todo: Paper.signal
        case .weather: Paper.yellow
        case .gym: Paper.cobalt
        }
    }
    var sign: Color { self == .weather ? Paper.ink : .white }
    var icon: String {
        switch self {
        case .todo: Icon.check
        case .weather: Icon.sun
        case .gym: Icon.dumbbell
        }
    }
    var name: String {
        switch self {
        case .todo: "To-do"
        case .weather: "Weather"
        case .gym: "Gym"
        }
    }
    var corner: Distance { self == .weather ? 52 : 20 }
    /// Where it lives, over the server, after the agent.
    var slot: Point { Point(x: 316 + 168 * Double(rawValue), y: 566) }
}

/// The skylark, on a square.
struct Bird: Element {
    let path: String
    let color: Color
    let side: Double

    var body: some Element {
        Path(path, in: Size(width: 1024, height: 1024)).fill(color).size(Canvas.box(side, side))
    }
}

/// A Raspberry Pi from above: its pins, its ports, and Turgai on its chip.
struct Pi: Element {
    static let size = Canvas.box(560, 364)

    var body: some Element {
        let metal = Color(sRGB: 0xc9cdd0)
        let dark = Color(sRGB: 0x1d2a26)
        Ground(size: Self.size) {
            RoundedRectangle(cornerRadius: 26).size(Self.size).fill(Paper.green)
                .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.22), radius: 30, y: 22)
                .at(Point(x: 280, y: 182))
            for x in [26.0, 400] {
                for y in [28.0, 336] {
                    Circle().size(Canvas.box(20, 20)).fill(Color(sRGB: 0xe9d9a0)).at(Point(x: x, y: y))
                    Circle().size(Canvas.box(10, 10)).fill(Paper.ground).at(Point(x: x, y: y))
                }
            }
            RoundedRectangle(cornerRadius: 4).size(Canvas.box(330, 34)).fill(dark).at(Point(x: 213, y: 28))
            for pin in 0..<20 {
                for row in 0..<2 {
                    Circle().size(Canvas.box(7, 7)).fill(Color(sRGB: 0xe7c565))
                        .at(Point(x: 61 + 16 * Double(pin), y: 21 + 14 * Double(row)))
                }
            }
            // The chip Turgai runs on, its memory beside it.
            RoundedRectangle(cornerRadius: 10).size(Canvas.box(150, 150)).fill(metal).at(Point(x: 178, y: 178))
            RoundedRectangle(cornerRadius: 6).size(Canvas.box(76, 110)).fill(dark).at(Point(x: 314, y: 160))
            RoundedRectangle(cornerRadius: 4).size(Canvas.box(52, 40)).fill(dark).at(Point(x: 378, y: 280))
            RoundedRectangle(cornerRadius: 4).size(Canvas.box(34, 34)).fill(dark).at(Point(x: 54, y: 176))
            for (y, height) in [(76.0, 76.0), (180, 76), (288, 88)] {
                RoundedRectangle(cornerRadius: 6).size(Canvas.box(120, height)).fill(metal).at(Point(x: 516, y: y))
                RoundedRectangle(cornerRadius: 3).size(Canvas.box(14, height - 22)).fill(Color(sRGB: 0x9aa1a6))
                    .at(Point(x: 562, y: y))
            }
            for (x, width) in [(80.0, 52.0), (180, 44), (256, 44)] {
                RoundedRectangle(cornerRadius: 6).size(Canvas.box(width, 34)).fill(metal).at(Point(x: x, y: 353))
            }
        }
    }
}

/// An iPhone Duo: closed, its outer screen; open, one screen twice as wide.
struct Duo<Outer: Element, Inner: Element>: Element {
    static var screen: Size { Canvas.box(1120, 788) }
    /// When it opens; none when it's open all along.
    let opens: Double?
    @ElementBuilder let outer: () -> Outer
    @ElementBuilder let inner: () -> Inner

    private func wide(_ more: Double, _ height: Double) -> Track<Size> {
        guard let opens else { return Track(Canvas.box(1120 + more, height)) }
        return Track(Canvas.box(560 + more, height)).hold(until: Motion.at(opens))
            .slowInOut(to: Canvas.box(1120 + more, height), over: .seconds(0.8))
    }

    var body: some Element {
        let middle = Point(x: 560, y: 394)
        Ground(size: Self.screen) {
            RoundedRectangle(cornerRadius: 64).size(wide(36, 824)).fill(Color(sRGB: 0xb9bec2))
                .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.28), radius: 40, y: 30).at(middle)
            RoundedRectangle(cornerRadius: 61).size(wide(28, 816)).fill(Color(sRGB: 0x0b1014)).at(middle)
            Ground(size: Self.screen) {
                inner()
                Ground(size: Self.screen) { outer() }.opacity(opens.map { Motion.until($0 + 0.15) } ?? Track(0)).at(middle)
            }
            .mask { RoundedRectangle(cornerRadius: 48).size(wide(0, 788)) }.at(middle)
        }
    }
}

/// A MacBook from the front, its screen sixteen by ten.
struct MacBook<Content: Element>: Element {
    static var screen: Size { Canvas.box(1120, 700) }
    @ElementBuilder let content: () -> Content

    var body: some Element {
        Ground(size: Self.screen) {
            RoundedRectangle(cornerRadius: 30).size(Canvas.box(1150, 730)).fill(Color(sRGB: 0x0b1014))
                .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.26), radius: 40, y: 26).at(Point(x: 560, y: 350))
            Ground(size: Self.screen) { content() }.mask { RoundedRectangle(cornerRadius: 16) }.at(Point(x: 560, y: 350))
            RoundedRectangle(cornerRadius: 12).size(Canvas.box(1240, 22)).fill(Color(sRGB: 0xc9cdd0)).at(Point(x: 560, y: 724))
            RoundedRectangle(cornerRadius: 6).size(Canvas.box(160, 9)).fill(Color(sRGB: 0xa9afb4)).at(Point(x: 560, y: 717))
        }
    }
}

/// An object among the server's: its shape and its sign.
struct ThingMark: Element {
    let thing: Thing
    var side = 104.0

    var body: some Element {
        let scale = side / 104
        Ground(size: Canvas.box(side, side)) {
            RoundedRectangle(cornerRadius: Distance(clamping: thing.corner.points * scale)).size(Canvas.box(side, side))
                .fill(thing.color).at(Point(x: side / 2, y: side / 2))
            Icon(path: thing.icon, color: thing.sign, width: .init(clamping: side * 0.043), side: Distance(clamping: side * 0.52))
                .at(Point(x: side / 2, y: side / 2))
        }
    }
}

/// The weather's sign, once it's raining.
struct RainMark: Element {
    var body: some Element {
        Ground(size: Canvas.box(104, 104)) {
            RoundedRectangle(cornerRadius: 52).size(Canvas.box(104, 104)).fill(Paper.yellow).at(Point(x: 52, y: 52))
            Icon(path: Icon.rain, color: Paper.ink, width: 4.5, side: 54).at(Point(x: 52, y: 52))
        }
    }
}

/// The pictures the concept's devices have.
struct Photos {
    let mountains, garmisch: ImageAsset

    static func read() throws -> Photos {
        func photo(_ name: String) throws -> ImageAsset {
            let url = URL(fileURLWithPath: "Sources/TurgaiSite/Resources/Concept/\(name).jpg")
            return try ImageAsset(name: name, bytes: [UInt8](Data(contentsOf: url)))
        }
        return Photos(mountains: try photo("lock-zugspitze-ridge"), garmisch: try photo("photo-garmisch"))
    }
}

/// The concept's Board, in points of its phone: the three objects as its widgets, on its grid of four columns, 16 from
/// the sides and 12 apart.
struct BoardConcept: Element {
    static let size = Canvas.box(375, 667)
    let look: Look
    let photos: Photos
    /// When the three land on it; none when it has them all along.
    var lands: Double?
    /// When what's under the three comes.
    let stays: Double
    /// Where its three are the same things as elsewhere, by their names there: carried here from a scene before.
    var carried: Namespace?

    /// What an object's widget is known by, where it's one thing with what it's built of.
    static func name(_ thing: Thing) -> String {
        switch thing {
        case .weather: "weather"
        case .gym: "plan"
        case .todo: "list"
        }
    }

    /// Where an object's widget is, and how big: what leads has a row to itself.
    static func widget(_ thing: Thing) -> (middle: Point, size: Size) {
        switch thing {
        case .weather: (Point(x: 187.5, y: 250.75), Canvas.box(343, 165.5))
        case .gym: (Point(x: 98.75, y: 428.25), Canvas.box(165.5, 165.5))
        case .todo: (Point(x: 276.25, y: 428.25), Canvas.box(165.5, 165.5))
        }
    }

    var body: some Element {
        Ground(size: Self.size) {
            Rectangle().size(Self.size).fill(Paper.ground).at(Point(x: 187.5, y: 333.5))
            Lettering(
                look, 1, width: 343,
                [.line("Board", .hero, Paper.ink), .room(4), .line("Monday 28 December", .text, Paper.quiet)]
            )
            .at(Point(x: 16, y: 48), anchor: .topLeading)
            Ground(size: Self.size) {
                widget(.weather, "4 °C", .hero, "Rain · Munich")
                widget(.gym, "Strength", .value, "Indoors")
                widget(.todo, "2 left", .value, "Pack gym bag")
            }
            .opacity(lands.map { Motion.seen($0 - 0.1, over: 0.05) } ?? Track(1)).at(Point(x: 187.5, y: 333.5))
            Ground(size: Canvas.box(343, 165.5)) {
                RoundedRectangle(cornerRadius: 19).fill(photos.garmisch).size(Canvas.box(343, 165.5)).at(Point(x: 171.5, y: 82.75))
                RoundedRectangle(cornerRadius: 19).fill(Color(sRGB: 0x182c3b, alpha: 0.32)).size(Canvas.box(343, 165.5))
                    .at(Point(x: 171.5, y: 82.75))
                look.set("STAYS", .sign, 1, .white).at(Point(x: 16, y: 26), anchor: .leading)
                look.set("Garmisch", .headline, 1, .white).at(Point(x: 16, y: 60), anchor: .leading)
            }
            .scale(Motion.pops(stays)).at(Point(x: 187.5, y: 605.75))
        }
        .mask { Rectangle() }
    }

    /// What it is at its top, how it stands at its foot: the room between them groups them.
    private func widget(_ thing: Thing, _ value: String, _ step: Step, _ line: String) -> some Element {
        let (middle, size) = Self.widget(thing)
        let (width, height) = (size.width.points, size.height.points)
        return Ground(size: size) {
            if let carried {
                RoundedRectangle(cornerRadius: 19).size(size).fill(thing.color).at(Point(x: width / 2, y: height / 2))
                    .matchedGeometryEffect(id: Self.name(thing), in: carried, properties: [.geometry, .color])
            } else {
                RoundedRectangle(cornerRadius: 19).size(size).fill(thing.color).at(Point(x: width / 2, y: height / 2))
            }
            look.set(thing.name.uppercased(), .sign, 1, thing.sign).at(Point(x: 16, y: 26), anchor: .leading)
            Lettering(look, 1, width: width - 32, [.line(value, step, thing.sign), .room(4), .line(line, .small, thing.sign)])
                .at(Point(x: 16, y: height - 16), anchor: .bottomLeading)
            if thing == .weather {
                Icon(path: Icon.rain, color: thing.sign, width: 5, side: 74).at(Point(x: width - 57, y: height / 2))
            }
        }
        .at(middle)
    }
}

/// The concept's phone: a five-inch screen with the key under it.
struct ConceptPhone: Element {
    static let size = Canvas.box(407.5, 822)
    /// Where the film has it, and how big.
    static let place = Point(x: 1604, y: 540)
    static let scale = 1.08
    let look: Look
    let photos: Photos
    /// When the three land on it; none when it has them all along.
    let lands: Double?
    let stays: Double
    /// Where its three, and the key it's talked to with, are the same things as elsewhere: carried here.
    var carried: Namespace?

    /// Where a point of its Board is in the film.
    static func onScreen(_ point: Point) -> Point {
        Point(x: place.x + scale * (point.x + 16.25 - 203.75), y: place.y + scale * (point.y + 15.5 - 411))
    }

    var body: some Element {
        let black = Color(sRGB: 0x000000)
        Ground(size: Self.size) {
            RoundedRectangle(cornerRadius: 4).size(Canvas.box(14, 104)).fill(Color(sRGB: 0xf2621c)).at(Point(x: 405, y: 580))
            RoundedRectangle(cornerRadius: 4).size(Canvas.box(12, 72)).fill(Color(sRGB: 0xcfc8bc)).at(Point(x: 2, y: 176))
            RoundedRectangle(cornerRadius: 53).size(Self.size).fill(Color(sRGB: 0xd6d0c5))
                .shadow(color: Color(sRGB: 0x182c3b, alpha: 0.3), radius: 40, y: 30).at(Point(x: 203.75, y: 411))
            RoundedRectangle(cornerRadius: 46).size(Canvas.box(388, 684)).fill(black).at(Point(x: 203.75, y: 349))
            Ground(size: BoardConcept.size) {
                BoardConcept(look: look, photos: photos, lands: lands, stays: stays, carried: carried).at(Point(x: 187.5, y: 333.5))
                look.set("16:42", .text, 1, Paper.ink).at(Point(x: 26, y: 30), anchor: .leading)
                Circle().size(Canvas.box(28, 28)).fill(black).at(Point(x: 340, y: 30))
            }
            .mask { RoundedRectangle(cornerRadius: 39) }.at(Point(x: 203.75, y: 349))
            if let carried {
                RoundedRectangle(cornerRadius: 14).size(Canvas.box(172, 82)).fill(black).at(Point(x: 203.75, y: 755))
                    .matchedGeometryEffect(id: "agent", in: carried, properties: [.geometry, .color])
            } else {
                RoundedRectangle(cornerRadius: 14).size(Canvas.box(172, 82)).fill(black).at(Point(x: 203.75, y: 755))
            }
            Icon(path: "M12 3a3 3 0 0 1 3 3v6a3 3 0 0 1-6 0V6a3 3 0 0 1 3-3zM6 11v1a6 6 0 0 0 12 0v-1M12 18v3", color: Color(sRGB: 0x8b959d), width: 2.6, side: 30)
                .at(Point(x: 203.75, y: 755))
        }
    }
}
