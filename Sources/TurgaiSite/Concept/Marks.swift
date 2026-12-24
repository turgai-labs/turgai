import Elementary

/// A row of marks, one for each of something: done ones filled, the one being worked on in the signal colour, the one
/// waiting for you a ring in it, the rest open. A week on a thing, the steps of a routine, the patterns all draw it.
struct Marks: HTML {
    enum Mark { case done, now, waiting, open }

    let marks: [Mark]
    var ink = Tokens.ink800
    var radius = 6.5
    /// How far apart the marks' centres are.
    var pitch = 19.0
    var openStroke = 1.5
    var openOpacity = 0.6
    var waitingStroke = 1.5
    /// The dot inside the waiting ring, if it has one.
    var waitingDot: Double? = nil

    /// A week: so many days done, today in the signal colour, the rest open.
    static func week(done: Int) -> [Mark] {
        Array(repeating: .done, count: done) + [.now] + Array(repeating: .open, count: max(0, 6 - done))
    }

    var body: some HTML {
        let width = pitch * Double(marks.count - 1) + radius * 2 + 2
        HTMLRaw(
            "<svg width=\"\(width.cssNumber)\" height=\"\((radius * 2 + 2).cssNumber)\" style=\"display:block\" aria-hidden=\"true\">\(drawn)</svg>"
        )
    }

    private var drawn: String {
        marks.enumerated().map { index, mark -> String in
            let x = (radius + 1 + Double(index) * pitch).cssNumber
            let y = (radius + 1).cssNumber
            let circle = { (r: Double, rest: String) in "<circle cx=\"\(x)\" cy=\"\(y)\" r=\"\(r.cssNumber)\" \(rest)/>" }
            return switch mark {
            case .done: circle(radius, "fill=\"\(ink)\"")
            case .now: circle(radius, "fill=\"\(Tokens.yellow500)\"")
            case .waiting:
                circle(radius - waitingStroke / 2, "fill=\"none\" stroke=\"\(Tokens.yellow500)\" stroke-width=\"\(waitingStroke.cssNumber)\"")
                    + (waitingDot.map { circle($0, "fill=\"\(Tokens.yellow500)\"") } ?? "")
            case .open:
                circle(
                    radius - openStroke / 2,
                    "fill=\"none\" stroke=\"\(ink)\" stroke-width=\"\(openStroke.cssNumber)\" opacity=\"\(openOpacity.cssNumber)\"")
            }
        }.joined()
    }
}
