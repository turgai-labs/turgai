import BlinkCoreText
import BlinkWeb
import Foundation

/// What's around the app, for the story's end, over the same ground as the app and by the same scrolling. The parts of the
/// pattern behind it are objects: they gather on the servers they live on, and those of one that stops are on the others.
/// Then two of them are by themselves, and go onto the concept's screens, as widgets, which the page has.
struct WorldStory {
    let form: WeatherStory.Form
    let look: Look

    var scene: Scene {
        let app: WeatherStory.Plan = form == .wide ? .wide : .phone
        let plan: Plan = form == .wide ? .wide : .phone
        return Scene(size: app.size, length: WeatherStory.length, background: Color(sRGB: 0xffffff, alpha: 0)) {
            Ground(size: app.size) {
                Free(look: look, size: app.size, plan: plan)
            }
            .font(look.font(app.type))
        }
    }

    /// What's behind the app's window: the servers.
    var back: Scene {
        let app: WeatherStory.Plan = form == .wide ? .wide : .phone
        return Scene(size: app.size, length: WeatherStory.length, background: Color(sRGB: 0xffffff, alpha: 0)) {
            Ground(size: app.size) { Servers(look: look, size: app.size, plan: form == .wide ? .wide : .phone) }
        }
    }

    struct Plan {
        /// How small the app's window gets, and where its middle goes.
        let window: (scale: Double, middle: Point)
        /// The racks' fronts, the nearest first.
        let racks: [Place]
        /// The weather's and the workouts' cards, once they're by themselves.
        let weather, workouts: Place
        /// The widgets they're on the phone: the weather leads, and the workouts are under it.
        let widgets: (weather: Place, workouts: Place)
        /// How big what a card says is, and the line under it.
        let type: (lead: Distance, line: Distance)
        let inset: Double

        /// A widget's place on the board, by its top left.
        struct Place {
            let x, y, width, height: Double
            var middle: Point { Point(x: x + width / 2, y: y + height / 2) }
            var size: Size { Size(width: Distance(clamping: width), height: Distance(clamping: height)) }
        }

        /// Where an object is on a rack: so many blocks from the top, on the first or the second of a block's places.
        func slot(_ rack: Int, _ block: Int, _ second: Bool) -> Point {
            let place = racks[rack]
            return Point(
                x: place.x + place.width * (second ? 0.71 : 0.29),
                y: place.y + place.height / Double(Rack.blocks) * (Double(block) + 0.5))
        }

        static var wide: Plan {
            Plan(
                window: (0.52, Point(x: 876, y: 452)),
                racks: [
                    Place(x: 346, y: 104, width: 152, height: 356), Place(x: 540, y: 92, width: 136, height: 318),
                    Place(x: 712, y: 80, width: 122, height: 285),
                ],
                weather: Place(x: 452, y: 116, width: 354, height: 340),
                workouts: Place(x: 818, y: 116, width: 354, height: 340),
                widgets: (
                    Place(x: 963.7, y: 333.3, width: 208.5, height: 100.6),
                    Place(x: 963.7, y: 441.3, width: 100.6, height: 100.6)
                ),
                type: (76, 20), inset: 26)
        }
        static var phone: Plan {
            Plan(
                window: (0.52, Point(x: 268, y: 240)),
                racks: [
                    Place(x: 34, y: 34, width: 92, height: 226), Place(x: 152, y: 28, width: 82, height: 202),
                    Place(x: 258, y: 22, width: 74, height: 180),
                ],
                weather: Place(x: 4, y: 70, width: 185, height: 200),
                workouts: Place(x: 201, y: 70, width: 185, height: 200),
                widgets: (
                    Place(x: 20.3, y: 119.3, width: 142.7, height: 68.8),
                    Place(x: 20.3, y: 193.2, width: 68.8, height: 68.8)
                ),
                type: (42, 16), inset: 16)
        }
    }
}

private typealias Beat = WeatherStory.Beat

/// Three servers, standing behind the app's window and a bit to its left, each further back than the one before, and the
/// objects that live on them.
private struct Servers: Element {
    let look: Look
    let size: Size
    let plan: WorldStory.Plan

    var body: some Element {
        Ground(size: size) {
            // The furthest first, so the nearer ones stand in front of it.
            for index in plan.racks.indices.reversed() {
                let rack = plan.racks[index]
                let comes = Beat.gathers.later(50 * index)
                Rack(theme: look.theme, index: index, rack: rack)
                    .opacity(
                        Track<Opacity>(0).hold(until: comes).linear(to: 1, over: .milliseconds(140))
                            .hold(until: Beat.parts.later()).linear(to: 0, over: .milliseconds(200))
                    )
                    .at(
                        Track(Point(x: rack.middle.x, y: rack.middle.y + 48)).hold(until: comes)
                            .slowOut(to: rack.middle, over: .milliseconds(260)))
            }
            for object in Living.all { Resident(look: look, size: size, plan: plan, object: object) }
        }
    }
}

