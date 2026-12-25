/// What Turgai gives you, a chapter each, in page order: found in one story, of the app being asked for something, which
/// moves behind them as the page is scrolled. `scripts/ConceptMotion` draws it, by the same chapters.
enum Chapter: String, CaseIterable {
    /// Agents that add to your product what you ask for.
    case agents
    /// Live objects, rather than answers.
    case objects
    /// Objects and agents using one another.
    case together
    /// A page for an object.
    case pages
    /// Worlds with people, agents, objects and rules of their own.
    case spaces
    /// Objects that are as they were when what they ran on stops.
    case lasting
    /// Objects that live without an agent, or the app.
    case independent
    /// Objects on screens of your own.
    case extended

    /// From where to where in the story it shows: each takes as much of it as the way to the next.
    var part: ClosedRange<Double> {
        let start = Double(Self.allCases.firstIndex(of: self)! * 2)
        return start...start + 1
    }

    /// How long the story is.
    static var length: Double { Double(allCases.count * 2 - 1) }

    enum Side { case left, right }

    /// Which side of the app's window its words are on: the one it isn't about, which is out of focus, or beside the
    /// app once it's small.
    var words: Side {
        switch self {
        case .agents, .pages, .lasting, .independent, .extended: .left
        case .objects, .together, .spaces: .right
        }
    }
}

/// Every place the page snaps to, in scroll order.
enum Stop {
    /// The sky with the big wordmark.
    case sky
    /// The sky with the headline, after the wordmark has become the logo.
    case headline
    case chapter(Chapter)
    /// The last page, at night. It has nowhere further to go.
    case closing

    /// The anchor id the page uses for this stop. Arrows are named after it (`go-<id>`), so no id may read like
    /// a "back to top" button: ad blockers' annoyance lists hide elements called `go-top` and the like.
    var id: String {
        switch self {
        case .sky: "sky"
        case .headline: "start"
        case .chapter(let chapter): chapter.rawValue
        case .closing: "end"
        }
    }
}

/// A stop the visitor can leave by the arrow: those that hold still. The story moves with the scrolling itself.
enum Departure: CaseIterable {
    case sky, headline

    var stop: Stop {
        switch self {
        case .sky: .sky
        case .headline: .headline
        }
    }

    var next: Stop {
        switch self {
        case .sky: .headline
        case .headline: Chapter.allCases.first.map(Stop.chapter) ?? .closing
        }
    }
}

/// The scroll timelines sections name, which what's fixed on the page follows.
enum Timeline: CaseIterable {
    case intro, story, closing

    var name: String {
        switch self {
        case .intro: "--intro"
        case .story: "--story"
        case .closing: "--closing"
        }
    }
}
