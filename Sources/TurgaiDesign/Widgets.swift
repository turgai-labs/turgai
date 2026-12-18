import SwiftUI

// The grid: square cells, four across, 12 points apart, on the screen's margins. Every block on it
// is a widget, sized in cells, never by its content, in one of four sizes; its parts in one order.

/// How many cells a widget takes.
package enum WidgetSize: String, Sendable, CaseIterable {
    /// Two across, two down: a label, a value or a line, one fact under it.
    case small
    /// The grid's width, one down: an icon, a line, one thing at its end.
    case slim
    /// The grid's width, two down: a label, a headline, a line or two under it.
    case medium
    /// The grid's width, four down: everything, its foot too.
    case large
}

/// What a widget is painted: an object's own colour, the same in both themes, or the theme's own
/// surface.
package enum WidgetTone: String, Sendable, CaseIterable {
    case yellow
    case cobalt
    case ink
    case paper
    case surface

    /// What it's painted.
    package var fill: Color {
        switch self {
        case .yellow: Color(Palette.widgetYellow)
        case .cobalt: Color(Palette.widgetCobalt)
        case .ink: Color(Palette.widgetInk)
        case .paper: Color(Palette.widgetPaper)
        case .surface: Color(Palette.surface)
        }
    }

    /// The letters on it; its quieter ones are these at the secondary level.
    package var ink: Color {
        switch self {
        case .yellow, .paper: Color(Palette.inkOnSignal)
        case .cobalt, .ink: .white
        case .surface: .primary
        }
    }
}

/// A widget grid.s cells, as wide as the grid is: four across, `gutter` apart, square.
package struct WidgetCells: Equatable, Sendable {
    package static let gutter = Spacing.medium
    package let cell: CGFloat

    package init(width: CGFloat) {
        cell = max(0, (width - 3 * Self.gutter) / 4)
    }

    /// How big a widget of `size` is.
    package func frame(of size: WidgetSize) -> CGSize {
        let two = 2 * cell + Self.gutter
        let four = 4 * cell + 3 * Self.gutter
        return switch size {
        case .small: CGSize(width: two, height: two)
        case .slim: CGSize(width: four, height: cell)
        case .medium: CGSize(width: four, height: two)
        case .large: CGSize(width: four, height: four)
        }
    }
}

/// The grid: its widgets in reading order, side by side while they fit its width, `gutter` apart;
/// one that doesn't fit starts the next row, and a row is as tall as its tallest. Each widget is
/// offered the grid's width and takes its own cells of it, so two smalls share a row, a small
/// before a wider one keeps its half, and every other size takes the row.
///
/// It knows nothing of its widgets but the sizes they take, which reach it through whatever wraps
/// them, as SwiftUI's reordering does.
package struct WidgetGrid: Layout {
    package init() {}

    package func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let placed = Self.places(of: Self.sizes(of: subviews, width: width), width: width)
        return CGSize(width: width, height: placed.map(\.maxY).max() ?? 0)
    }

    package func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let offered = ProposedViewSize(width: bounds.width, height: nil)
        let placed = Self.places(of: Self.sizes(of: subviews, width: bounds.width), width: bounds.width)
        for (subview, place) in zip(subviews, placed) {
            subview.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: offered)
        }
    }

    /// The size each of `subviews` takes, offered a grid `width` wide.
    private static func sizes(of subviews: Subviews, width: CGFloat) -> [CGSize] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
    }

    /// Where widgets of `sizes` go on a grid `width` wide, in their order.
    package static func places(of sizes: [CGSize], width: CGFloat) -> [CGRect] {
        let gutter = WidgetCells.gutter
        var origin = CGPoint.zero
        var rowHeight: CGFloat = 0
        return sizes.map { size in
            // Compared to the point: cells add up to the grid's width only up to rounding.
            if origin.x > 0, (origin.x + size.width).rounded() > width.rounded() {
                origin = CGPoint(x: 0, y: origin.y + rowHeight + gutter)
                rowHeight = 0
            }
            defer {
                origin.x += size.width + gutter
                rowHeight = max(rowHeight, size.height)
            }
            return CGRect(origin: origin, size: size)
        }
    }
}

