import SwiftUI

// How what's on a screen is arranged, said by what things are to each other: within one item, a
// label and what it labels, the items of a group, groups. Screens say that; only these parts know
// how far apart it puts them.

/// What stacked things are to each other, which says how close they are.
package enum Closeness: Sendable {
    /// Each spaces itself: no room between.
    case adjoining
    /// Inside one item: a title and the line under it; an icon and its word.
    case oneItem
    /// A label and what it labels; things packed in a row, like a field and its button.
    case labelled
    /// The items of a group: rows, messages, fields.
    case items
    /// Groups: a screen's sections.
    case groups

    var points: CGFloat {
        switch self {
        case .adjoining: 0
        case .oneItem: Spacing.tight
        case .labelled: Spacing.small
        case .items: Spacing.medium
        case .groups: Spacing.section
        }
    }
}

/// Things one under another, as close as what they are to each other says.
package struct Column<Content: View>: View {
    let closeness: Closeness
    let alignment: HorizontalAlignment
    let content: Content

    package init(
        _ closeness: Closeness, alignment: HorizontalAlignment = .leading, @ViewBuilder content: () -> Content
    ) {
        self.closeness = closeness
        self.alignment = alignment
        self.content = content()
    }

    package var body: some View {
        VStack(alignment: alignment, spacing: closeness.points) { content }
    }
}

/// Things one after another, as close as what they are to each other says.
package struct Inline<Content: View>: View {
    let closeness: Closeness
    let alignment: VerticalAlignment
    let content: Content

    package init(
        _ closeness: Closeness, alignment: VerticalAlignment = .center, @ViewBuilder content: () -> Content
    ) {
        self.closeness = closeness
        self.alignment = alignment
        self.content = content()
    }

    package var body: some View {
        HStack(alignment: alignment, spacing: closeness.points) { content }
    }
}

extension View {
    /// A window at least `size` big.
    package func windowMinimum(_ size: WindowSize) -> some View {
        frame(minWidth: size.minimum.width, minHeight: size.minimum.height)
    }
}

/// How small a window can be, by what it shows.
package enum WindowSize: Sendable {
    /// The app's main window: its spaces beside a conversation.
    case main
    /// A list in a window of its own.
    case list
    /// A page in a window of its own.
    case page
    /// A card to read, code and all.
    case card

    var minimum: CGSize {
        switch self {
        case .main: CGSize(width: 640, height: 480)
        case .list: CGSize(width: 320, height: 400)
        case .page: CGSize(width: 320, height: 240)
        case .card: CGSize(width: 480, height: 400)
        }
    }
}

