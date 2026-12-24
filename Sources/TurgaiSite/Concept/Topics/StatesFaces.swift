import Elementary
import Foundation

/// A thing's face, as States draws it: the thing's own data in the form it has in the real world, a week planner,
/// a paper list or a gauge, each position with a state of its own. 204 × 104, on a white ground.
struct ThingFace: HTML {
    /// The form, and how far its parts stand.
    enum Form {
        /// Seven days: so many done and struck, today underlined, one being changed in the signal colour.
        case week(done: Int, today: Int? = nil, work: Int? = nil)
        /// Five lines: so many bought and crossed off, one being changed.
        case list(count: Int, done: Int, work: Int? = nil)
        /// One bar between two ends, so much of it filled, charging or not.
        case gauge(Double, work: Bool = false)
        /// A week whose Thursday folds over in view, in the signal colour while it changes.
        case flippingWeek
        case empty
    }

    /// How the face is shown: as it is; under a screen; under a screen whose edge moves; or as it is, with the screen
    /// clearing off it over and over.
    enum Cover {
        case none
        /// No screen; the ground's own edge moves, as while a part is being changed.
        case movingEdge
        case screen(String, moving: Bool)
        case arriving(String)
    }

    static let width = 204.0, height = 104.0
    /// The ink at a strength over white: the kept tone, the soft letters, the rules.
    static func ink(_ alpha: Double) -> String {
        let channels = stride(from: 1, to: 7, by: 2).map { start -> Int in
            let hex = Tokens.ink800
            let from = hex.index(hex.startIndex, offsetBy: start)
            let value = Double(Int(hex[from..<hex.index(from, offsetBy: 2)], radix: 16) ?? 0)
            return Int((value * alpha + 255 * (1 - alpha)).rounded())
        }
        return "#" + channels.map { String(format: "%02X", $0) }.joined()
    }

    static let soft = ink(0.3), rule = ink(0.14), kept = ink(0.7), keptSoft = ink(0.25)

    let form: Form
    var cover: Cover = .none
    /// The letters' tone, and the tone of what is not done: the kept tone shows old values.
    var tone = Tokens.ink800
    var softTone = ThingFace.soft
    /// A plain face draws its ground on the whole canvas; a face that can be covered, inset, with room for the edge.
    var inset = false

    var body: some HTML {
        HTMLRaw(svg)
    }

