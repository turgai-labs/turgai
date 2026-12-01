import ComposableArchitecture
import SwiftUI
import TurgaiModels

/// The open conversation, its name in the window's toolbar.
@ViewAction(for: ChatFeature.self)
package struct ChatView: View {
    /// What it's called.
    let title: String
    @Bindable package var store: StoreOf<ChatFeature>
    /// Whether the end of the messages is in view: what's new keeps it there; scrolled back, the
    /// messages stay where they are as more come.
    @State private var atEnd = true

    package init(title: String, store: StoreOf<ChatFeature>) {
        self.title = title
        self.store = store
    }

    package var body: some View {
        Group {
            switch store.pane {
            case .opening:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .refused(let failure):
                ScreenFailureView(failure, what: "This conversation can't be opened")
            case .empty:
                ContentUnavailableView("No messages yet", systemImage: "bubble.left.and.bubble.right")
            case .nothingOpen, .messages:
                ScrollView {
                    MessageList(presentation: store.messageList) { send(.turnTapped($0)) }
                }
                // It opens at its end, and a short conversation sits at the bottom.
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.bottom, for: .alignment)
                // What's new keeps the end in view while it's in view; scrolled back, nothing moves.
                .defaultScrollAnchor(atEnd ? .bottom : .top, for: .sizeChanges)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.visibleRect.maxY >= geometry.contentSize.height - Spacing.section
                } action: { _, isAtEnd in
                    atEnd = isAtEnd
                }
                // Scrolling back puts the keyboard away, following the finger.
                .scrollDismissesKeyboard(.interactively)
            }
        }
        // The messages run under the floating composer; with no conversation open, or one that can't
        // be opened, there's nothing to say in.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            switch store.pane {
            case .nothingOpen, .refused: EmptyView()
            case .opening, .empty, .messages:
                BottomBar(error: store.error?.message, writing: store.writing) {
                    Composer(
                        draft: $store.draft, selection: $store.draftSelection, presentation: store.composer,
                        actions: .init(
                            submit: { send(.submitted) }, newLine: { send(.newLineTyped) },
                            moveMark: { send(.markMoved(by: $0)) }, pick: { send(.mentioned($0)) },
                            send: { send(.sendTapped) }, stop: { send(.stopTapped) }))
                }
            }
        }
        // What the agent did for a reply, beside the conversation; over it where there's no room.
        .inspector(isPresented: Binding($store.scope(\.turnDetails, action: \.turnDetails))) {
            if let details = store.scope(\.turnDetails, action: \.turnDetails.presented) {
                TurnDetailsView(store: details)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                ConversationHeader(title: title, participants: store.participantsLine, notice: store.connectionNotice)
            }
        }
    }
}

/// The toolbar's middle: the conversation's name, and what's wrong with the connection while
/// something is; under them, who's in it.
private struct ConversationHeader: View {
    let title: String
    let participants: String
    /// What's wrong with the connection: none while it's connected.
    let notice: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Spacing.small) {
                Text(title)
                    .font(.headline)
                    .tracking(-0.3)
                    .lineLimit(1)
                    .foregroundStyle(Color.turgaiInk)
                if let notice {
                    Text(notice).font(.caption).foregroundStyle(Color.turgaiAccent)
                }
            }
            Text(participants)
                .font(.caption)
                .foregroundStyle(Color.turgaiMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, Spacing.medium)
    }
}

/// A message, as the web stamps them: yours on the right in yellow, the agent's on the left in blue,
/// someone else's on the left in coral; over it, its caption; faded while it's on its way. Its background leans
/// by `lean`; its text doesn't. What's `beside` it sits just after its end on a Mac; on a phone, where
/// its end can be the screen's, just after its caption.
private struct Bubble<Beside: View>: View {
    let whose: Whose
    let text: String
    let lean: Lean
    let caption: String
    let delivery: Delivery
    @ViewBuilder var beside: Beside
    /// How wide a message runs before it wraps: a comfortable line of its text, at its size.
    @ScaledMetric(relativeTo: .body) private var readable = Size.readable

    var body: some View {
        VStack(alignment: whose == .yours ? .trailing : .leading, spacing: Spacing.tight) {
            HStack(spacing: Spacing.small) {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(Color.turgaiMuted)
                #if os(iOS)
                    beside
                #endif
            }
            .padding(.horizontal, Spacing.tight)
            switch whose {
            case .someoneElse:
                Text(text)
                    .textSelection(.enabled)
                    .modifier(Stamp(color: .bubbleSomeoneElse, ink: .inkOnSignal, lean: lean))
                    .frame(maxWidth: readable, alignment: .leading)
            case .yours:
                Text(text)
                    .textSelection(.enabled)
                    .modifier(Stamp(color: .bubbleYours, ink: .inkOnSignal, lean: lean))
                    .frame(maxWidth: readable, alignment: .trailing)
            case .agent:
                Text(Self.markdown(text))
                    .textSelection(.enabled)
                    .modifier(Stamp(color: .bubbleAgent, ink: .white, lean: lean))
                    .overlay(alignment: .bottomTrailing) {
                        #if os(macOS)
                            beside.alignmentGuide(.trailing) { $0[.leading] - Spacing.small }
                        #endif
                    }
                    .frame(maxWidth: readable, alignment: .leading)
            }
        }
        .opacity(delivery == .sending ? 0.55 : 1)
        .frame(maxWidth: .infinity, alignment: whose == .yours ? .trailing : .leading)
    }