/// A widget's cells: offered a grid's width, it takes the cells of its size there, whatever it
/// holds, and its content fills them.
private struct WidgetCellsFrame: Layout {
    let size: WidgetSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        WidgetCells(width: proposal.width ?? 0).frame(of: size)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

/// A widget's head: its object's icon and name in capitals, and › for opening it. On a slim widget,
/// only its icon.
package struct Kicker: View {
    let icon: String?
    let label: String
    let size: WidgetSize

    package init(icon: String?, label: String, size: WidgetSize) {
        self.icon = icon
        self.label = label
        self.size = size
    }

    package var body: some View {
        HStack(spacing: Spacing.small) {
            if let icon { Image(systemName: icon).font(.label) }
            if size != .slim {
                Text(label).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.label)
            }
        }
        .asLabel()
        .accessibilityElement(children: .combine)
    }
}

/// A widget: its head, then what it shows, padded 16 all round, from its top; what doesn't fit is
/// cut at its foot. Its size and its tone are its own.
package struct Widget<Content: View>: View {
    let size: WidgetSize
    let tone: WidgetTone
    let kicker: Kicker
    @ViewBuilder let content: Content

    package init(
        _ label: String, icon: String? = nil, size: WidgetSize, tone: WidgetTone, @ViewBuilder content: () -> Content
    ) {
        self.size = size
        self.tone = tone
        self.kicker = Kicker(icon: icon, label: label, size: size)
        self.content = content()
    }

    package var body: some View {
        WidgetCellsFrame(size: size) { face }
    }

    /// What it shows, painted, in whatever cells it takes.
    private var face: some View {
        Group {
            switch size {
            case .slim:
                HStack(spacing: Spacing.medium) {
                    kicker
                    content.frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, Spacing.large)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            case .small, .medium, .large:
                VStack(alignment: .leading, spacing: Spacing.small) {
                    kicker
                    content
                }
                .padding(Spacing.large)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .foregroundStyle(tone.ink)
        .background(tone.fill, in: .rect(cornerRadius: Corner.panel, style: .continuous))
        .overlay { WidgetPadding(size: size) }
        .clipShape(.rect(cornerRadius: Corner.panel, style: .continuous))
    }
}

/// A widget's padding, shaded while measures are shown: 16 points all round; a slim one's, at its
/// sides.
private struct WidgetPadding: View {
    @Environment(\.showsMeasures) private var showsMeasures
    let size: WidgetSize

    var body: some View {
        if showsMeasures {
            switch size {
            case .slim:
                HStack(spacing: 0) {
                    Measure.space.frame(width: Spacing.large)
                    Spacer(minLength: 0)
                    Measure.space.frame(width: Spacing.large)
                }
                .allowsHitTesting(false)
            case .small, .medium, .large:
                Rectangle().strokeBorder(Measure.space, lineWidth: Spacing.large).allowsHitTesting(false)
            }
        }
    }
}

/// A widget's headline: what it says, in a line or two.
package struct WidgetHeadline: View {
    let text: String

    package init(_ text: String) {
        self.text = text
    }

    package var body: some View {
        Text(text).font(.heading).lineLimit(2)
    }
}

/// A widget's value: a number, big, and its unit beside it on the same baseline.
package struct WidgetValue: View {
    let value: String
    let unit: String?

    package init(_ value: String, unit: String? = nil) {
        self.value = value
        self.unit = unit
    }

    package var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.tight) {
            Text(value).font(.value)
            if let unit { Text(unit).font(.strong) }
        }
        .lineLimit(1)
    }
}

/// One of a widget's rows: what it is, and a fact at its end, on a band a shade lighter than the
/// widget, so a list reads as rows without lines between them.
package struct WidgetRow: View {
    let text: String
    let end: String?

    package init(_ text: String, end: String? = nil) {
        self.text = text
        self.end = end
    }

    package var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text(text).font(.support).lineLimit(1)
            Spacer(minLength: Spacing.small)
            if let end { Text(end).font(.meta) }
        }
        .padding(.horizontal, Spacing.medium)
        .padding(.vertical, Spacing.small)
        .background(.white.opacity(0.35), in: .rect(cornerRadius: Corner.well, style: .continuous))
    }
}

/// A widget's foot: the last thing it says, at its bottom, the spare height above it.
package struct WidgetFoot: View {
    let text: String

    package init(_ text: String) {
        self.text = text
    }

    package var body: some View {
        Text(text)
            .font(.meta)
            .foregroundStyle(.secondary)
            .frame(maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// A widget's quiet line: a fact under its headline or value.
package struct WidgetLine: View {
    let text: String

    package init(_ text: String) {
        self.text = text
    }

    package var body: some View {
        Text(text).font(.support).foregroundStyle(.secondary).lineLimit(2)
    }
}
