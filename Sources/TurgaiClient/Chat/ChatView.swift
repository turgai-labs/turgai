import ComposableArchitecture
import SwiftUI
import TurgaiDesign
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
    /// The message field's focus, as the chat's state says.
    @FocusState private var composerFocused: Bool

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
                    geometry.showsItsEnd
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
                        draft: $store.draft, selection: $store.draftSelection, focused: $composerFocused,
                        presentation: store.composer,
                        actions: .init(
                            submit: { send(.submitted) }, newLine: { send(.newLineTyped) },
                            moveMark: { send(.markMoved(by: $0)) }, pick: { send(.mentioned($0)) },
                            send: { send(.sendTapped) }, stop: { send(.stopTapped) }))
                }
            }
        }
        // What the agent did for a reply: beside the conversation, or over it where there's no room.
        .modifier(TurnDetailsPresentation(store: store))
        .bind($store.composerFocused, to: $composerFocused)
        // Its name, and under it who's in it, or what's wrong with the connection while something is.
        .navigationTitle(title)
        .navigationSubtitle(store.connectionNotice ?? store.participantsLine)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Conversation", systemImage: "plus") { send(.newConversationTapped) }
            }
        }
    }
}

extension Whose {
    /// How its messages are drawn.
    fileprivate var tone: BubbleTone {
        switch self {
        case .yours: .yours
        case .agent: .agent
        case .someoneElse: .someoneElse
        }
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
    var focused: FocusState<Bool>.Binding
    let presentation: Presentation
    let actions: Actions
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !presentation.suggestions.isEmpty {
                Suggestions(suggestions: presentation.suggestions, pick: actions.pick)
            }
            FieldRow {
                TextField("Message · @ to mention", text: $draft, selection: $selection, axis: .vertical)
                    .focused(focused)
                    .lineLimit(1...8)
                    // Return sends; Shift-Return starts a new line.
                    .onSubmit(actions.submit)
                    .onKeyPress(.return, phases: .down) { returnKey($0) }
                    // The keys are the suggestions' while there are some, the field's otherwise.
                    .onKeyPress(.downArrow) { suggestionsKey { actions.moveMark(1) } }
                    .onKeyPress(.upArrow) { suggestionsKey { actions.moveMark(-1) } }
                    .onKeyPress(.tab) { suggestionsKey(actions.submit) }
            } action: {
                SendOrStop(button: presentation.button, canSend: presentation.canSend, actions: actions)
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

/// The field's button: Stop while a reply is coming; Send otherwise, quiet while there's nothing to
/// send.
private struct SendOrStop: View {
    let button: ChatFeature.ComposerButton
    let canSend: Bool
    let actions: Composer.Actions

    var body: some View {
        switch button {
        case .stop:
            Button(action: actions.stop) { Image(systemName: "stop.fill") }
                .keyboardShortcut(.cancelAction)
                .help("Stop the reply")
                .accessibilityLabel("Stop")
        case .send:
            Button(action: actions.send) { Image(systemName: "arrow.up") }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSend)
                .accessibilityLabel("Send")
        }
    }
}

/// Who the `@` being typed could be, the one Return picks marked, and who'd join the conversation
/// by it: a click picks any.
private struct Suggestions: View {
    let suggestions: [ShownSuggestion]
    let pick: (ParticipantSummary) -> Void

    var body: some View {
        FloatingMenu {
            ForEach(suggestions) { (suggestion: ShownSuggestion) in
                FloatingMenuItem(marked: suggestion.isPicked) {
                    pick(suggestion.participant)
                } label: {
                    ParticipantIcon(kind: suggestion.participant.kind)
                    Text(suggestion.participant.name).foregroundStyle(.primary)
                    if suggestion.joins {
                        Text("joins").font(.meta).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// The skylark for an agent, a figure for a person, a cube for an object.
private struct ParticipantIcon: View {
    let kind: ParticipantSummary.Kind

    var body: some View {
        Group {
            switch kind {
            case .agent: Image.skylark.resizable().scaledToFit()
            case .person: Image(systemName: "person.fill")
            case .object: Image(systemName: "cube.fill")
            }
        }
        .glyph()
        .foregroundStyle(Color.turgaiAccent)
    }
}

/// The conversation: what was said, the reply being typed, what's sent but not yet taken, and what
/// the agent is doing before it types.
private struct MessageList: View {
    struct Presentation: Equatable {
        /// What was said, then the reply being typed, then what's sent but not yet taken, in runs.
        let messages: [ListedMessage]
        /// What the agent is doing before it types, while it is.
        let working: String?
    }

    let presentation: Presentation
    /// ⓘ beside a reply.
    let turnTapped: (MessageID) -> Void

    var body: some View {
        MessageRuns(presentation.messages, startsRun: \.startsRun) { (listed: ListedMessage) in
            MessageRow(shown: listed.shown, caption: listed.caption) { turnTapped(listed.id) }
        } foot: {
            if let working = presentation.working { ActivityNote(working) }
        }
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
        ScreenFoot {
            if let error { FloatingProblem(error) }
            switch writing {
            case .composer: composer
            case .closed(let why): FloatingNote(why)
            }
        }
    }
}

/// A message, and for a reply of the agent's, ⓘ just after it that shows the turn that made it:
/// one view, stamping in as it comes.
private struct MessageRow: View {
    let shown: ShownMessage
    /// Who said it and when, over the first of a run; nothing over the rest.
    let caption: String?
    let turnTapped: () -> Void

    var body: some View {
        MessageBubble(
            Self.words(of: shown), tone: shown.whose.tone, lean: shown.id.lean, caption: caption,
            sending: shown.delivery == .sending
        ) {
            if shown.hasTurn {
                Button(action: turnTapped) {
                    // Filled while its turn is shown.
                    Image(systemName: shown.showsTurn ? "info.circle.fill" : "info.circle")
                        .glyph()
                        .glyphTapArea()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("What the agent did for this")
                .accessibilityLabel("What the agent did")
            }
        }
        .transition(.scale(scale: 0.78).combined(with: .opacity))
    }

    /// Its words: an agent's as Markdown, inline; anyone else's as written.
    private static func words(of shown: ShownMessage) -> Text {
        guard shown.whose == .agent else { return Text(shown.text) }
        do {
            return Text(
                try AttributedString(
                    markdown: shown.text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
        } catch {
            // What isn't Markdown reads as it was written.
            return Text(shown.text)
        }
    }
}

// What the conversation's views show, as its state has it.
extension ChatFeature.State {
    fileprivate var messageList: MessageList.Presentation {
        MessageList.Presentation(
            messages: listed, working: working)
    }

    fileprivate var composer: Composer.Presentation {
        Composer.Presentation(
            suggestions: shownSuggestions, keysPickSuggestions: keysPickSuggestions, button: composerButton,
            canSend: canSend)
    }
}