    private static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}

/// A bubble's look: `ink` on a stamp of `color` leaning by `lean`.
private struct Stamp: ViewModifier {
    let color: Color
    let ink: Color
    let lean: Lean

    func body(content: Content) -> some View {
        content
            .foregroundStyle(ink)
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.medium)
            .background(StampBackground(color: color, lean: lean))
    }
}

/// What the bot is doing before it types.
private struct Working: View {
    let activity: String

    var body: some View {
        HStack(spacing: Spacing.small) {
            ProgressView().controlSize(.small)
            Text(activity)
                .font(.callout)
                .foregroundStyle(Color.turgaiMuted)
        }
        .padding(.horizontal, Spacing.large)
        .padding(.vertical, Spacing.small)
        .glassEffect(.regular, in: .capsule)
    }
}

/// The message field and its send button; above them, while an `@` is typed, who it could be.
private struct Composer: View {
    struct Presentation: Equatable {
        let suggestions: [ShownSuggestion]
        /// The arrow keys and Tab go to the suggestions.
        let keysPickSuggestions: Bool
        let button: ChatFeature.ComposerButton
        let canSend: Bool
    }

    struct Actions {
        /// Return: picks the suggestion marked, or sends.
        let submit: () -> Void
        /// Shift-Return.
        let newLine: () -> Void
        /// ↑ or ↓ among the suggestions.
        let moveMark: (Int) -> Void
        let pick: (ParticipantSummary) -> Void
        let send: () -> Void
        let stop: () -> Void
    }

    @Binding var draft: String
    @Binding var selection: TextSelection?
    let presentation: Presentation
    let actions: Actions
    /// How tall a line of the field is, and the button beside it, at its text's size: the two
    /// match, so they line up, a finger's worth at the least.
    @ScaledMetric(relativeTo: .body) private var line = Size.control

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            if !presentation.suggestions.isEmpty {
                Suggestions(suggestions: presentation.suggestions, pick: actions.pick)
            }
            HStack(alignment: .bottom, spacing: Spacing.medium) {
                TextField("Message · @ to mention", text: $draft, selection: $selection, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...8)
                    .padding(.horizontal, Spacing.large)
                    .padding(.vertical, Spacing.small)
                    .frame(minHeight: line)
                    .glassEffect(.regular, in: .rect(cornerRadius: line / 2))
                    // Return sends; Shift-Return starts a new line.
                    .onSubmit(actions.submit)
                    .onKeyPress(.return, phases: .down) { returnKey($0) }
                    // The keys are the suggestions' while there are some, the field's otherwise.
                    .onKeyPress(.downArrow) { suggestionsKey { actions.moveMark(1) } }
                    .onKeyPress(.upArrow) { suggestionsKey { actions.moveMark(-1) } }
                    .onKeyPress(.tab) { suggestionsKey(actions.submit) }
                // As tall as the field's one line: level with it, and with its last as it grows.
                Group {
                    switch presentation.button {
                    case .stop:
                        Button(action: actions.stop) {
                            Image(systemName: "stop.fill").font(.title3.weight(.bold))
                        }
                        .keyboardShortcut(.cancelAction)
                        .help("Stop the reply")
                        .accessibilityLabel("Stop")
                    case .send:
                        Button(action: actions.send) {
                            Image(systemName: "arrow.up").font(.title3.weight(.bold))
                        }
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(!presentation.canSend)
                        .accessibilityLabel("Send")
                    }
                }
                .buttonStyle(SendStampStyle(size: line))
            }
        }
    }

    /// Return with Shift held: a new line; without it, the field submits.
    private func returnKey(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.contains(.shift) else { return .ignored }
        actions.newLine()
        return .handled
    }

    private func suggestionsKey(_ action: () -> Void) -> KeyPress.Result {
        guard presentation.keysPickSuggestions else { return .ignored }
        action()
        return .handled
    }
}

/// Send, on a coral stamp; on a quiet one while there's nothing to send.
private struct SendStampStyle: ButtonStyle {
    /// Its side: the field's line.
    let size: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? Color.white : Color.turgaiMuted)
            .frame(width: size, height: size)
            .background(
                StampBackground(
                    color: isEnabled ? .turgaiAccent : Color.turgaiInk.opacity(0.1), lean: Lean(degrees: -3))
            )
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .contentShape(.rect)
    }
}

