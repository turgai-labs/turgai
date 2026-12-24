import BlinkWeb
import Elementary

/// Motion studies share one clock within each example. Stops are in milliseconds.
enum StudyMotion {
    private static var ease: Curve { HomeMotion.ease }
    private static func fade(_ start: Opacity, _ stops: [(Int, Opacity)], curve: Curve = ease) -> PageAnimation {
        let opacity = track(start, stops, curve: curve)
        return PageAnimation(over: .seconds(5)) { $0.opacity(opacity) }
    }

    static let word = PageAnimation(over: .seconds(6)) {
        $0.opacity(track(Opacity.solid, [(1680, 1), (1980, 0), (6000, 0)], curve: ease))
    }
    static let yellow = PageAnimation(over: .seconds(6)) {
        $0.opacity(track(Opacity.unseen, [(1680, 0), (1980, 1), (3960, 1), (5700, 0)], curve: ease))
    }
    static let ink = PageAnimation(over: .seconds(6)) {
        $0.opacity(track(Opacity.unseen, [(3660, 0), (3960, 1), (5700, 1), (6000, 0)], curve: ease))
    }

    private static func tile(jumps: Bool) -> PageAnimation {
        let corners = [Blink.Point(x: 122, y: 0), Blink.Point(x: 122, y: 90), Blink.Point(x: 0, y: 90), .zero]
        var position = Track(Blink.Point.zero)
        for corner in corners {
            if jumps {
                position = position.move(to: corner, over: .milliseconds(1500), .hold)
            } else {
                position = position.hold(for: .milliseconds(1140)).move(to: corner, over: .milliseconds(360), ease)
            }
        }
        return PageAnimation(over: position.length) { $0.offset(position) }
    }

    static let jump = tile(jumps: true)
    static let glide = tile(jumps: false)
    static let swap = fade(0, [(2500, 1), (5000, 1)], curve: .hold)
    static let blank = fade(0, [(2300, 1), (2500, 0), (4800, 1), (5000, 1)], curve: .hold)
    static let crossfade = fade(0, [(2250, 0), (2500, 1), (4750, 1), (5000, 0)])
    static let signal = fade(0, [(1800, 1), (2800, 0), (5000, 0)], curve: .hold)
    static let arrive = fade(1, [(2500, 1), (2900, 0), (4700, 0), (5000, 1)])

    // A letter folds about its horizontal midline. PageAnimation scales both
    // axes, so write this one-dimensional track as an SVG transform.
    static func flap(_ content: String, opening: Bool) -> String {
        let height = opening
            ? track(0.0, [(2150, 0), (2300, 1), (4800, 1), (5000, 0)], curve: ease)
            : track(1.0, [(2000, 1), (2150, 0), (4800, 0), (5000, 1)], curve: ease)
        var elapsed = 0.0
        let times = ["0"] + height.moves.map {
            elapsed += $0.length.seconds
            return (elapsed / height.length.seconds).cssNumber
        }
        let values = ([height.start] + height.moves.map(\.to)).map { "1 " + $0.cssNumber }
        let splines = height.moves.map { move in
            guard case .bezier(let b) = move.curve else { return "0 0 1 1" }
            return [b.x1, b.y1, b.x2, b.y2].map(\.cssNumber).joined(separator: " ")
        }.joined(separator: ";")
        return """
            <g transform="translate(0 52)"><g class="\(opening ? "fp-new" : "fp-old")">
            <animateTransform attributeName="transform" type="scale" dur="\(height.length.seconds)s" repeatCount="indefinite"
              values="\(values.joined(separator: ";"))" keyTimes="\(times.joined(separator: ";"))" calcMode="spline" keySplines="\(splines)"/>
            <g transform="translate(0 -52)">\(content)</g></g></g>
            """
    }

    static let over = PageAnimation(over: .milliseconds(2200)) {
        let off = Blink.Point(x: -130, y: 0)
        return $0.offset(track(off, [(330, off), (880, .zero), (1650, .zero), (2200, off)], curve: ease))
    }

    private static func drop(_ distance: Double) -> PageAnimation {
        let together = Blink.Point(x: distance, y: 0)
        return PageAnimation(over: .seconds(3)) {
            $0.offset(track(Blink.Point.zero, [(1350, together), (2250, together), (3000, .zero)], curve: .linear))
        }
    }

    static let leftDrop = drop(50)
    static let rightDrop = drop(-50)
    static let all = [word, yellow, ink, jump, glide, swap, blank, crossfade, signal, arrive, over, leftDrop, rightDrop]

    private static func drawing(_ length: Length, @ElementBuilder _ elements: () -> Elements) -> String {
        let scene = Blink.Scene(size: Size(width: 260, height: 200), length: length, background: .black.with(alpha: 0), elements)
        let composition = Composition(scene, measure: Measure { _, _, _ in [] })
        let motion = SVGRenderer.drawing(of: composition)
        let still = SVGRenderer.drawing(of: composition, at: .seconds(length.seconds * 0.5))
        return "<span class=\"study-loop\">\(motion)</span><span class=\"study-still\">\(still)</span>"
    }

    static let forms = drawing(.seconds(3)) {
        let small = Size(width: 24, height: 8)
        let full = Size(width: 200, height: 96)
        let start = Blink.Point(x: 130, y: 174)
        let end = Blink.Point(x: 130, y: 72)
        RoundedRectangle(cornerRadius: 12)
            .size(track(small, [(300, small), (1350, full), (2700, full), (3000, small)], curve: ease))
            .fill(Color(sRGB: 0xffffff))
            .opacity(track(Opacity.unseen, [(300, 0), (1350, 1), (2700, 1), (3000, 0)], curve: ease))
            .at(track(start, [(300, start), (1350, end), (2700, end), (3000, start)], curve: ease))
    }

    static let opens = drawing(.milliseconds(2200)) {
        let small = Size(width: 90, height: 70)
        let full = Size(width: 260, height: 200)
        let start = Blink.Point(x: 75, y: 65)
        let end = Blink.Point(x: 130, y: 100)
        RoundedRectangle(cornerRadius: track(Distance(clamping: 12), [(330, 12), (880, 0), (1540, 0), (2090, 12)], curve: ease))
            .size(track(small, [(330, small), (880, full), (1540, full), (2090, small)], curve: ease))
            .fill(Color(sRGB: 0x3155e7))
            .at(track(start, [(330, start), (880, end), (1540, end), (2090, start)], curve: ease))
    }

    static let lifts = drawing(.milliseconds(1600)) {
        let rest = Blink.Point(x: 130, y: 100)
        let lifted = Blink.Point(x: 130, y: 92)
        let ink = Color(sRGB: 0x182c3b)
        let low = ink.with(alpha: 0.16)
        let high = ink.with(alpha: 0.24)
        RoundedRectangle(cornerRadius: 12).size(Size(width: 140, height: 80)).fill(Color(sRGB: 0xffffff))
            .shadow(color: ink.with(alpha: 0.1), radius: 1, y: 1)
            .shadow(color: track(low, [(240, low), (480, high), (1120, high), (1360, low)], curve: ease),
                    radius: track(Distance(clamping: 5), [(240, 5), (480, 13), (1120, 13), (1360, 5)], curve: ease), y: 10)
            .at(track(rest, [(240, rest), (480, lifted), (1120, lifted), (1360, rest)], curve: ease))
    }
}