/// An object as one of the pattern's parts: where it is in the pattern, in hundredths of the ground, and on the servers.
private struct Living {
    enum Kind { case other, weather, workouts }

    let shape: PartsPattern.Shape
    let away: (x: Double, y: Double)
    let rack, block: Int
    /// Where it's after its server stops: the block, and on which rack.
    var after: (rack: Int, block: Int)?
    var kind: Kind = .other

    static let all = [
        Living(shape: .circle, away: (4, 12), rack: 0, block: 0, after: (1, 0)),
        Living(shape: .square, away: (-2, 44), rack: 0, block: 1, after: (2, 0), kind: .workouts),
        Living(shape: .half, away: (6, 78), rack: 0, block: 2, after: (1, 1)),
        Living(shape: .quarter, away: (24, 100), rack: 0, block: 3, after: (2, 1)),
        Living(shape: .circle, away: (36, -6), rack: 1, block: 0, kind: .weather),
        Living(shape: .bar, away: (42, 102), rack: 1, block: 1),
        Living(shape: .circle, away: (58, 98), rack: 1, block: 2),
        Living(shape: .half, away: (76, 104), rack: 1, block: 3),
        Living(shape: .quarter, away: (68, -4), rack: 2, block: 0),
        Living(shape: .square, away: (92, 4), rack: 2, block: 1),
        Living(shape: .bar, away: (104, 38), rack: 2, block: 2),
        Living(shape: .quarter, away: (102, 80), rack: 2, block: 3),
    ]
}

/// One object: from the pattern onto its server, onto another when that stops, and back into the pattern. The weather and
/// the workouts are in their colours, with their signs, and don't go back: they're cards then.
private struct Resident: Element {
    let look: Look
    let size: Size
    let plan: WorldStory.Plan
    let object: Living

    var body: some Element {
        let away = Point(x: size.width.points * object.away.x / 100, y: size.height.points * object.away.y / 100)
        let home = plan.slot(object.rack, object.block, false)
        let last = object.after.map { plan.slot($0.rack, $0.block, true) } ?? home
        let returns = object.kind != .other
        Ground(size: size) {
            Part(look: look, object: object, side: plan.racks[object.rack].height / 9.5)
                .opacity(here)
                .at(
                    Track(away).hold(until: Beat.gathers.later(-60)).slowInOut(to: home, over: .milliseconds(440))
                        .hold(until: Beat.moves.later()).move(to: last, over: .milliseconds(1), .hold)
                        .hold(until: Beat.leavesApp.later(-60))
                        .slowInOut(to: returns ? last : away, over: .milliseconds(460)))
        }
    }

    /// It's gone while no server has it.
    private var here: Track<Opacity> {
        var track = Track<Opacity>(0).hold(until: Beat.gathers.later(-100)).linear(to: 1, over: .milliseconds(120))
        if object.after != nil {
            track = track.hold(until: Beat.stops.later(20 * object.block)).linear(to: 0, over: .milliseconds(70))
                .hold(until: Beat.moves.later(20)).linear(to: 1, over: .milliseconds(90))
        }
        return object.kind == .other
            ? track.hold(until: Beat.leavesApp.later(180)).linear(to: 0, over: .milliseconds(200))
            : track.hold(until: Beat.leavesApp.later()).move(to: 0, over: .milliseconds(1), .hold)
    }
}

/// What an object looks like among the others.
private struct Part: Element {
    let look: Look
    let object: Living
    let side: Double

    var body: some Element {
        let dark = look.theme.name == "dark"
        let square = Size(width: Distance(clamping: side), height: Distance(clamping: side))
        let colour: Color =
            switch object.kind {
            case .weather: Color(sRGB: 0xffd340)
            case .workouts: Color(sRGB: 0x3155e7)
            case .other: Color(sRGB: dark ? 0x7d8a94 : 0x8b8f8d)
            }
        Ground(size: square) {
            Path(object.shape.path, in: Size(width: 26, height: 26)).fill(colour).size(square)
                .at(Point(x: side / 2, y: side / 2))
            if object.kind != .other {
                Icon(
                    path: object.kind == .weather ? Icon.fog : Icon.dumbbell,
                    color: object.kind == .weather ? Theme.onYellow : .white, side: Distance(clamping: side * 0.52)
                )
                .at(Point(x: side / 2, y: side / 2))
            }
        }
    }
}

