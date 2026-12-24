import BlinkWeb
import Elementary

/// Key times are milliseconds from the start of the shared loop. Each property
/// keeps its own stops, including the pause before the first change.
func track<Value: Interpolatable>(
    _ initial: Value, _ stops: [(Int, Value)], curve: Curve = .slowInOut
) -> Track<Value> {
    var result = Track(initial)
    var previous = 0
    for (time, value) in stops {
        result = result.move(to: value, over: .milliseconds(time - previous), curve)
        previous = time
    }
    return result
}

enum HomeMotion {
    static var ease: Curve { .bezier(Bezier(0.25, 0.1, 0.25, 1) ?? .linear) }
    static let word = PageAnimation(over: .milliseconds(2200), playing: .once) {
        $0.opacity(Track<Opacity>(0).move(to: 1, over: .milliseconds(2200), ease))
            .scale(Track<Scale>(0.97).move(to: 1, over: .milliseconds(2200), ease))
    }
    static let veil = PageAnimation(over: .seconds(1), playing: .scrolling(ScrollSection("intro"))) {
        $0.opacity(track(Opacity.unseen, [(280, 0), (720, 0.55), (800, 0.55), (1000, 1)], curve: .linear))
    }
    static let headline = PageAnimation(over: .seconds(1), playing: .scrolling(ScrollSection("intro"))) {
        $0.offset(Track(Blink.Point(x: 0, y: 24)).hold(for: .milliseconds(400)).linear(to: .zero, over: .milliseconds(400)))
            .opacity(Track<Opacity>(0).hold(for: .milliseconds(400)).linear(to: 1, over: .milliseconds(400)))
    }
    static let sky = PageAnimation(over: .seconds(1), playing: .scrolling(ScrollSection("intro"))) {
        $0.scale(Track<Scale>(1.08).linear(to: 1, over: .milliseconds(550)))
    }
    static let night = PageAnimation(over: .seconds(1), playing: .scrolling(ScrollSection("closing"))) {
        $0.opacity(Track<Opacity>(0).linear(to: 1, over: .seconds(1)))
    }
    static let bob = PageAnimation(over: .milliseconds(2400)) {
        $0.offset(track(Blink.Point.zero, [(1200, Blink.Point(x: 0, y: 5)), (2400, .zero)]))
    }
    static let all = [bob, word, sky, veil, headline, night]
}

/// Journal entries, in-memory state, and the status line all replay on the same clock.
enum RecoveryMotion {
    private static var cycle: Length { .seconds(13) }
    private static func show(_ stops: [(Int, Opacity)], initial: Opacity = 0) -> PageAnimation {
        PageAnimation(over: cycle) { $0.opacity(track(initial, stops)) }
    }
    static let spin = turn(over: .milliseconds(1600))
    static func turn(over duration: Length) -> PageAnimation {
        PageAnimation(over: duration) { $0.rotation(Track(Angle.zero).linear(to: .degrees(360), over: duration)) }
    }
    static let object = PageAnimation(over: cycle) {
        $0.opacity(track(Opacity.solid, [(5200, 1), (5395, 0), (8697, 0), (8710, 1)]))
            .scale(track(Scale.none, [(5070, 1), (5200, 1.25), (5395, 0.2), (8697, 0.2), (8710, 0.4), (9178, 1)]))
    }
    static let recovering = PageAnimation(over: cycle) {
        $0.opacity(track(Opacity.unseen, [(7150, 0), (7280, 1), (9178, 1), (9295, 0)]))
            .scale(track(Scale(clamping: 0.2), [(7150, 0.2), (7280, 1)]))
    }
    static let broken = PageAnimation(over: cycle) {
        let shake: [(Int, Double)] = [(5265, 0), (5395, -3), (5460, 3), (5525, -3), (5590, 2), (5655, 0)]
        return $0.opacity(track(Opacity.unseen, [(5265, 0), (5395, 1), (7020, 1), (7150, 0)]))
            .offset(track(Blink.Point.zero, shake.map { ($0.0, Blink.Point(x: $0.1, y: 0)) }))
    }
    static let halo = PageAnimation(over: cycle) {
        $0.opacity(track(Opacity.unseen, [(8645, 0), (8775, 0.45), (9620, 0)]))
            .scale(track(Scale.none, [(8775, 1), (9620, 2.8)]))
    }
    static let selection = show([(7345, 0), (7475, 1), (8710, 1), (8840, 0)])
    static let entries = [1300, 2860, 4420].map { time in
        show([(time - 13, 0), (time, 1), (12480, 1), (12740, 0)])
    }
    static let states = [
        show([(260, 0), (455, 1), (1820, 1), (2015, 0), (8697, 0), (8710, 1), (8931, 1), (8944, 0)]),
        show([(1820, 0), (2015, 1), (3380, 1), (3575, 0), (8931, 0), (8944, 1), (9165, 1), (9178, 0)]),
        show([(3380, 0), (3575, 1), (5200, 1), (5395, 0), (9165, 0), (9178, 1), (12480, 1), (12740, 0)]),
    ]
    static let statuses = zip([0, 5200, 7280, 8710, 8944, 9178, 9620], [5200, 7280, 8710, 8944, 9178, 9620, 12740]).map { start, end in
        var stops: [(Int, Opacity)] = [(end - 13, 1), (end, 0)]
        if start > 0 { stops = [(start - 13, 0), (start, 1)] + stops }
        return show(stops, initial: start == 0 ? 1 : 0)
    }
    static let all = [spin, object, recovering, broken, halo, selection] + entries + states + statuses
}