/// Why what was asked didn't work, where it was asked: in the accent, said plainly.
package struct ProblemText: View {
    let text: String

    package init(_ text: String) {
        self.text = text
    }

    package var body: some View {
        Text(verbatim: text)
            .font(.support)
            .foregroundStyle(Color.turgaiAccent)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A problem across a screen, on its margins, a little apart from what's above and below it.
package struct ProblemLine: View {
    let text: String

    package init(_ text: String) {
        self.text = text
    }

    package var body: some View {
        ProblemText(text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onScreenMargins()
            .padding(.vertical, Spacing.small)
    }
}

/// Where something will be shown once it's here: waiting for it, and, when it's worth saying, for
/// what.
package struct LoadingScreen: View {
    let what: String?

    package init(_ what: String? = nil) {
        self.what = what
    }

    package var body: some View {
        VStack(spacing: Spacing.small) {
            ProgressView()
            if let what { Text(verbatim: what).font(.support).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Where something would be shown that has nothing yet: what isn't there, and, when there's more to
/// say, a word about it. Nothing's wrong.
package struct EmptyScreen: View {
    let what: String
    let note: String?

    package init(_ what: String, note: String? = nil) {
        self.what = what
        self.note = note
    }

    package var body: some View {
        ContentUnavailableView {
            Label(what, systemImage: "circle.dashed")
        } description: {
            if let note { Text(verbatim: note) }
        }
    }
}

/// Where something would be shown that can't be: what it is, and why, as it was said.
package struct ErrorScreen: View {
    let what: String
    let why: String

    package init(_ what: String, why: String) {
        self.what = what
        self.why = why
    }

    package var body: some View {
        ContentUnavailableView(what, systemImage: "exclamationmark.bubble", description: Text(verbatim: why))
    }
}

/// A note at a screen's top, over what's open: its words, and at its end what it offers, on a glass
/// panel of its own, on the screen's margins.
package struct TopBanner<End: View>: View {
    let text: String
    let end: End

    package init(_ text: String, @ViewBuilder end: () -> End) {
        self.text = text
        self.end = end()
    }

    package var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text(text).font(.support).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            end
        }
        .padding(Spacing.large)
        .glassEffect(in: .rect(cornerRadius: Corner.panel))
        .onScreenMargins()
        .padding(.top, Spacing.small)
    }
}

/// Where a part of a page is: the first; the first of a new part, apart from what's before; or
/// going on with the part before, close under it.
package enum PartPlace: Sendable {
    case first
    case startsPart
    case goesOn

    var before: CGFloat {
        switch self {
        case .first: 0
        case .startsPart: Spacing.section
        case .goesOn: Spacing.small
        }
    }
}

/// A page's blocks, as a page reads: each apart from what's before it, or close under it, by where
/// it is. Only the blocks in view are built.
package struct PartedColumn<Data: RandomAccessCollection, Block: View>: View where Data.Element: Identifiable {
    let data: Data
    let place: (Data.Element) -> PartPlace
    let block: (Data.Element) -> Block

    package init(
        _ data: Data, place: @escaping (Data.Element) -> PartPlace,
        @ViewBuilder block: @escaping (Data.Element) -> Block
    ) {
        self.data = data
        self.place = place
        self.block = block
    }

    package var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(data) { item in block(item).padding(.top, place(item).before) }
        }
    }
}

/// A page to read: as wide as a comfortable line, on the screen's margins, with air at its top and
/// foot, scrolling as one.
package struct ReadingPage<Content: View>: View {
    @ScaledMetric(relativeTo: .body) private var readable = Size.readable
    let content: Content

    package init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    package var body: some View {
        ScrollView {
            content
                .frame(maxWidth: readable, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onScreenMargins()
                .padding(.vertical, Spacing.section)
        }
    }
}

/// Code, as a page shows it: its language over it, small; the code on a quiet well, scrolling across
/// when it's wider than the page.
package struct CodeBlock: View {
    let language: String
    let code: String

    package init(language: String, code: String) {
        self.language = language
        self.code = code
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(language).asLabel()
            ScrollView(.horizontal) {
                Text(code)
                    .font(.code)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .padding(Spacing.large)
            }
            .background(.fill.tertiary, in: .rect(cornerRadius: Corner.well))
        }
    }
}

/// A heading's title: large, on one line.
package struct HeadingTitle: View {
    let title: String

    package init(_ title: String) {
        self.title = title
    }

    package var body: some View {
        Text(title).font(.display).lineLimit(1).foregroundStyle(.primary)
    }
}

/// A heading's title that opens a menu: large, on one line, ⌄ after it.
package struct MenuHeadingTitle: View {
    let title: String

    package init(_ title: String) {
        self.title = title
    }

    package var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.tight) {
            HeadingTitle(title)
            Image(systemName: "chevron.down").font(.strong).foregroundStyle(.secondary)
        }
        .contentShape(.rect)
    }
}

/// A row's stamp while it's the open one: its colour, leaning by `lean`, reaching a little into the
/// margin so the row's words stay on it.
package struct RowStamp: View {
    let color: Color
    let lean: Lean

    package init(color: Color, lean: Lean) {
        self.color = color
        self.lean = lean
    }

    package var body: some View {
        StampBackground(color: color, lean: lean).padding(.horizontal, -Spacing.tight)
    }
}

/// That there's something new: a small dot in the accent.
package struct UnreadDot: View {
    @ScaledMetric(relativeTo: .body) private var side = Size.dot

    package init() {}

    package var body: some View {
        Circle().fill(Color.turgaiAccent).frame(width: side, height: side)
    }
}

/// That there's something new in what it's on: a dot ringed in white, on its corner.
package struct UnreadBadge: View {
    @ScaledMetric(relativeTo: .body) private var side = Size.dot

    package init() {}

    package var body: some View {
        Circle().fill(Color.turgaiAccent).frame(width: side, height: side)
            .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
            .offset(x: side / 2, y: -side / 2)
    }
}

/// A mark's frame, at a title's size, pressed anywhere a finger's worth around it, taking no more
/// room.
private struct MarkFrame: ViewModifier {
    @ScaledMetric(relativeTo: .title3) private var side = Size.mark

    func body(content: Content) -> some View {
        content.frame(width: side, height: side).tapArea(around: side)
    }
}

extension View {
    /// Set as a mark is, at a title's size; pressed anywhere a finger's worth around it.
    package func mark() -> some View { modifier(MarkFrame()) }
}

/// A rule between a panel's columns, short of their ends.
package struct ColumnRule: View {
    package init() {}

    package var body: some View {
        Divider().padding(.vertical, Spacing.small)
    }
}

/// Marks down a rail: close together; what acts on them a step further after the last; as broad as
/// a mark and the room around it, so what's drawn just outside one isn't cut off. Only the marks in
/// view are built.
package struct MarkRail<Marks: View, Foot: View>: View {
    @ScaledMetric(relativeTo: .title3) private var mark = Size.mark
    let marks: Marks
    let foot: Foot

    package init(@ViewBuilder marks: () -> Marks, @ViewBuilder foot: () -> Foot) {
        self.marks = marks()
        self.foot = foot()
    }

    package var body: some View {
        ScrollView {
            LazyVStack(spacing: Spacing.small) {
                marks
                VStack(spacing: Spacing.tight) { foot }.padding(.top, Spacing.tight)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.medium)
        }
        .scrollIndicators(.never)
        .frame(width: mark + Spacing.section)
    }
}

/// A settings row's label: its glyph on a small tile of `tint`, its title, and › for the page it
/// opens.
package struct SettingsRowLabel: View {
    @ScaledMetric(relativeTo: .body) private var tile = Size.mark
    let title: String
    let systemImage: String
    let tint: Color

    package init(_ title: String, systemImage: String, tint: Color) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
    }

    package var body: some View {
        Row(title) {
            Image(systemName: systemImage)
                .font(.support)
                .foregroundStyle(Color.inkOnSignal)
                .frame(width: tile, height: tile)
                .background(tint, in: .rect(cornerRadius: Corner.well))
        } end: {
            Image(systemName: "chevron.right").font(.meta).foregroundStyle(.tertiary)
        }
    }
}

