import SwiftUI

// How a screen is arranged: one margin; rows on three columns; a list's rows on the ground, hairlines
// between them; a section's title close over its list. Screens are made of these, so every one has the same grid.

/// The screen's margin: where everything starts, and where everything ends on the other side. It's
/// the system's own, the one its titles and bars keep, on every device: never one of ours.
package enum Margin {
    /// The system's margin on an iPhone, as its title and bars keep it: for the book's sums only.
    package static let onIPhone: CGFloat = 16
}

extension EnvironmentValues {
    /// Whether what's drawn also shows its measures: margins, paddings and insets shaded, a line
    /// every 4 points, so a screen can be checked against the design system.
    @Entry package var showsMeasures = false
}

/// What measures are drawn in.
package enum Measure {
    /// A margin, a padding or an inset.
    package static let space = Color.red.opacity(0.18)
    /// The 4-point rows.
    package static let row = Color.red.opacity(0.14)
}

/// The space above and below what's measured, shaded: `top` and `bottom` points.
private struct VerticalSpace: ViewModifier {
    @Environment(\.showsMeasures) private var showsMeasures
    let top: CGFloat
    let bottom: CGFloat

    func body(content: Content) -> some View {
        content.overlay {
            if showsMeasures {
                VStack(spacing: 0) {
                    Measure.space.frame(height: top)
                    Spacer(minLength: 0)
                    Measure.space.frame(height: bottom)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    /// Its space above and below, shaded while measures are shown.
    package func measuringVertical(top: CGFloat, bottom: CGFloat) -> some View {
        modifier(VerticalSpace(top: top, bottom: bottom))
    }
}

/// A screen's content on the screen's margins, both sides, worked out from how wide it is; what's
/// inside reads them.
private struct ScreenMargins: ViewModifier {
    @Environment(\.showsMeasures) private var showsMeasures
    /// How wide what's set is, and how wide with its margins: the margin is half the difference.
    @State private var inner: CGFloat = 0
    @State private var outer: CGFloat = 0

    func body(content: Content) -> some View {
        let margin = max(0, (outer - inner) / 2)
        content
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                inner = $0
            }
            .scenePadding(.horizontal)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                outer = $0
            }
            .overlay {
                if showsMeasures { MarginsAndRows(margin: margin).allowsHitTesting(false) }
            }
    }
}

/// A screen's margins, shaded, and a line every 4 points across it.
private struct MarginsAndRows: View {
    let margin: CGFloat

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(x: 0, y: 0, width: margin, height: size.height)), with: .color(Measure.space))
            context.fill(
                Path(CGRect(x: size.width - margin, y: 0, width: margin, height: size.height)),
                with: .color(Measure.space))
            var y: CGFloat = 0
            while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.5)), with: .color(Measure.row))
                y += 4
            }
        }
    }
}

extension View {
    /// Set on the screen's margins.
    package func onScreenMargins() -> some View { modifier(ScreenMargins()) }
}

/// Where a row's text starts in its list: on the margin, or after a mark's column.
package enum TextColumn: Sendable {
    case atEdge
    case afterMark
}

/// A row: a mark in its column, then its text, a title and up to two lines under it, then what's at
/// its end, all three columns in the same place on every row. Its height is its text's and its
/// inset's, so a row of one line is as tall as every other.
package struct Row<Mark: View, End: View>: View {
    private let inset = Spacing.row
    @ScaledMetric(relativeTo: .body) private var markSide = Size.mark
    let title: String
    let detail: String?
    let titleWeight: Font.Weight?
    @ViewBuilder let mark: Mark
    @ViewBuilder let end: End

    package init(
        _ title: String, detail: String? = nil, titleWeight: Font.Weight? = nil, @ViewBuilder mark: () -> Mark,
        @ViewBuilder end: () -> End
    ) {
        self.title = title
        self.detail = detail
        self.titleWeight = titleWeight
        self.mark = mark()
        self.end = end()
    }

    package var body: some View {
        HStack(spacing: Spacing.column) {
            if Mark.self != EmptyView.self {
                mark.frame(width: markSide)
            }
            VStack(alignment: .leading, spacing: Spacing.tight / 2) {
                Text(title).font(.text).fontWeight(titleWeight).lineLimit(1)
                if let detail {
                    Text(detail).font(.support).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: Spacing.small)
            end.foregroundStyle(.secondary)
        }
        .padding(.vertical, inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .measuringVertical(top: inset, bottom: inset)
    }
}

extension Row where Mark == EmptyView, End == EmptyView {
    package init(_ title: String, detail: String? = nil, titleWeight: Font.Weight? = nil) {
        self.init(title, detail: detail, titleWeight: titleWeight, mark: { EmptyView() }, end: { EmptyView() })
    }
}

extension Row where Mark == EmptyView {
    package init(
        _ title: String, detail: String? = nil, titleWeight: Font.Weight? = nil, @ViewBuilder end: () -> End
    ) {
        self.init(title, detail: detail, titleWeight: titleWeight, mark: { EmptyView() }, end: end)
    }
}

extension Spacing {
    /// Between a row's columns: its mark and its text, its text and its end.
    package static let column: CGFloat = medium
}

/// The rows of one list, on the ground, from margin to margin: each row's text on its column;
/// between rows, a hairline from where their text starts to the margin, but none next to the open
/// one, whose fill sets it apart. Each row draws its own part, so a long list stays lazy.
package struct RowList<Data: RandomAccessCollection, Content: View>: View
where Data.Element: Identifiable {
    @ScaledMetric(relativeTo: .body) private var markSide = Size.mark
    let data: Data
    let column: TextColumn
    let isOpen: (Data.Element) -> Bool
    let content: (Data.Element) -> Content

    /// `data`'s rows, their text on `column`; the one `isOpen` says is open, if one is, with no
    /// hairline next to it.
    package init(
        _ data: Data, column: TextColumn, isOpen: @escaping (Data.Element) -> Bool = { _ in false },
        @ViewBuilder content: @escaping (Data.Element) -> Content
    ) {
        self.data = data
        self.column = column
        self.isOpen = isOpen
        self.content = content
    }

    package var body: some View {
        let rows = Array(data)
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
            content(item)
                .overlay(alignment: .top) {
                    if index > 0, !isOpen(item), !isOpen(rows[index - 1]) {
                        Rectangle().fill(.separator).frame(height: 0.5).padding(.leading, textOffset)
                    }
                }
        }
    }

    /// How far the text starts from the margin.
    private var textOffset: CGFloat {
        switch column {
        case .atEdge: 0
        case .afterMark: markSide + Spacing.column
        }
    }
}

/// A section's title over what it heads: bold, on the margin, close to what it heads and far from
/// what's before; what it does at its end, when it does something.
package struct SectionTitle<Accessory: View>: View {
    let title: String
    @ViewBuilder let accessory: Accessory

    package init(_ title: String, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.accessory = accessory()
    }

    package var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text(title).font(.sectionTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            accessory.font(.text).foregroundStyle(.secondary)
        }
        .padding(.top, Spacing.section)
        .padding(.bottom, Spacing.small)
        .measuringVertical(top: Spacing.section, bottom: Spacing.small)
    }
}