/// Who the `@` being typed could be, the one Return picks marked, and who'd join the conversation
/// by it: a click picks any.
private struct Suggestions: View {
    let suggestions: [ShownSuggestion]
    let pick: (ParticipantSummary) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(suggestions) { (suggestion: ShownSuggestion) in
                Button {
                    pick(suggestion.participant)
                } label: {
                    HStack(spacing: Spacing.small) {
                        ParticipantIcon(kind: suggestion.participant.kind)
                        Text(suggestion.participant.name).foregroundStyle(Color.turgaiInk)
                        if suggestion.joins {
                            Text("joins").font(.caption).foregroundStyle(Color.turgaiMuted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.small)
                    .padding(.vertical, Spacing.small)
                    .background(
                        suggestion.isPicked ? Color.turgaiAccent.opacity(0.15) : .clear,
                        in: .rect(cornerRadius: Corner.panel - Spacing.small)
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(Spacing.small)
        // As wide as its widest name, its rows' marks across it.
        .fixedSize(horizontal: true, vertical: false)
        .glassEffect(.regular, in: .rect(cornerRadius: Corner.panel))
    }
}

/// The skylark for an agent, a figure for a person, a cube for an object.
private struct ParticipantIcon: View {
    let kind: ParticipantSummary.Kind
    /// A glyph's size beside its name, at the name's size.
    @ScaledMetric(relativeTo: .body) private var size = Size.glyph

    var body: some View {
        Group {
            switch kind {
            case .agent: Image.skylark.resizable().scaledToFit()
            case .person: Image(systemName: "person.fill")
            case .object: Image(systemName: "cube.fill")
            }
        }
        .frame(width: size, height: size)
        .foregroundStyle(Color.turgaiAccent)
    }
}

/// The conversation: what was said, the reply being typed, what's sent but not yet taken, and what
/// the agent is doing before it types.
private struct MessageList: View {
    struct Presentation: Equatable {
        /// What was said, then the reply being typed, then what's sent but not yet taken.
        let messages: [ShownMessage]
        /// What the agent is doing before it types, while it is.
        let working: String?
    }

    let presentation: Presentation
    /// ⓘ beside a reply.
    let turnTapped: (MessageID) -> Void

    var body: some View {
        // What the agent is doing comes after the lazy rows, not as one: a row added at the end of
        // a lazy stack under a bottom anchor can be made and never placed, and the rows go blank.
        VStack(alignment: .leading, spacing: Spacing.medium) {
            LazyVStack(alignment: .leading, spacing: Spacing.medium) {
                ForEach(presentation.messages) { (shown: ShownMessage) in
                    MessageRow(shown: shown) { turnTapped(shown.id) }
                }
            }
            if let working = presentation.working {
                Working(activity: working)
            }
        }
        .padding(.horizontal, Spacing.section)
        .padding(.vertical, Spacing.medium)
    }
}

/// The composer, and what went wrong above it if something did; or, where nothing new is said,
/// why.
private struct BottomBar<Composer: View>: View {
    /// What went wrong last, when something did.
    let error: String?
    let writing: Writing
    @ViewBuilder let composer: Composer

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            if let error {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(Color.turgaiAccent)
                    .padding(.horizontal, Spacing.large)
                    .padding(.vertical, Spacing.small)
                    .glassEffect(.regular, in: .capsule)
            }
            switch writing {
            case .composer:
                composer
            case .closed(let why):
                Text(why)
                    .font(.callout)
                    .foregroundStyle(Color.turgaiMuted)
                    .padding(.horizontal, Spacing.large)
                    .padding(.vertical, Spacing.medium)
                    .frame(maxWidth: .infinity)
                    .glassEffect(.regular, in: .rect(cornerRadius: Corner.panel))
            }
        }
        // Glass floats as far from the window's edges as the panel and the headline do; the
        // messages keep wider margins.
        .padding([.horizontal, .bottom], Spacing.small)
    }
}

/// A message, and for a reply of the agent's, ⓘ just after it that shows the turn that made it:
/// one view, stamping in as it comes.
private struct MessageRow: View {
    @ScaledMetric(relativeTo: .body) private var glyph = Size.glyph
    let shown: ShownMessage
    let turnTapped: () -> Void

    var body: some View {
        Bubble(
            whose: shown.whose, text: shown.text, lean: shown.id.lean, caption: shown.caption,
            delivery: shown.delivery
        ) {
            if shown.hasTurn {
                Button(action: turnTapped) {
                    // Filled while its turn is shown.
                    Image(systemName: shown.showsTurn ? "info.circle.fill" : "info.circle")
                        .frame(width: glyph, height: glyph)
                        // A finger's worth to press, around the glyph, taking no more room.
                        .tapArea(around: glyph)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.turgaiMuted)
                .help("What the agent did for this")
                .accessibilityLabel("What the agent did")
            }
        }
        .transition(.scale(scale: 0.78).combined(with: .opacity))
    }
}

// What the conversation's views show, as its state has it.
extension ChatFeature.State {
    fileprivate var messageList: MessageList.Presentation {
        MessageList.Presentation(
            messages: said + (typing.map { [$0] } ?? []) + sending, working: working)
    }

    fileprivate var composer: Composer.Presentation {
        Composer.Presentation(
            suggestions: shownSuggestions, keysPickSuggestions: keysPickSuggestions, button: composerButton,
            canSend: canSend)
    }
}
