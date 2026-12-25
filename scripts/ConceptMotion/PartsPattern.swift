import BlinkCoreText
import BlinkWeb
import Foundation

/// What's behind the app on the home page: a field of small parts, each going about its own business. Most are only
/// there; some turn, and a few light up for a while. It's a tile that repeats, and a loop that ends as it starts.
struct PartsPattern {
    let theme: Theme

    static let side = 480.0
    static var length: Length { .seconds(12) }

    enum Shape: CaseIterable {
        case circle, square, quarter, half, bar

        /// Drawn on a square of 26 points.
        var path: String {
            switch self {
            case .circle: "M13 2a11 11 0 1 0 0 22a11 11 0 1 0 0-22z"
            case .square: "M3 3h20v20H3z"
            case .quarter: "M2 2h22A22 22 0 0 1 2 24z"
            case .half: "M2 7h22A11 11 0 0 1 2 7z"
            case .bar: "M2 9h22v8H2z"
            }
        }
    }

    /// The parts, row by row, as the page on how Turgai works has them too.
    static let rows: [[Shape]] = [
        [.quarter, .circle, .bar, .square, .half, .circle],
        [.bar, .half, .circle, .quarter, .square, .bar],
        [.circle, .square, .quarter, .bar, .circle, .half],
        [.half, .quarter, .square, .circle, .bar, .quarter],
        [.square, .bar, .half, .circle, .quarter, .circle],
        [.circle, .quarter, .bar, .half, .square, .bar],
    ]
    /// Those that turn, and those that light up, by their place, with when in tenths of a second.
    private static let turning = [0: 5, 9: 32, 14: 18, 19: 48, 28: 10, 31: 40, 7: 55, 34: 25]
    private static let lit = [3: 8, 12: 38, 22: 62, 25: 20, 29: 84, 8: 74, 16: 46, 35: 36, 6: 28, 19: 58]

    var scene: Scene {
        let faint = theme.name == "dark" ? Color(sRGB: 0xffffff, alpha: 0.075) : Color(sRGB: 0x182c3b, alpha: 0.085)
        let bright = [Color(sRGB: 0xffd340), theme.blue, theme.accent]
        let cell = Self.side / Double(Self.rows.count)
        return Scene(
            size: Size(width: Distance(clamping: Self.side), height: Distance(clamping: Self.side)),
            length: Self.length, background: Color(sRGB: 0xffffff, alpha: 0)
        ) {
            Ground(size: Size(width: Distance(clamping: Self.side), height: Distance(clamping: Self.side))) {
                for (place, shape) in Self.rows.joined().enumerated() {
                    let (row, column) = place.quotientAndRemainder(dividingBy: Self.rows.count)
                    Path(shape.path, in: Size(width: 26, height: 26))
                        .fill(color(at: place, faint: faint, bright: bright[place % bright.count]))
                        .rotation(turn(at: place))
                        .at(Point(x: cell * (Double(column) + 0.5), y: cell * (Double(row) + 0.5)))
                }
            }
        }
    }

    /// A half turn, and later the other, so it's back as the loop starts again.
    private func turn(at place: Int) -> Track<Angle> {
        guard let when = Self.turning[place] else { return Track(.zero) }
        return Track(.zero).hold(for: .milliseconds(when * 100)).slowInOut(to: .degrees(180), over: .milliseconds(1100))
            .hold(for: .milliseconds(4000)).slowInOut(to: .degrees(360), over: .milliseconds(1100))
    }

    private func color(at place: Int, faint: Color, bright: Color) -> Track<Color> {
        guard let when = Self.lit[place] else { return Track(faint) }
        return Track(faint).hold(for: .milliseconds(when * 100)).slowInOut(to: bright, over: .milliseconds(500))
            .hold(for: .milliseconds(1600)).slowInOut(to: faint, over: .milliseconds(700))
    }

    static func write(to folder: URL) throws {
        for theme in Theme.all {
            let composition = Composition(PartsPattern(theme: theme).scene, measure: .coreText)
            let drawings = [
                ("", SVGRenderer.drawing(of: composition, playing: .loop)),
                ("-still", SVGRenderer.drawing(of: composition, at: .seconds(5))),
            ]
            try SceneSVG(composition).render()
                .write(to: folder.appending(path: "parts-\(theme.name).html"), atomically: true, encoding: .utf8)
            for (suffix, drawing) in drawings {
                try drawing.write(
                    to: folder.appending(path: "parts-\(theme.name)\(suffix).svg"), atomically: true, encoding: .utf8)
            }
        }
    }
}
