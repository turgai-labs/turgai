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

/// Whether a message has reached where it's said, or is still on its way.
package enum BubbleDelivery: Equatable, Sendable {
    case said
    case sending
}

/// Where a message stands in its run: it starts one, from someone else or after a while, or carries
/// one on.
package enum RunPosition: Equatable, Sendable {
    case starts
    case continues
}

/// Whether a floating menu's item is the one Return picks.
package enum MenuMark: Equatable, Sendable {
    case picked
    case plain
}

/// A message: its words on a stamp of its tone, leaning by `lean`, its words upright, as wide as a
/// comfortable line of them; over it, its caption; faded while it's on its way. What's `beside` it
/// sits just after its end on a Mac; on a phone, where its end can be the screen's, just after its
/// caption.
package struct MessageBubble<Beside: View, Under: View>: View {
    @ScaledMetric(relativeTo: .body) private var readable = Size.readable
    let words: Text
    let tone: BubbleTone
    let lean: Lean
    /// Who said it and when, over the first of a run; nothing over the rest.
    let caption: String?
    let delivery: BubbleDelivery
    /// What's said of it under it, as its caption is over it: nothing for most.
    let note: String?
    let beside: Beside
    /// Its buttons, in a row under it: none for most.
    let under: Under?

    package init(
        _ words: Text, tone: BubbleTone, lean: Lean, caption: String?, delivery: BubbleDelivery, note: String? = nil,
        under: Under?, @ViewBuilder beside: () -> Beside
    ) {
        self.note = note
        self.under = under
        self.words = words
        self.tone = tone
        self.lean = lean
        self.caption = caption
        self.delivery = delivery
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
                // A link too: the accent colour doesn't read on every bubble.
                .tint(tone.ink)
                .padding(.horizontal, Spacing.large)
                .padding(.vertical, Spacing.medium)
                .background(StampBackground(color: tone.fill, lean: lean))
                .overlay(alignment: .bottomTrailing) {
                    #if os(macOS)
                        beside.alignmentGuide(.trailing) { $0[.leading] - Spacing.small }
                    #endif
                }
                .frame(maxWidth: readable, alignment: tone.alignment)
            if let note {
                Text(note).font(.meta).foregroundStyle(.secondary).padding(.horizontal, Spacing.large)
            }
            if let under {
                HStack(spacing: Spacing.small) { under }
                    .buttonStyle(.bordered)
                    .padding(.horizontal, Spacing.large)
                    .padding(.top, Spacing.tight)
            }
        }
        .opacity(delivery.opacity)
        .frame(maxWidth: .infinity, alignment: tone.alignment)
    }
}

/// A conversation's messages in runs, on the screen's margins: a run's close together, a new run,
/// from someone else or after a while, apart; over them, what's at their head, and under them, what's
/// at their foot. Only the messages in view are built.
package struct MessageRuns<Data: RandomAccessCollection, Row: View, Head: View, Foot: View>: View
where Data.Element: Identifiable {
    let data: Data
    let position: (Data.Element) -> RunPosition
    let row: (Data.Element) -> Row
    let head: Head
    let foot: Foot

    package init(
        _ data: Data, position: @escaping (Data.Element) -> RunPosition,
        @ViewBuilder row: @escaping (Data.Element) -> Row, @ViewBuilder head: () -> Head,
        @ViewBuilder foot: () -> Foot
    ) {
        self.data = data
        self.position = position
        self.row = row
        self.head = head()
        self.foot = foot()
    }

    package var body: some View {
        // What's at the foot comes after the lazy rows, not as one: a row added at the end of a
        // lazy stack under a bottom anchor can be made and never placed, and the rows go blank.
        // What's at the head comes before them, the same way.
        VStack(alignment: .leading, spacing: Spacing.medium) {
            head
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(data) { item in
                    row(item).padding(.top, position(item).gap)
                }
            }
            foot
        }
        .onScreenMargins()
        .padding(.vertical, Spacing.medium)
    }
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
    let mark: MenuMark
    let pick: () -> Void
    let label: Label

    package init(mark: MenuMark, pick: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.mark = mark
        self.pick = pick
        self.label = label()
    }

    package var body: some View {
        Button(action: pick) {
            HStack(spacing: Spacing.small) { label }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.small)
                .background(mark.ground, in: .rect(cornerRadius: Corner.panel - Spacing.small))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A glyph's frame, beside words at their size, pressed anywhere a finger's worth around it,
/// taking no more room.
private struct GlyphFrame: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var side = Size.glyph

    func body(content: Content) -> some View {
        content.frame(width: side, height: side).tapArea(around: side)
    }
}

extension View {
    /// Set as a glyph beside words, at their size; pressed anywhere a finger's worth around it.
    package func glyph() -> some View { modifier(GlyphFrame()) }
}

extension BubbleDelivery {
    /// How strongly it's drawn: faded while it's on its way.
    fileprivate var opacity: Double {
        switch self {
        case .said: 1
        case .sending: 0.55
        }
    }
}

extension RunPosition {
    /// The room above a message: a run's close together, a new run apart.
    fileprivate var gap: CGFloat {
        switch self {
        case .starts: Spacing.medium
        case .continues: Spacing.tight
        }
    }
}

extension MenuMark {
    /// What's behind an item: the accent's tint where Return picks it.
    fileprivate var ground: Color {
        switch self {
        case .picked: Color.turgaiAccent.opacity(0.15)
        case .plain: .clear
        }
    }
}