extension SectionTitle where Accessory == EmptyView {
    package init(_ title: String) {
        self.init(title, accessory: { EmptyView() })
    }
}

/// A screen's one column: its parts down the screen's margins, scrolling as one, air at its foot.
/// Only the parts in view are built.
package struct ScreenColumn<Content: View>: View {
    let closeness: Closeness
    let content: Content

    /// Its parts as close as what they are to each other says: each spacing itself, unless said.
    package init(_ closeness: Closeness = .adjoining, @ViewBuilder content: () -> Content) {
        self.closeness = closeness
        self.content = content()
    }

    package var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: closeness.points) { content }
                .onScreenMargins()
                .padding(.bottom, Spacing.section)
        }
    }
}

/// A screen of one thing standing alone: centred while it fits, on the screen's margins with a
/// page's air above and below it; scrolling once it doesn't, as with large text.
package struct ScreenCentre<Content: View>: View {
    let content: Content

    package init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    package var body: some View {
        ScrollView {
            content
                .onScreenMargins()
                .padding(.vertical, Spacing.page)
                .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// What a page is about, under its title: a few lines, quieter than what follows, apart from it.
package struct Lede: View {
    let text: String

    package init(_ text: String) {
        self.text = text
    }

    package var body: some View {
        Text(text)
            .font(.text)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Spacing.small)
            .padding(.bottom, Spacing.large)
            .measuringVertical(top: Spacing.small, bottom: Spacing.large)
    }
}

/// A fact a page tells: what it is, and what it says.
package struct Fact: Identifiable, Equatable, Sendable {
    package let label: String
    package let value: String

    package var id: String { label }

    package init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }
}

/// Facts, each a row of a list: what it is, small and quiet, over what it says. One block, its rows
/// touching, wherever it's put.
package struct FactList: View {
    private let inset = Spacing.row
    let facts: [Fact]

    package init(_ facts: [Fact]) {
        self.facts = facts
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RowList(facts, column: .atEdge) { fact in
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text(fact.label).font(.meta).foregroundStyle(.secondary)
                    Text(fact.value).font(.text).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, inset)
                .frame(maxWidth: .infinity, alignment: .leading)
                .measuringVertical(top: inset, bottom: inset)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A field: what it's for, small and quiet, over what's typed, in a well of its own a finger's worth
/// tall at the least; under it, when there's one, a note on what it takes.
package struct LabelledField<Field: View>: View {
    @ScaledMetric(relativeTo: .body) private var control = Size.control
    let label: String
    let note: String?
    let field: Field

    package init(_ label: String, note: String? = nil, @ViewBuilder field: () -> Field) {
        self.label = label
        self.note = note
        self.field = field()
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(label).font(.meta).foregroundStyle(.secondary)
            field
                .textFieldStyle(.plain)
                .font(.text)
                .padding(.horizontal, Spacing.medium)
                .padding(.vertical, Spacing.small)
                .frame(maxWidth: .infinity, minHeight: control, alignment: .leading)
                .background(.fill.tertiary, in: .rect(cornerRadius: Corner.well, style: .continuous))
            if let note {
                Text(note).font(.support).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
