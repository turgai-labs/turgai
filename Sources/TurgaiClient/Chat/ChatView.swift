import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The conversation opened from the spaces, on its own page: its name in the bar, and under it
/// who's in it; what was said; its field, with the keyboard while they write there.
@ViewAction(for: ChatFeature.self)
package struct ConversationPage: View {
    /// What it's called.
    let title: String
    /// The field with the keyboard, as whoever shows the conversation keeps it.
    let focus: FocusState<ChatFeature.Place?>.Binding
    @Bindable package var store: StoreOf<ChatFeature>

    package init(title: String, focus: FocusState<ChatFeature.Place?>.Binding, store: StoreOf<ChatFeature>) {
        self.title = title
        self.focus = focus
        self.store = store
    }

    package var body: some View {
        ChatPane(messageList: store.messageList) { listed in
            Messages(presentation: .init(messages: listed, earlier: store.earlier, working: store.working)) {
                send(.turnTapped($0))
            } earlierReached: {
                send(.earlierReached)
            } requestAnswered: {
                send(.requestAnswered($0, $1))
            }
        } foot: {
            ChatFoot(
                presentation: store.foot, draft: $store.draft, selection: $store.draftSelection, focus: focus,
                place: .column, actions: actions)
        }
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
    private var actions: Composer.Actions {
        Composer.Actions(
            submit: { send(.submitted) }, newLine: { send(.newLineTyped) },
            moveMark: { send(.markMoved(by: $0)) }, send: { send(.sendTapped) },
            stop: { send(.stopTapped) }, call: { send(store.mode == .speaking ? .read : .speak) },
            mention: { send(.mentioned($0)) })
    }
}

/// The conversation in the key's sheet, over the spaces: what was said, and its field to write in.
/// No bar: the sheet has none. Its call button is the way back to speaking.
@ViewAction(for: ChatFeature.self)
package struct PopupConversation: View {
    /// The field with the keyboard, as whoever shows the conversation keeps it.
    let focus: FocusState<ChatFeature.Place?>.Binding
    @Bindable package var store: StoreOf<ChatFeature>

    package init(focus: FocusState<ChatFeature.Place?>.Binding, store: StoreOf<ChatFeature>) {
        self.focus = focus
        self.store = store
    }

    package var body: some View {
        ChatPane(messageList: store.messageList) { listed in
            Messages(presentation: .init(messages: listed, earlier: store.earlier, working: store.working)) {
                send(.turnTapped($0))
            } earlierReached: {
                send(.earlierReached)
            } requestAnswered: {
                send(.requestAnswered($0, $1))
            }
        } foot: {
            ChatFoot(
                presentation: store.foot, draft: $store.draft, selection: $store.draftSelection, focus: focus,
                place: .popup, actions: actions)
        }
    }

    /// What writing a message does: its call button speaks again, the voice back above the key.
    private var actions: Composer.Actions {
        Composer.Actions(
            submit: { send(.submitted) }, newLine: { send(.newLineTyped) },
            moveMark: { send(.markMoved(by: $0)) }, send: { send(.sendTapped) },
            stop: { send(.stopTapped) }, call: { send(.speak, animation: .default) },
            mention: { send(.mentioned($0)) })
    }
}

extension ChatFeature.State {
    /// What the conversation's foot shows.
    fileprivate var foot: ChatFoot.Presentation {
        ChatFoot.Presentation(
            writing: writing, error: error?.message, suggesting: suggesting, button: fieldButton, call: call,
            talk: TalkButton(mode, talkingIn: talkingIn), writingIn: writingIn)
    }
}

/// What the conversation's pane shows, as far as it's read, and `foot` under it: one foot whatever
/// the pane shows, so its field, and the keyboard it has, stay as what was said is read.
private struct ChatPane<Said: View, Foot: View>: View {
    let messageList: LoadingState<[ListedMessage]>
    @ViewBuilder let said: ([ListedMessage]) -> Said
    @ViewBuilder let foot: Foot

    var body: some View {
        ZStack {
            switch messageList {
            case .loading: LoadingScreen()
            case .failed(let failure): ErrorScreen("This conversation can't be opened", why: failure.words)
            case .empty: EmptyScreen("No messages yet")
            case .loaded(let listed): said(listed)
            }
        }
        // The field at the foot, the messages running under it; with no conversation open, or one
        // that can't be opened, there's nothing to say in.
        .safeAreaBar(edge: .bottom) { foot }
    }
}

/// What was said, from its end: read back, it stays where it is as more comes.
private struct Messages: View {
    let presentation: MessageList.Presentation
    /// ⓘ beside a reply.
    let turnTapped: (MessageID) -> Void
    /// The top of the messages it has came into view, with something said before them.
    let earlierReached: () -> Void
    /// An answer picked under a message that asks a request.
    let requestAnswered: (UUID, AccessAnswer) -> Void
    /// Whether what was said before is being read: it goes in over what's shown, which stays where
    /// it is.
    @State private var readingEarlier = false
    /// Where the messages are read: at their end, which what's new keeps in view; or back from it,
    /// where they stay as more come.
    @State private var reading = Reading.atEnd
    /// What pulling the messages down past their top does, where what shows them says.
    @Environment(\.pulledDownAtTop) private var pulledDownAtTop

    var body: some View {
        ScrollView {
            MessageList(
                presentation: presentation, turnTapped: turnTapped, earlierReached: earlierReached,
                requestAnswered: requestAnswered)
        }
        // It opens at its end, and a short conversation sits at the bottom.
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        // What's new keeps the end in view while it's in view; scrolled back, nothing moves.
        // What's read back goes in over the top: the end stays where it is, and so does what's shown.
        .defaultScrollAnchor(readingEarlier ? .bottom : reading.anchor, for: .sizeChanges)
        .onChange(of: presentation.earlier) { _, now in
            readingEarlier = now == .reading
        }
        // At its end, or within the foot's height of it.
        .onScrollGeometryChange(for: Reading.self) { geometry in
            geometry.visibleRect.maxY >= geometry.contentSize.height ? .atEnd : .back
        } action: { _, now in
            reading = now
        }
        // Scrolling back puts the keyboard away, following the finger.
        .scrollDismissesKeyboard(.interactively)
        // What scrolls under its bar and its field fades under them, as a chat's does: no hard band
        // with a line.
        .scrollEdgeEffectStyle(.soft, for: .all)
        // Let go pulled down past their top, as a sheet's content: what shows them is told.
        .onScrollPhaseChange { before, _, context in
            guard before == .interacting, let pulledDownAtTop else { return }
            switch Release(context) {
            case .pulledDown: pulledDownAtTop()
            case .scrolled: break
            }
        }
    }
}

/// Where a conversation's messages are read.
private enum Reading: Equatable {
    /// At their end, or within the foot's height of it.
    case atEnd
    /// Scrolled back from it.
    case back

    /// What its changes in size keep in view: the end, while it's read; where they are, otherwise.
    var anchor: UnitPoint {
        switch self {
        case .atEnd: .bottom
        case .back: .top
        }
    }
}

/// How the messages were let go: pulled down past their top, not moving back up; or anywhere else.
private enum Release {
    case pulledDown
    case scrolled

    init(_ context: ScrollPhaseChangeContext) {
        let top = -context.geometry.contentInsets.top
        let past = context.geometry.contentOffset.y < top
        let back = (context.velocity?.dy).map { $0 > 0 } ?? false
        self = past && !back ? .pulledDown : .scrolled
    }
}

/// The call's button: end the one held; start one, while one can be; or none can be.
private enum TalkButton: Equatable {
    case end
    case start
    case unavailable

    /// The button while they have the conversation as `mode` says, in a chat where a call can be
    /// held in `talkingIn`, if anywhere.
    init(_ mode: ChatFeature.Mode, talkingIn: ConversationID?) {
        switch (mode, talkingIn) {
        case (.speaking, _): self = .end
        case (.reading, nil), (.writing, nil): self = .unavailable
        case (.reading, _?), (.writing, _?): self = .start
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

/// The conversation's foot: the message field and its buttons, what went wrong last and, while an
/// `@` is typed, who it could be, over them; or, where nothing new is said, why; nothing while no
/// conversation can be written in.
private struct ChatFoot: View {
    struct Presentation: Equatable {
        /// What can be written: none while no conversation can be written in.
        let writing: Writing?
        /// What went wrong last.
        let error: String?
        let suggesting: ChatFeature.Suggesting
        let button: ChatFeature.FieldButton
        /// The spoken conversation held in it, and its button.
        let call: ChatFeature.Call
        let talk: TalkButton
        /// Where they write, when they do: its field claims the keyboard as it appears there.
        let writingIn: ChatFeature.Place?
    }

    let presentation: Presentation
    @Binding var draft: String
    @Binding var selection: TextSelection?
    let focus: FocusState<ChatFeature.Place?>.Binding
    let place: ChatFeature.Place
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
                CallNote(call: presentation.call)
                Composer(
                    suggesting: presentation.suggesting, button: presentation.button, talk: presentation.talk,
                    writingIn: presentation.writingIn, draft: $draft, selection: $selection, focus: focus,
                    place: place, actions: actions)
            }
        }
    }
}

/// The field and its buttons, with who an `@` could be over them.
private struct Composer: View {
    let suggesting: ChatFeature.Suggesting
    let button: ChatFeature.FieldButton
    let talk: TalkButton
    let writingIn: ChatFeature.Place?
    @Binding var draft: String
    @Binding var selection: TextSelection?
    let focus: FocusState<ChatFeature.Place?>.Binding
    let place: ChatFeature.Place
    let actions: Actions

    var body: some View {
        switch suggesting {
        case .nobody: EmptyView()
        case .some(let suggestions, let picked): Suggestions(suggestions: suggestions, picked: picked, pick: actions.mention)
        }
        FieldRow {
            MessageField(
                draft: $draft, selection: $selection, focus: focus, place: place, writingIn: writingIn,
                suggesting: suggesting, actions: actions)
        } action: {
            HStack {
                CallButton(talk: talk, action: actions.call)
                FieldButton(button: button, actions: actions)
            }
        }
    }
}

/// What the call held in a conversation says over its field: getting ready, what's heard, or why it
/// ended; nothing while none is held.
private struct CallNote: View {
    let call: ChatFeature.Call

    var body: some View {
        switch call {
        case .none, .speaking, .ended: EmptyView()
        case .gettingReady: FloatingNote("Getting ready to listen…")
        case .hearing(let heard): FloatingNote(heard.isEmpty ? "Listening…" : heard)
        case .failed(let why): FloatingProblem("The call ended: \(why)")
        }
    }
}

/// What writing a message does.
extension Composer {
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

/// The message field, with the keyboard while the focus is where it's shown: Return sends,
/// Shift-Return starts a new line; while there are suggestions, the arrows and Tab pick among them.
private struct MessageField: View {
    @Binding var draft: String
    @Binding var selection: TextSelection?
    let focus: FocusState<ChatFeature.Place?>.Binding
    let place: ChatFeature.Place
    /// Where they write: here, it takes the keyboard as it appears, as a field asked for before it
    /// was there, while its conversation opened, isn't given it otherwise.
    let writingIn: ChatFeature.Place?
    let suggesting: ChatFeature.Suggesting
    let actions: Composer.Actions

    var body: some View {
        TextField("Message · @ to mention", text: $draft, selection: $selection, axis: .vertical)
            .focused(focus, equals: place)
            .onAppear { if writingIn == place { focus.wrappedValue = place } }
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

    /// A key that picks among the suggestions, while there are some: otherwise the field's.
    private func suggestionsKey(_ action: () -> Void) -> KeyPress.Result {
        switch suggesting {
        case .nobody:
            return .ignored
        case .some:
            action()
            return .handled
        }
    }
}

/// The call's button: ends the call held, starts one, or can't yet.
private struct CallButton: View {
    let talk: TalkButton
    let action: () -> Void

    var body: some View {
        switch talk {
        case .end:
            Button(action: action) { Image(systemName: "phone.down.fill") }
                .help("End the call")
                .accessibilityLabel("End Call")
        case .start:
            Button(action: action) { Image(systemName: "waveform") }
                .help("Talk with it")
                .accessibilityLabel("Start Call")
        case .unavailable:
            Button(action: action) { Image(systemName: "waveform") }
                .disabled(true)
                .accessibilityLabel("Start Call")
        }
    }
}

/// The field's button: Stop while a reply is coming; Send; Send, quiet, while there's nothing to send.
private struct FieldButton: View {
    let button: ChatFeature.FieldButton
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
                .accessibilityLabel("Send")
        case .nothingToSend:
            Button(action: actions.send) { Image(systemName: "arrow.up") }
                .disabled(true)
                .accessibilityLabel("Send")
        }
    }
}

/// Who the `@` being typed could be, the one Return picks marked, and who'd join the conversation
/// by it: a click picks any.
private struct Suggestions: View {
    let suggestions: [ShownSuggestion]
    /// The one Return picks.
    let picked: ParticipantSummary
    let pick: (ParticipantSummary) -> Void

    var body: some View {
        FloatingMenu {
            ForEach(suggestions) { (suggestion: ShownSuggestion) in
                FloatingMenuItem(mark: suggestion.participant == picked ? .picked : .plain) {
                    pick(suggestion.participant)
                } label: {
                    ParticipantIcon(kind: suggestion.participant.kind)
                    Text(suggestion.participant.name).foregroundStyle(.primary)
                    switch suggestion.membership {
                    case .member: EmptyView()
                    case .joins: Text("joins").font(.meta).foregroundStyle(.secondary)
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
        /// What was said before them, while there is something.
        let earlier: ChatFeature.Earlier
        /// What the agent is doing before it types, while it is.
        let working: String?
    }

    let presentation: Presentation
    /// ⓘ beside a reply.
    let turnTapped: (MessageID) -> Void
    /// The top of the messages it has came into view, with something said before them.
    let earlierReached: () -> Void
    /// An answer picked under a message that asks a request.
    let requestAnswered: (UUID, AccessAnswer) -> Void

    var body: some View {
        MessageRuns(presentation.messages, position: \.position) { (listed: ListedMessage) in
            MessageRow(shown: listed.shown, caption: listed.caption) {
                turnTapped(listed.id)
            } answered: { answer in
                if let request = listed.shown.asks { requestAnswered(request, answer) }
            }
        } head: {
            // Over the first message while something was said before it: in view, that's read. One
            // for each first message, so each top reached is its own.
            if presentation.earlier != .none {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .onScrollVisibilityChange { visible in
                        if visible { earlierReached() }
                    }
                    .id(presentation.messages.first?.id)
            }
        } foot: {
            if let working = presentation.working { ActivityNote(working) }
        }
    }
}

/// The answers to a request a message asks, under it: Once, Always, Everyone, or No.
private struct RequestAnswers: View {
    let answered: (AccessAnswer) -> Void

    var body: some View {
        Button("Once") { answered(.once) }
        Button("Always") { answered(.always) }
        Button("Everyone") { answered(.everyone) }
        Button("No", role: .destructive) { answered(.no) }
        Button("Never", role: .destructive) { answered(.never) }
    }
}

/// A message, and for a reply of the agent's, ⓘ just after it that shows the turn that made it:
/// one view, stamping in as it comes.
private struct MessageRow: View {
    let shown: ShownMessage
    /// Who said it and when, over the first of a run; nothing over the rest.
    let caption: String?
    let turnTapped: () -> Void
    /// An answer picked to what it asks.
    let answered: (AccessAnswer) -> Void

    var body: some View {
        bubble.transition(.scale(scale: 0.78).combined(with: .opacity))
    }

    private var bubble: some View {
        MessageBubble(
            Self.words(of: shown), tone: shown.whose.tone, lean: shown.id.lean, caption: caption,
            delivery: shown.delivery.bubble,
            // How what it asked was answered, once it was.
            note: shown.answered,
            // What it asks, while it waits: answered here as in the dialog that asks it.
            under: shown.asks == nil ? nil : RequestAnswers(answered: answered)
        ) {
            switch shown.turn {
            case .none: EmptyView()
            // Filled while its turn is shown.
            case .closed: TurnButton(symbol: "info.circle", tapped: turnTapped)
            case .shown: TurnButton(symbol: "info.circle.fill", tapped: turnTapped)
            }
        }
    }

    /// Its words: an agent's as Markdown, inline; anyone else's as written.
    private static func words(of shown: ShownMessage) -> Text {
        guard shown.whose == .agent else { return Text(shown.text) }
        do {
            var words = try AttributedString(
                markdown: shown.text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
            // A link is in the bubble's own ink, which reads on it: underlined, to tell it from the rest.
            for run in words.runs where run.link != nil { words[run.range].underlineStyle = .single }
            return Text(words)
        } catch {
            // What isn't Markdown reads as it was written.
            return Text(shown.text)
        }
    }
}

/// ⓘ beside a reply: it opens the turn that made it.
private struct TurnButton: View {
    let symbol: String
    let tapped: () -> Void

    var body: some View {
        Button(action: tapped) { Image(systemName: symbol).glyph() }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("What the agent did for this")
            .accessibilityLabel("What the agent did")
    }
}

extension Delivery {
    /// How a bubble draws it.
    fileprivate var bubble: BubbleDelivery {
        switch self {
        case .said: .said
        case .sending: .sending
        }
    }
}

