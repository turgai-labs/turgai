import SwiftUI

/// A space's color, one of the brand's signals, worked out from its name: the same name has the
/// same one wherever and whenever it's shown.
package enum SpaceHue: CaseIterable, Equatable {
    case coral
    case yellow
    case blue

    package init(name: String) {
        let hash = name.utf16.reduce(Int32(0)) { hash, unit in (hash &<< 5) &- hash &+ Int32(unit) }
        self = Self.allCases[Int(hash.magnitude % UInt32(Self.allCases.count))]
    }
}

/// How a stamp is drawn: filled with its color, for what's shown, or only its outline.
package enum StampFill: Equatable {
    case filled
    case outlined
}

/// How big a stamp is drawn: a tile's, on a rail, in a list or a toolbar; or a heading's, beside
/// a large title.
package enum MarkScale: Sendable {
    case tile
    case heading

    /// Its stamp's letter.
    var letter: Font {
        switch self {
        case .tile: .mark
        case .heading: .markLarge
        }
    }
}

/// A stamp with a letter on it, at `scale`: its side grows with the text it sits by.
private struct StampedLetter<Background: View>: View {
    @ScaledMetric(relativeTo: .title3) private var tileSide = Size.mark
    @ScaledMetric(relativeTo: .largeTitle) private var headingSide = Size.control
    let letter: String
    let ink: Color
    let scale: MarkScale
    @ViewBuilder let background: Background

    var body: some View {
        Text(letter)
            .font(scale.letter)
            .foregroundStyle(ink)
            .frame(width: side, height: side)
            .background { background }
            .contentShape(.rect)
    }

    private var side: CGFloat {
        switch scale {
        case .tile: tileSide
        case .heading: headingSide
        }
    }
}

/// A space's mark: its initial on a stamp of its color, or, outlined, in its deep shade inside the
/// stamp's outline.
package struct SpaceMark: View {
    let initial: String
    let hue: SpaceHue
    let lean: Lean
    let fill: StampFill
    let scale: MarkScale

    package init(initial: String, hue: SpaceHue, lean: Lean, fill: StampFill, scale: MarkScale = .tile) {
        self.initial = initial
        self.hue = hue
        self.lean = lean
        self.fill = fill
        self.scale = scale
    }

    package var body: some View {
        StampedLetter(letter: initial, ink: fill == .filled ? hue.ink : hue.deep, scale: scale) {
            switch fill {
            case .filled: StampBackground(color: hue.color, lean: lean)
            case .outlined: StampOutline(color: hue.deep, lean: lean)
            }
        }
    }
}

/// A person's mark: their initial on a stamp of their messages' yellow.
package struct PersonMark: View {
    let initial: String
    let scale: MarkScale

    package init(initial: String, scale: MarkScale = .tile) {
        self.initial = initial
        self.scale = scale
    }

    package var body: some View {
        StampedLetter(letter: initial, ink: .inkOnSignal, scale: scale) {
            StampBackground(color: .bubbleYours, lean: Lean(degrees: 4))
        }
    }
}