/// A server, as a stack of plain blocks, each with a little of its back showing.
private struct Rack: Element {
    let theme: Theme
    let index: Int
    let rack: WorldStory.Plan.Place

    static let blocks = 4

    /// The stack's colour, which goes out on the first as it stops, a block after another from the top.
    private func shade(_ running: UInt32, _ stopped: UInt32, _ block: Int) -> Track<Color> {
        guard index == 0 else { return Track(Color(sRGB: running)) }
        return Track(Color(sRGB: running)).hold(until: Beat.stops.later(20 * block))
            .linear(to: Color(sRGB: stopped), over: .milliseconds(70))
    }

    /// The blocks slip out of line as it stops.
    private func slip(_ block: Int) -> Track<Point> {
        guard index == 0 else { return Track(.zero) }
        let aside = [-10.0, 7, -5, 3][block] * rack.width / 150
        return Track(.zero).hold(until: Beat.stops.later(20 * block))
            .slowOut(to: Point(x: aside, y: 0), over: .milliseconds(120))
    }

    var body: some Element {
        let dark = theme.name == "dark"
        let tall = rack.height / Double(Self.blocks)
        Ground(size: rack.size) {
            // From the bottom, so each stands in front of the back of the one under it.
            for block in (0..<Self.blocks).reversed() {
                Block(
                    size: Size(width: Distance(clamping: rack.width), height: Distance(clamping: tall * 0.88)),
                    corner: Distance(clamping: rack.width * 0.1),
                    front: shade(dark ? 0x2a353e : 0xe2dfd6, dark ? 0x182026 : 0xf1efe9, block),
                    back: shade(dark ? 0x1e272e : 0xc9c4b8, dark ? 0x12191e : 0xe9e6de, block)
                )
                .offset(slip(block)).at(Point(x: rack.width / 2, y: tall * (Double(block) + 0.5)))
            }
        }
    }
}

/// A flat block, and a little of its back, up and to the left.
private struct Block: Element {
    let size: Size
    let corner: Distance
    let front, back: Track<Color>

    var body: some Element {
        let (width, height) = (size.width.points, size.height.points)
        Ground(size: size) {
            RoundedRectangle(cornerRadius: corner).size(size).fill(back)
                .at(Point(x: width * 0.41, y: height / 2 - width * 0.06))
            RoundedRectangle(cornerRadius: corner).size(size).fill(front).at(Point(x: width / 2, y: height / 2))
        }
    }
}

/// The weather and the workouts by themselves, the one still telling the other what the weather is: each opens from the part
/// it was into a card, and then goes onto the concept's phone.
private struct Free: Element {
    let look: Look
    let size: Size
    let plan: WorldStory.Plan

    var body: some Element {
        let (weather, workouts) = (plan.slot(1, 0, false), plan.slot(2, 0, true))
        Ground(size: size) {
            Opening(
                size: size, from: weather, side: plan.racks[1].height / 9.5, isRound: true, to: plan.weather,
                widget: plan.widgets.weather, fill: Color(sRGB: 0xffd340))
            Opening(
                size: size, from: workouts, side: plan.racks[0].height / 9.5, isRound: false, to: plan.workouts,
                widget: plan.widgets.workouts, fill: Color(sRGB: 0x3155e7))
            Face(
                look: look, size: size, plan: plan, from: weather, widget: plan.widgets.weather, place: plan.weather,
                color: Theme.onYellow, changes: Beat.clearsUp.later(), before: ("0.8 °C", "Fog", Icon.fog),
                after: ("6 °C", "Sun", Icon.sun))
            Face(
                look: look, size: size, plan: plan, from: workouts, widget: plan.widgets.workouts, place: plan.workouts,
                color: .white, changes: Beat.follows.later(), before: ("Gym", "Full body, 45 min", Icon.dumbbell),
                after: ("Run", "6 km, easy pace", Icon.runner))
            Told(size: size, plan: plan)
        }
    }
}

/// An object's life by itself: a value held as the part's, moved into the card's, and then into the widget's.
private func life<Value>(_ part: Value, _ card: Value, _ screen: Value) -> Track<Value> {
    Track(part).hold(until: Beat.leavesApp.later())
        .slowInOut(to: card, over: .milliseconds(Beat.lives.rawValue - Beat.leavesApp.rawValue))
        .hold(until: Beat.extends.later())
        .slowInOut(to: screen, over: .milliseconds(Beat.arrives.rawValue - Beat.extends.rawValue))
}