    private var svg: String {
        let (w, h) = (Self.width.cssNumber, Self.height.cssNumber)
        let drawing = Self.draw(form, tone: tone, soft: softTone)
        guard inset else {
            return "<svg class=\"face\" width=\"\(w)\" height=\"\(h)\" viewBox=\"0 0 \(w) \(h)\" style=\"background:\(Tokens.white)\">\(drawing)</svg>"
        }
        let ripple: String = if case .movingEdge = cover { " filter=\"url(#rip)\"" } else { "" }
        let ground = "<rect x=\"5\" y=\"5\" width=\"194\" height=\"94\" fill=\"\(Tokens.white)\"\(ripple)/>"
        let top: String =
            switch cover {
            case .none, .movingEdge: ""
            case .screen(let tone, let moving):
                "<rect class=\"cv\" x=\"5\" y=\"5\" width=\"194\" height=\"94\" fill=\"\(tone)\"\(moving ? " filter=\"url(#rip)\"" : "")/>"
            case .arriving(let tone):
                MotionGroup.wrap("<rect class=\"ar-mv\" x=\"5\" y=\"5\" width=\"194\" height=\"94\" fill=\"\(tone)\" filter=\"url(#rip)\"/>", in: StudyMotion.arrive, classes: "ar-cv")
            }
        let inner: String = if case .arriving = cover { drawing } else { "<g class=\"in\">\(drawing)</g>" }
        return "<svg class=\"face\" width=\"\(w)\" height=\"\(h)\" viewBox=\"0 0 \(w) \(h)\" style=\"overflow:visible\">\(ground)\(inner)\(top)</svg>"
    }

    private static let days = Array("MTWTFSS").map(String.init)
    private static let items = ["oat milk", "apples", "rice", "coffee", "lemons"]
    private static func dayX(_ day: Int) -> Double { 22 + Double(day) * 27 }

    private static func draw(_ form: Form, tone: String, soft: String) -> String {
        switch form {
        case .empty: return ""
        case .week(let done, let today, let work): return week(done: done, today: today, work: work, tone: tone, soft: soft)
        case .list(let count, let done, let work): return list(count: count, done: done, work: work, tone: tone, soft: soft)
        case .gauge(let part, let work): return gauge(part, work: work, tone: tone)
        case .flippingWeek: return flippingWeek()
        }
    }

    private static func letter(_ day: Int, live: Bool, tone: String, soft: String) -> String {
        "<text x=\"\(dayX(day).cssNumber)\" y=\"60\" text-anchor=\"middle\" font-size=\"22\" font-weight=\"\(live ? 700 : 400)\" fill=\"\(live ? tone : soft)\">\(days[day])</text>"
    }

    private static func strike(_ day: Int, tone: String) -> String {
        let x = dayX(day)
        return "<line x1=\"\((x - 10).cssNumber)\" y1=\"53\" x2=\"\((x + 10).cssNumber)\" y2=\"53\" stroke=\"\(tone)\" stroke-width=\"2.5\"/>"
    }

    private static func week(done: Int, today: Int?, work: Int?, tone: String, soft: String) -> String {
        (0..<7).map { day -> String in
            let x = dayX(day)
            var drawn = ""
            if day == work {
                drawn += "<rect x=\"\((x - 11).cssNumber)\" y=\"34\" width=\"22\" height=\"34\" fill=\"\(Tokens.yellow500)\"/>"
            }
            drawn += letter(day, live: day < done || day == today, tone: tone, soft: soft)
            if day < done { drawn += strike(day, tone: tone) }
            if day == today {
                drawn += "<line x1=\"\((x - 9).cssNumber)\" y1=\"68\" x2=\"\((x + 9).cssNumber)\" y2=\"68\" stroke=\"\(tone)\" stroke-width=\"2.5\"/>"
            }
            return drawn
        }.joined()
    }

    private static func list(count: Int, done: Int, work: Int?, tone: String, soft: String) -> String {
        let rules = (0..<5).map {
            "<line x1=\"16\" y1=\"\(25 + $0 * 18)\" x2=\"188\" y2=\"\(25 + $0 * 18)\" stroke=\"\(rule)\" stroke-width=\"1\"/>"
        }.joined()
        return rules
            + (0..<count).map { index -> String in
                let y = 20 + index * 18
                let mark = index == work ? "<rect x=\"12\" y=\"\(y - 11)\" width=\"180\" height=\"15\" fill=\"\(Tokens.yellow500)\"/>" : ""
                let struck = index < done ? " text-decoration=\"line-through\"" : ""
                return mark + "<text x=\"16\" y=\"\(y)\" font-size=\"13\" fill=\"\(index < done ? soft : tone)\"\(struck)>\(items[index])</text>"
            }.joined()
    }

    private static func gauge(_ part: Double, work: Bool, tone: String) -> String {
        let (x, y, w, h) = (16.0, 38.0, 172.0, 22.0)
        var drawn =
            "<rect x=\"17\" y=\"39\" width=\"170\" height=\"20\" fill=\"none\" stroke=\"\(tone)\" stroke-width=\"2\"/>"
            + "<text x=\"16\" y=\"78\" font-size=\"12\" fill=\"\(ink(0.55))\">0</text><text x=\"188\" y=\"78\" font-size=\"12\" text-anchor=\"end\" fill=\"\(ink(0.55))\">100</text>"
        if part > 0 {
            drawn += "<rect x=\"\(x.cssNumber)\" y=\"\(y.cssNumber)\" width=\"\((w * part).cssNumber)\" height=\"\(h.cssNumber)\" fill=\"\(tone)\"/>"
        }
        if work {
            drawn +=
                "<rect x=\"\((x + w * part).cssNumber)\" y=\"\(y.cssNumber)\" width=\"\((w * 0.12).cssNumber)\" height=\"\(h.cssNumber)\" fill=\"\(Tokens.yellow500)\"/>"
        }
        return drawn
    }

    /// Thursday is done: the old letter folds away and the new one unfolds, 150 ms each, in the signal colour while it changes.
    private static func flippingWeek() -> String {
        let x = dayX(3)
        let others = (0..<7).filter { $0 != 3 }.map { day -> String in
            letter(day, live: day < 3, tone: Tokens.ink800, soft: soft) + (day < 3 ? strike(day, tone: Tokens.ink800) : "")
        }.joined()
        return others
            + MotionGroup.wrap("<rect x=\"\((x - 11).cssNumber)\" y=\"34\" width=\"22\" height=\"34\" fill=\"\(Tokens.yellow500)\"/>", in: StudyMotion.signal, classes: "fp-sig")
            + StudyMotion.flap("<text x=\"\(x.cssNumber)\" y=\"60\" text-anchor=\"middle\" font-size=\"22\" fill=\"\(soft)\">T</text><line x1=\"\((x - 9).cssNumber)\" y1=\"68\" x2=\"\((x + 9).cssNumber)\" y2=\"68\" stroke=\"\(Tokens.ink800)\" stroke-width=\"2.5\"/>", opening: false)
            + StudyMotion.flap("<text x=\"\(x.cssNumber)\" y=\"60\" text-anchor=\"middle\" font-size=\"22\" font-weight=\"700\" fill=\"\(Tokens.ink800)\">T</text>\(strike(3, tone: Tokens.ink800))", opening: true)
    }
}

/// A thing at true size, as Anatomy lays it out: its label, name and one line of words, on the left third; its face on
/// the rest. A dot before the words when Colour has something to say.
struct ThingCard<Face: HTML>: HTML {
    let name: String
    let words: String
    var dot: String? = nil
    let face: Face

    init(_ name: String, _ words: String, dot: String? = nil, face: Face) {
        self.name = name
        self.words = words
        self.dot = dot
        self.face = face
    }

    var body: some HTML {
        div(.class("th")) {
            div(.class("lb")) {
                b { name }
                span {
                    if let dot { i(.class("sm"), .style("background:\(dot)")) {} }
                    words
                }
            }
            div(.class("fc")) { face }
        }
    }
}

/// The moving edge's ripple, drawn once on the page and used by every face whose edge moves.
struct RippleFilter: HTML {
    var body: some HTML {
        HTMLRaw(
            "<svg width=\"0\" height=\"0\" style=\"position:absolute\" aria-hidden=\"true\"><defs><filter id=\"rip\" x=\"-5%\" y=\"-10%\" width=\"110%\" height=\"120%\"><feTurbulence type=\"fractalNoise\" baseFrequency=\".02\" numOctaves=\"2\" seed=\"4\"><animate attributeName=\"baseFrequency\" dur=\"2.4s\" values=\".016;.026;.016\" repeatCount=\"indefinite\"/></feTurbulence><feDisplacementMap in=\"SourceGraphic\" scale=\"8\" xChannelSelector=\"R\" yChannelSelector=\"G\"/></filter></defs></svg>"
        )
    }
}
