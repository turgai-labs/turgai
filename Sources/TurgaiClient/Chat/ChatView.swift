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
                LoadingScreen()
            case .refused(let failure):
                ErrorScreen("This conversation can't be opened", why: failure.words)
            case .empty:
                EmptyScreen("No messages yet")
            case .nothingOpen, .messages:
                ScrollView {
                    MessageList(presentation: store.messageList) { send(.turnTapped($0)) }
                }
                // It opens at its end, and a short conversation sits at the bottom.
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.bottom, for: .alignment)
                // What's new keeps the end in view while it's in view; scrolled back, nothing moves.
                .defaultScrollAnchor(atEnd ? .bottom : .top, for: .sizeChanges)
                // At its end, or within the foot's height of it.
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.visibleRect.maxY >= geometry.contentSize.height
                } action: { _, isAtEnd in
                    atEnd = isAtEnd
                }
                // Scrolling back puts the keyboard away, following the finger.
                .scrollDismissesKeyboard(.interactively)
            }
        }
        // The field at the foot, the messages running under it; with no conversation open, or one
        // that can't be opened, there's nothing to say in.
        .safeAreaBar(edge: .bottom) {
            ChatFoot(
                presentation: .init(
                    writing: store.writing, error: store.error?.message, suggestions: store.shownSuggestions,
                    keysPickSuggestions: store.keysPickSuggestions, button: store.composerButton,
                    canSend: store.canSend, call: store.call, canCall: store.canSay),
                draft: $store.draft, selection: $store.draftSelection, focused: $composerFocused,
                actions: composerActions)
        }
        .bind($store.composerFocused, to: $composerFocused)
        // Its name, and under it who's in it, or what's wrong with the connection while something is.
        .navigationTitle(title)
        .navigationSubtitle(store.integrationNotice ?? store.participantsLine)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Conversation", systemImage: "plus") { send(.newConversationTapped) }
            }
        }
    }

    /// What writing a message does.
    private var composerActions: Composer.Actions {
        Composer.Actions(
            submit: { send(.submitted) }, newLine: { send(.newLineTyped) },
            moveMark: { send(.markMoved(by: $0)) }, send: { send(.sendTapped) },
            stop: { send(.stopTapped) }, call: { send(.callTapped) }, mention: { send(.mentioned($0)) })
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

/// The conversation's foot, part of the conversation, which holds the store: the message field and
/// its button, what went wrong last and, while an `@` is typed, who it could be, over them; or,
/// where nothing new is said, why; nothing while no conversation can be written in.
private struct ChatFoot: View {
    struct Presentation: Equatable {
        /// What can be written: none while no conversation can be written in.
        let writing: Writing?
        /// What went wrong last.
        let error: String?
        let suggestions: [ShownSuggestion]
        let keysPickSuggestions: Bool
        let button: ChatFeature.ComposerButton
        let canSend: Bool
        /// The spoken conversation held in it, and whether one can be.
        let call: ChatFeature.Call
        let canCall: Bool
    }

    let presentation: Presentation
    @Binding var draft: String
    @Binding var selection: TextSelection?
    var focused: FocusState<Bool>.Binding
    let actions: Composer.Actions

    var body: some View {
        switch presentation.writing {
        case nil:
            EmptyView()
        case .closed(let why)?:
            ScreenFoot {
                if let error = presentation.error { FloatingProblem(error) }
                FloatingNote(why)
            }
        case .composer?:
            ScreenFoot {
                if let error = presentation.error { FloatingProblem(error) }
                switch presentation.call {
                case .off: EmptyView()
                case .starting: FloatingNote("Getting ready to listen…")
                case .on(let hearing): FloatingNote(hearing.isEmpty ? "Listening…" : hearing)
                case .failed(let why): FloatingProblem("The call ended: \(why)")
                }
                if !presentation.suggestions.isEmpty {
                    Suggestions(suggestions: presentation.suggestions, pick: actions.mention)
                }
                FieldRow {
                    MessageField(
                        draft: $draft, selection: $selection, focused: focused,
                        keysPickSuggestions: presentation.keysPickSuggestions, actions: actions)
                } action: {
                    HStack {
                        CallButton(call: presentation.call, canCall: presentation.canCall, action: actions.call)
                        SendOrStop(button: presentation.button, canSend: presentation.canSend, actions: actions)
                    }
                }
            }
        }
    }
}

/// What writing a message does.
private enum Composer {
    struct Actions {
        /// Return: picks the suggestion marked, or sends.
        let submit: () -> Void
        /// Shift-Return.
        let newLine: () -> Void
        /// ↑ or ↓ among the suggestions.
        let moveMark: (Int) -> Void
        let send: () -> Void
        let stop: () -> Void
        /// The call's button: starts a spoken conversation, or ends the one held.
        let call: () -> Void
        /// Someone picked from `@`'s suggestions.
        let mention: (ParticipantSummary) -> Void
    }
}

/// The message field: Return sends, Shift-Return starts a new line; while there are suggestions,
/// the arrows and Tab pick among them.
private struct MessageField: View {
    @Binding var draft: String
    @Binding var selection: TextSelection?
    var focused: FocusState<Bool>.Binding
    let keysPickSuggestions: Bool
    let actions: Composer.Actions

    var body: some View {
        TextField("Message · @ to mention", text: $draft, selection: $selection, axis: .vertical)
            .focused(focused)
            .lineLimit(1...8)
            .onSubmit(actions.submit)
            .onKeyPress(.return, phases: .down) { returnKey($0) }
            .onKeyPress(.downArrow) { suggestionsKey { actions.moveMark(1) } }
            .onKeyPress(.upArrow) { suggestionsKey { actions.moveMark(-1) } }
            .onKeyPress(.tab) { suggestionsKey(actions.submit) }
    }

    /// Return with Shift held: a new line; without it, the field submits.
    private func returnKey(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.contains(.shift) else { return .ignored }
        actions.newLine()
        return .handled
    }

    private func suggestionsKey(_ action: () -> Void) -> KeyPress.Result {
        guard keysPickSuggestions else { return .ignored }
        action()
        return .handled
    }
}

/// The call's button: starts a spoken conversation in the open one, or ends the one held.
private struct CallButton: View {
    let call: ChatFeature.Call
    let canCall: Bool
    let action: () -> Void

    var body: some View {
        if call.isHeld {
            Button(action: action) { Image(systemName: "phone.down.fill") }
                .help("End the call")
                .accessibilityLabel("End Call")
        } else {
            Button(action: action) { Image(systemName: "waveform") }
                .disabled(!canCall)
                .help("Talk with it")
                .accessibilityLabel("Start Call")
        }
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
}
