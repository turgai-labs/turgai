import SwiftUI

// A conversation's parts, and what floats at a screen's foot: messages in runs, a message as a
// stamp, what's being done, a field with its button, a small floating menu, a problem or a note.

/// Whose a message is, as it's drawn: yours on the right in yellow; the agent's on the left in
/// blue, its words white; someone else's on the left in coral.
package enum BubbleTone: Sendable {
    case yours
    case agent
    case someoneElse

    var fill: Color {
        switch self {
        case .yours: .bubbleYours
        case .agent: .bubbleAgent
        case .someoneElse: .bubbleSomeoneElse
        }
    }

    var ink: Color {
        switch self {
        case .yours, .someoneElse: .inkOnSignal
        case .agent: .white
        }
    }

    /// The side it's on.
    var edge: HorizontalAlignment { self == .yours ? .trailing : .leading }
    var alignment: Alignment { self == .yours ? .trailing : .leading }
}

/// A message: its words on a stamp of its tone, leaning by `lean`, its words upright, as wide as a
/// comfortable line of them; over it, its caption; faded while it's on its way. What's `beside` it
/// sits just after its end on a Mac; on a phone, where its end can be the screen's, just after its
/// caption.
package struct MessageBubble<Beside: View>: View {
    @ScaledMetric(relativeTo: .body) private var readable = Size.readable
    let words: Text
    let tone: BubbleTone
    let lean: Lean
    /// Who said it and when, over the first of a run; nothing over the rest.
    let caption: String?
    let sending: Bool
    let beside: Beside

    package init(
        _ words: Text, tone: BubbleTone, lean: Lean, caption: String?, sending: Bool,
        @ViewBuilder beside: () -> Beside
    ) {
        self.words = words
        self.tone = tone
        self.lean = lean
        self.caption = caption
        self.sending = sending
        self.beside = beside()
    }

    package var body: some View {
        VStack(alignment: tone.edge, spacing: Spacing.tight) {
            // Over the bubble, on its words' edge: the caption, and, on a phone, what's beside it.
            if let caption {
                HStack(spacing: Spacing.small) {
                    Text(caption).font(.meta).foregroundStyle(.secondary)
                    #if os(iOS)
                        beside
                    #endif
                }
                .padding(.horizontal, Spacing.large)
            } else {
                #if os(iOS)
                    beside.padding(.horizontal, Spacing.large)
                #endif
            }
            words
                .textSelection(.enabled)
                .foregroundStyle(tone.ink)
                .padding(.horizontal, Spacing.large)
                .padding(.vertical, Spacing.medium)
                .background(StampBackground(color: tone.fill, lean: lean))
                .overlay(alignment: .bottomTrailing) {
                    #if os(macOS)
                        beside.alignmentGuide(.trailing) { $0[.leading] - Spacing.small }
                    #endif
                }
                .frame(maxWidth: readable, alignment: tone.alignment)
        }
        .opacity(sending ? 0.55 : 1)
        .frame(maxWidth: .infinity, alignment: tone.alignment)
    }
}

/// A conversation's messages in runs, on the screen's margins: a run's close together, a new run,
/// from someone else or after a while, apart; under them, what's at their foot. Only the messages in
/// view are built.
package struct MessageRuns<Data: RandomAccessCollection, Row: View, Foot: View>: View
where Data.Element: Identifiable {
    let data: Data
    let startsRun: (Data.Element) -> Bool
    let row: (Data.Element) -> Row
    let foot: Foot

    package init(
        _ data: Data, startsRun: @escaping (Data.Element) -> Bool, @ViewBuilder row: @escaping (Data.Element) -> Row,
        @ViewBuilder foot: () -> Foot
    ) {
        self.data = data
        self.startsRun = startsRun
        self.row = row
        self.foot = foot()
    }

    package var body: some View {
        // What's at the foot comes after the lazy rows, not as one: a row added at the end of a
        // lazy stack under a bottom anchor can be made and never placed, and the rows go blank.
        VStack(alignment: .leading, spacing: Spacing.medium) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(data) { item in
                    row(item).padding(.top, startsRun(item) ? Spacing.medium : Spacing.tight)
                }
            }
            foot
        }
        .onScreenMargins()
        .padding(.vertical, Spacing.medium)
    }
}

extension ScrollGeometry {
    /// Whether its end is in view, or nearly.
    package var showsItsEnd: Bool { visibleRect.maxY >= contentSize.height - Spacing.section }
}

/// What's being done before anything's said: a spinner and its words, in the conversation as its
/// messages are, so no glass, which is for what floats over it.
package struct ActivityNote: View {
    let text: String

    package init(_ text: String) {
        self.text = text
    }

    package var body: some View {
        HStack(spacing: Spacing.small) {
            ProgressView().controlSize(.small)
            Text(text).font(.support).foregroundStyle(.secondary)
        }
        .padding(.horizontal, Spacing.large)
        .padding(.vertical, Spacing.small)
        .background(.fill.secondary, in: .capsule)
    }
}