/// Inline SVG groups can use the same Blink animation attributes as HTML.
/// Distances here are in the drawing's viewBox coordinates.
enum MotionGroup: HTMLTrait.Paired {
    static let name = "g"

    static func wrap(_ drawing: String, in animation: PageAnimation, delay: Double = 0, classes: String = "") -> String {
        HTMLElement<MotionGroup, HTMLRaw>(.class(classes), .animated(animation), .style("animation-delay:\(delay)s")) {
            HTMLRaw(drawing)
        }.render()
    }
}

/// A pulse drawn around an existing SVG circle, in the coordinates of the diagram.
func broadcast(radius: Double, growth: Double, opacity: Opacity, start: Int = 0, end: Int, period: Int) -> PageAnimation {
    var size = Track<Scale>(1)
    var fade = Track<Opacity>(opacity)
    if start > 0 {
        size = size.hold(for: .milliseconds(start))
        fade = Track<Opacity>(0).move(to: opacity, over: .milliseconds(start), .hold)
    }
    let duration = Length.milliseconds(end - start)
    let target = Scale(clamping: 1 + growth / radius)
    return PageAnimation(over: .milliseconds(period)) {
        $0.scale(size.linear(to: target, over: duration)).opacity(fade.linear(to: 0, over: duration))
    }
}

enum FieldMotion {
    /// The stars come in with the last page.
    static let last = PageAnimation(over: .seconds(1), playing: .scrolling(ScrollSection("closing"))) {
        $0.opacity(track(Opacity.unseen, [(300, 0), (420, 1)], curve: .linear))
    }
    static let draw = PageAnimation(over: .seconds(1), playing: .scrolling(ScrollSection("closing"))) {
        $0.opacity(Track<Opacity>(0).linear(to: 0.35, over: .seconds(1)))
    }
    static let all = [last, draw]

    static func bird(_ flights: [(Point, Point)]) -> String {
        func point(_ p: Point) -> Blink.Point { Blink.Point(x: p.x + 60, y: p.y + 60) }
        let scene = Blink.Scene(size: Size(width: 1120, height: 1120), length: .seconds(1), background: .black.with(alpha: 0)) {
            Blink.Stack(.layered(alignment: .center)) {
                for (from, to) in flights {
                    Circle().size(Size(width: 12, height: 12)).fill(Color(sRGB: 0xf7d66b))
                        .at(Track(point(from)).linear(to: point(to), over: .seconds(1)))
                }
            }.frame(width: 1120, height: 1120, alignment: .topLeading)
                .opacity(Track<Opacity>(0.25).linear(to: 1, over: .seconds(1)))
        }
        let composition = Composition(scene, measure: Measure { _, _, _ in [] })
        return SVGRenderer.drawing(of: composition, playing: .scrolling(ScrollSection("closing")))
    }
}
