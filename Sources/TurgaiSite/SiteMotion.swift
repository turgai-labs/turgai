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