/// What floats at a screen's foot: on its margins, a little above the screen's own foot, its parts a
/// small step apart, along `alignment`. Every screen's foot is this one, so what's at the foot of
/// one is where what's at the foot of another is.
package struct ScreenFoot<Content: View>: View {
    let alignment: HorizontalAlignment
    let content: Content

    package init(alignment: HorizontalAlignment = .leading, @ViewBuilder content: () -> Content) {
        self.alignment = alignment
        self.content = content()
    }

    package var body: some View {
        VStack(alignment: alignment, spacing: Spacing.small) { content }
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
            .onScreenMargins()
            .padding(.bottom, Spacing.small)
    }
}

/// A field and its button at a screen's foot: the field on glass, a finger's worth tall at the
/// least, rounded to its line, growing upward as it's written in; the button a line's size, level
/// with its last line.
package struct FieldRow<Field: View, Action: View>: View {
    @ScaledMetric(relativeTo: .body) private var line = Size.control
    let field: Field
    let action: Action

    package init(@ViewBuilder field: () -> Field, @ViewBuilder action: () -> Action) {
        self.field = field()
        self.action = action()
    }

    package var body: some View {
        HStack(alignment: .bottom, spacing: Spacing.medium) {
            field
                .textFieldStyle(.plain)
                .padding(.horizontal, Spacing.large)
                .padding(.vertical, Spacing.small)
                .frame(minHeight: line)
                .glassEffect(.regular, in: .rect(cornerRadius: line / 2))
            action.buttonStyle(FootStampStyle(side: line))
        }
    }
}

/// A field's button: on a coral stamp; on a quiet one while it can't be pressed.
private struct FootStampStyle: ButtonStyle {
    let side: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.strong)
            .foregroundStyle(isEnabled ? Color.white : Color.secondary)
            .frame(width: side, height: side)
            .background(
                StampBackground(color: isEnabled ? .turgaiAccent : Color.primary.opacity(0.1), lean: Lean(degrees: -3))
            )
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .contentShape(.rect)
    }
}

/// A screen's main action at its foot, where a field's button sits on a screen with a field: a
/// circle a line's size, on glass tinted `tint`.
package struct FootActionStyle: ButtonStyle {
    @ScaledMetric(relativeTo: .body) private var line = Size.control
    let tint: Color

    package init(tint: Color) {
        self.tint = tint
    }

    package func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: line, height: line)
            .glassEffect(.regular.tint(tint).interactive(), in: .circle)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .contentShape(.circle)
    }
}

/// A problem, floating over what's under it: its words in the accent, on glass.
package struct FloatingProblem: View {
    let text: String

    package init(_ text: String) {
        self.text = text
    }

    package var body: some View {
        Text(text)
            .font(.support)
            .foregroundStyle(Color.turgaiAccent)
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.small)
            .glassEffect(.regular, in: .capsule)
    }
}

/// Why something can't be done here, floating where it would be: quiet words on a glass panel,
/// across the screen.
package struct FloatingNote: View {
    let text: String

    package init(_ text: String) {
        self.text = text
    }

    package var body: some View {
        Text(text)
            .font(.support)
            .foregroundStyle(.secondary)
            .padding(Spacing.large)
            .frame(maxWidth: .infinity)
            .glassEffect(.regular, in: .rect(cornerRadius: Corner.panel))
    }
}

/// A small menu floating over what's under it: its items close together on glass, as wide as its
/// widest.
package struct FloatingMenu<Content: View>: View {
    let content: Content

    package init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(Spacing.small)
            .fixedSize(horizontal: true, vertical: false)
            .glassEffect(.regular, in: .rect(cornerRadius: Corner.panel))
    }
}

/// An item of a floating menu: what it shows across it, marked while it's the one Return picks;
/// pressed, picked.
package struct FloatingMenuItem<Label: View>: View {
    let marked: Bool
    let pick: () -> Void
    let label: Label

    package init(marked: Bool, pick: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.marked = marked
        self.pick = pick
        self.label = label()
    }

    package var body: some View {
        Button(action: pick) {
            HStack(spacing: Spacing.small) { label }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.small)
                .background(
                    marked ? Color.turgaiAccent.opacity(0.15) : .clear,
                    in: .rect(cornerRadius: Corner.panel - Spacing.small)
                )
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A glyph's frame, beside words at their size.
private struct GlyphFrame: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var side = Size.glyph

    func body(content: Content) -> some View {
        content.frame(width: side, height: side)
    }
}

/// A finger's worth to press around a glyph, taking no more room than the glyph.
private struct GlyphTapArea: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var side = Size.glyph

    func body(content: Content) -> some View {
        content.tapArea(around: side)
    }
}

extension View {
    /// Set as a glyph beside words, at their size.
    package func glyph() -> some View { modifier(GlyphFrame()) }

    /// Pressed anywhere a finger's worth around it, as a glyph, taking no more room.
    package func glyphTapArea() -> some View { modifier(GlyphTapArea()) }
}
