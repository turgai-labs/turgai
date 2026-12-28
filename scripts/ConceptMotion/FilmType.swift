import BlinkCoreText
import CoreText

/// The type the concept sets Turgai's screens in, as its page on how it feels has it: five sizes in two weights, with the
/// room each takes between its letters and its lines. What's drawn picks a step, never a size.
enum Step {
    /// The one thing that leads.
    case hero
    /// A page's title.
    case headline
    /// A section's title.
    case title
    /// A widget's one line that leads: a section's title, in bold.
    case value
    /// Words and values.
    case text
    /// A label, in capitals.
    case sign
    /// Helpers and metadata.
    case small

    var size: Double {
        switch self {
        case .hero: 68
        case .headline: 34
        case .title, .value: 24
        case .text: 17
        case .sign, .small: 14
        }
    }
    var height: Double {
        switch self {
        case .hero: 68
        case .headline: 40
        case .title, .value: 28
        case .text: 24
        case .sign, .small: 20
        }
    }
    var weight: Font.Weight {
        switch self {
        case .hero, .headline, .value, .sign: .bold
        case .title, .text, .small: .regular
        }
    }
    var tracking: Double {
        switch self {
        case .hero: -0.04
        case .headline: -0.03
        case .title, .value: -0.02
        case .text: -0.01
        case .sign: 0.06
        case .small: 0
        }
    }
}

/// How many of the film's points one of the concept's is, by how far away what's drawn is: every size and every room on
/// it grows together, so what belongs together stays together.
enum Points {
    /// The film's own words.
    static let film = 2.0
    /// The app, in its window's points.
    static let app = 1.5
    /// The concept's home device, read across a room.
    static let home = 1.45
}

extension Look {
    func font(_ step: Step, _ points: Double) -> Font {
        font(Distance(clamping: step.size * points), step.weight).tracking(step.tracking)
    }
    func set(_ string: String, _ step: Step, _ points: Double, _ color: Color? = nil) -> Text {
        Text(string).font(font(step, points)).color(color ?? theme.ink)
    }
    /// How wide a line is, as it's drawn.
    func width(_ string: String, _ step: Step, _ points: Double) -> Double {
        let font = font(step, points)
        let line = CTLineCreateWithAttributedString(
            CFAttributedStringCreate(
                nil, string as CFString, Font.attributes(font.coreText, tracking: font.tracking * font.size.points)))
        return CTLineGetTypographicBounds(line, nil, nil, nil) - font.tracking * font.size.points
    }
}

/// Lines that belong together, one under another from its top left, each as high as its step, and the room between them.
struct Lettering: Element {
    enum Part {
        case line(String, Step, Color)
        /// Room, in the concept's points: 4 and 8 inside a group, 24 between groups, 32 between parts.
        case room(Double)
    }

    let look: Look
    let points: Double
    let width: Double
    let parts: [Part]

    init(_ look: Look, _ points: Double, width: Double = 1000, _ parts: [Part]) {
        (self.look, self.points, self.width, self.parts) = (look, points, width, parts)
    }

    static func height(_ parts: [Part], _ points: Double) -> Double {
        parts.reduce(0) { height, part in
            switch part {
            case .line(let text, let step, _):
                height + step.height * points * Double(text.split(separator: "\n", omittingEmptySubsequences: false).count)
            case .room(let room): height + room * points
            }
        }
    }

    private var lines: [(text: String, step: Step, color: Color, middle: Double)] {
        var (lines, top) = ([(text: String, step: Step, color: Color, middle: Double)](), 0.0)
        for part in parts {
            switch part {
            case .line(let text, let step, let color):
                for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                    lines.append((String(line), step, color, top + step.height * points / 2))
                    top += step.height * points
                }
            case .room(let room): top += room * points
            }
        }
        return lines
    }

    var body: some Element {
        Ground(size: Canvas.box(width, Self.height(parts, points))) {
            for line in lines {
                look.set(line.text, line.step, points, line.color).at(Point(x: 0, y: line.middle), anchor: .leading)
            }
        }
    }
}