/// How big a card is as it gets onto the phone, beside itself.
private let onScreen = 0.3

/// The ground of an object's card.
private struct Opening: Element {
    let size: Size
    let from: Point
    let side: Double
    let isRound: Bool
    let to: WorldStory.Plan.Place
    let widget: WorldStory.Plan.Place
    let fill: Color

    var body: some Element {
        let part = Distance(clamping: side * 0.85)
        Ground(size: size) {
            RoundedRectangle(
                cornerRadius: life(
                    isRound ? Distance(clamping: side * 0.42) : 1, 23, Distance(clamping: widget.height * 0.115))
            )
            .size(life(Size(width: part, height: part), to.size, widget.size)).fill(fill)
            .at(life(from, to.middle, widget.middle))
        }
        .opacity(
            Track<Opacity>(0).hold(until: Beat.leavesApp.later()).move(to: 1, over: .milliseconds(1), .hold)
                .hold(until: Beat.arrives.later(10)).linear(to: 0, over: .milliseconds(120)))
    }
}

/// What a card says: its value, and a line under it, at its bottom.
private struct Said: Element {
    let look: Look
    let value, line: String
    let size, lineSize: Distance
    let color: Color
    let place: WorldStory.Plan.Place
    let inset: Double

    var body: some Element {
        let last = place.height - inset - lineSize.points * 0.5
        Ground(size: place.size) {
            look.text(value, size, .bold, color)
                .at(Point(x: inset, y: last - lineSize.points * 0.9 - size.points * 0.56), anchor: .leading)
            look.text(line, lineSize, .regular, color).at(Point(x: inset, y: last), anchor: .leading)
        }
    }
}

/// One of the two objects' cards, before and after it changes.
private struct Face: Element {
    let look: Look
    /// The ground's.
    let size: Size
    let plan: WorldStory.Plan
    let from: Point
    let widget, place: WorldStory.Plan.Place
    let color: Color
    let changes: Cue
    let before, after: (value: String, line: String, icon: String)

    var body: some Element {
        Ground(size: size) {
            Ground(size: place.size) {
                face(before).opacity(Track<Opacity>(1).hold(until: changes).linear(to: 0, over: .milliseconds(60)))
                face(after).opacity(
                    Track<Opacity>(0).hold(until: changes).hold(for: .milliseconds(50))
                        .linear(to: 1, over: .milliseconds(80)))
            }
            .scale(life(0.12, 1, Scale(clamping: onScreen)))
            .opacity(
                Track<Opacity>(0).hold(until: Beat.leavesApp.later(140)).linear(to: 1, over: .milliseconds(200))
                    .hold(until: Beat.arrives.later(-120)).linear(to: 0, over: .milliseconds(100))
            )
            .at(life(from, place.middle, widget.middle))
        }
    }

    private func face(_ says: (value: String, line: String, icon: String)) -> some Element {
        let icon = plan.type.lead.points * 0.75
        return Ground(size: place.size) {
            Icon(path: says.icon, color: color, side: Distance(clamping: icon))
                .at(Point(x: plan.inset + icon / 2, y: plan.inset + icon / 2))
            Said(
                look: look, value: says.value, line: says.line, size: plan.type.lead, lineSize: plan.type.line,
                color: color, place: place, inset: plan.inset
            )
            .at(Point(x: place.width / 2, y: place.height / 2))
        }
        .at(Point(x: place.width / 2, y: place.height / 2))
    }
}

/// The weather telling the workouts, with nobody asking.
private struct Told: Element {
    /// The ground's.
    let size: Size
    let plan: WorldStory.Plan

    var body: some Element {
        let y = plan.weather.y + plan.inset + plan.type.lead.points * 0.375
        let from = Point(x: plan.weather.x + plan.weather.width * 0.62, y: y)
        let to = Point(x: plan.workouts.x + plan.workouts.width * 0.62, y: y)
        let tells = Beat.tells.later()
        Ground(size: size) {
            Circle().size(Size(width: 18, height: 18))
                .fill(
                    Track(Color(sRGB: 0x182c3b)).hold(until: tells).linear(
                        to: Color(sRGB: 0xffd340), over: .milliseconds(200))
                )
                .scale(
                    Track<Scale>(0).hold(until: Beat.tells.later(-60)).slowOut(to: 1, over: .milliseconds(50))
                        .hold(until: Beat.follows.later(40)).slowInOut(to: 0, over: .milliseconds(70))
                )
                .at(Track(from).hold(until: tells).slowInOut(to: to, over: .milliseconds(240)))
        }
    }
}