/// The skylark, as large as what stands alone on a screen shows it, in the accent.
package struct SkylarkMark: View {
    @ScaledMetric(relativeTo: .largeTitle) private var side = Size.avatar

    package init() {}

    package var body: some View {
        Image.skylark
            .resizable()
            .scaledToFit()
            .frame(width: side, height: side)
            .foregroundStyle(Color.turgaiAccent)
    }
}

/// What stands alone on a screen, as a card: on glass, with air inside it.
package struct GlassCard<Content: View>: View {
    let content: Content

    package init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    package var body: some View {
        content
            .padding(Spacing.page)
            .glassEffect(.regular, in: .rect(cornerRadius: Corner.card))
    }
}

/// A card's head: the skylark, its statement, and, when there's one, the line saying more; the
/// statement close under the skylark, the line close under it.
package struct CardHead: View {
    let title: String
    let line: String?

    package init(title: String, line: String?) {
        self.title = title
        self.line = line
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            SkylarkMark().padding(.bottom, Spacing.small)
            Text(title)
                .font(.display)
                .foregroundStyle(.primary)
                .contentTransition(.opacity)
            if let line {
                Text(line)
                    .font(.text)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
        }
    }
}

/// A card's content: its parts, groups apart, no wider than a card's words read well.
package struct CardColumn<Content: View>: View {
    @ScaledMetric(relativeTo: .body) private var width = Size.card
    let content: Content

    package init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: Spacing.section) { content }
            .frame(maxWidth: width, alignment: .leading)
    }
}

/// A column's head: what heads it, on the screen's margins with a little air, ruled off from what
/// scrolls under it.
package struct ColumnHead<Content: View>: View {
    let content: Content

    package init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    package var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .onScreenMargins()
            .padding(.vertical, Spacing.medium)
        Divider()
    }
}

/// `content` as a sheet of its own: a page of a navigation stack, with ✕ to `close` it, sized as a
/// form where the platform sizes sheets.
package struct ClosingSheet<Content: View>: View {
    let close: () -> Void
    let content: Content

    package init(close: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.close = close
        self.content = content()
    }

    package var body: some View {
        NavigationStack {
            content.toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close, action: close) }
            }
        }
        .presentationSizing(.form)
    }
}
