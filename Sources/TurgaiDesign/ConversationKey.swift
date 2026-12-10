import SwiftUI

/// The conversation key: the agent's own place, a wide glass key whose symbol says what the
/// conversation is doing: a microphone while nothing is; a microphone hearing while it listens, on
/// blue glass; dots while it works; a speaker sounding while it speaks, on violet glass; a check as
/// something's finished, a cross as it fails. While someone speaks, the person or the agent, what it
/// shows is larger, and it with it. Tapped, it does what tapping does; swiped up, it opens.
package struct ConversationKey: View {
    /// What the key shows.
    package enum Shows: Equatable, Sendable {
        case idle
        case listening
        case thinking
        case speaking
        case completed
        case error
    }

    let shows: Shows
    let tap: () -> Void
    let swipeUp: () -> Void

    package init(shows: Shows, tap: @escaping () -> Void, swipeUp: @escaping () -> Void) {
        self.shows = shows
        self.tap = tap
        self.swipeUp = swipeUp
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Corner.panel, style: .continuous) }

    /// How strongly its glass takes its colour: enough to be that colour, little enough to stay glass.
    private static let tintStrength = 0.5

    package var body: some View {
        key
            .onTapGesture(perform: tap)
            .gesture(DragGesture().onEnded(swiped))
            .animation(.default, value: shows)
            // A click as a conversation starts.
            .sensoryFeedback(.impact(flexibility: .rigid), trigger: shows, condition: Self.starts)
            .accessibilityElement()
            .accessibilityLabel("Conversation key")
            .accessibilityValue(shows.words)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { tap() }
            .accessibilityAction(named: "Open the conversation") { swipeUp() }
    }

    /// The key itself: wider than it's high, what it holds inside it as a surface holds it, on glass
    /// as the controls around it are, that answers a touch as they do, coloured while someone speaks.
    private var key: some View {
        symbol
            // A key: wide and low.
            .padding(.vertical, Spacing.small)
            .padding(.horizontal, Spacing.page)
            .glassEffect(.regular.tint(shows.tint.opacity(Self.tintStrength)).interactive(), in: shape)
            .contentShape(shape)
    }

    /// A conversation starts: it showed nothing going on, and now shows something.
    private static func starts(_ was: Shows, _ now: Shows) -> Bool {
        was == .idle && now != .idle
    }

    /// What it shows: the system's symbol, which the system animates, in the middle of the room its
    /// largest symbol takes, so the key keeps its size whatever it shows.
    private var symbol: some View {
        Image(systemName: Shows.largest)
            .hidden()
            .overlay {
                Image(systemName: shows.symbol)
                    .foregroundStyle(shows.ink)
                    // What moves lights its parts one after another.
                    .symbolEffect(.variableColor.iterative, isActive: shows.moves)
                    .contentTransition(.symbolEffect(.replace))
            }
            .font(.title)
            .imageScale(shows.speaking ? .large : .medium)
    }

    /// A drag that moved up more than across: swiped up.
    private func swiped(_ drag: DragGesture.Value) {
        guard drag.translation.height < 0, abs(drag.translation.height) > abs(drag.translation.width) else { return }
        swipeUp()
    }
}

extension ConversationKey.Shows {
    /// The symbol that takes the most room: the key's room for every other.
    fileprivate static let largest = "waveform.and.mic"

    fileprivate var symbol: String {
        switch self {
        case .idle: "mic"
        // Listening: the microphone, hearing; speaking: the speaker, sounding.
        case .listening: "waveform.and.mic"
        case .speaking: "speaker.wave.3"
        case .thinking: "ellipsis"
        case .completed: "checkmark"
        case .error: "xmark"
        }
    }

    /// Someone's speaking: the person, or the agent.
    fileprivate var speaking: Bool {
        switch self {
        case .listening, .speaking: true
        case .idle, .thinking, .completed, .error: false
        }
    }

    /// Whether its symbol moves.
    fileprivate var moves: Bool {
        switch self {
        case .listening, .thinking, .speaking: true
        case .idle, .completed, .error: false
        }
    }

    /// The colour its glass takes: black, as the design's key is; listening's while it listens,
    /// speaking's while it speaks.
    fileprivate var tint: Color {
        switch self {
        case .listening: Color(Palette.keyListening)
        case .speaking: Color(Palette.keySpeaking)
        case .idle, .thinking, .completed, .error: .black
        }
    }

    /// Its symbol's colour: white on coloured glass, as on the system's; otherwise what it says.
    fileprivate var ink: Color {
        switch self {
        case .idle, .listening, .speaking: .white
        case .thinking: Color(Palette.keyThinking)
        case .completed: Color(Palette.keyCompleted)
        case .error: Color(Palette.keyError)
        }
    }

    /// What it shows, said.
    fileprivate var words: String {
        switch self {
        case .idle: "Tap to talk"
        case .listening: "Listening"
        case .thinking: "Thinking"
        case .speaking: "Speaking"
        case .completed: "Finished"
        case .error: "Failed"
        }
    }
}

/// What the agent sheet says while someone's speaking: how it stands, with its mark; what the
/// person said, quoted; and what the agent answers.
package struct AgentVoice: Equatable, Sendable {
    /// How it stands, as its mark draws it.
    package enum Mark: Equatable, Sendable {
        /// Nothing's held: the key would start a call.
        case quiet
        /// It hears.
        case listening
        /// The agent is at work.
        case working
        /// The agent's reply is read aloud.
        case speaking
        /// Something went wrong.
        case problem
    }

    package var mark: Mark
    /// How it stands, in words.
    package var status: String
    /// What the person said, quoted: none while nothing has been.
    package var quote: String?
    /// What the agent answers: none while it hasn't.
    package var reply: String?

    package init(mark: Mark, status: String, quote: String? = nil, reply: String? = nil) {
        self.mark = mark
        self.status = status
        self.quote = quote
        self.reply = reply
    }
}

/// What the conversation key shows over what's under it: nothing, where there's no key; the key
/// alone; or its sheet up, holding the voice or the chat.
package enum ConversationShowing: Equatable, Sendable {
    case away
    case key
    case voice
    case chat
}

/// What's under the key's sheet, as the design has it: blurred, and darkened.
package enum Veil {
    /// How much what's under it is blurred.
    package static let blur: CGFloat = 3
    /// How much darker it is.
    package static let dim = 0.45
}

/// The conversation key, and the agent sheet it opens, over `board`: the key in the middle of its
/// foot; above it, as the sheet's up, one sheet floating over the board, blurred and darkened under
/// it. While someone's speaking, it says how it stands, what was said and what the agent answers;
/// slid up, the same sheet holds the whole chat, to write in, over the whole screen, the key away;
/// slid down at its head, or pulled down from its top, it's the voice's again, above the key. ✕ at
/// its head, or a tap anywhere else, ends it.
package struct ConversationFoot<Key: View, Chat: View, Board: View>: View {
    let showing: ConversationShowing
    let voice: AgentVoice
    /// Why something went wrong, over the key while the sheet's down.
    let problem: String?
    let slideUp: () -> Void
    let slideDown: () -> Void
    let close: () -> Void
    let key: Key
    let chat: Chat
    let board: Board

    package init(
        showing: ConversationShowing, voice: AgentVoice, problem: String?, slideUp: @escaping () -> Void,
        slideDown: @escaping () -> Void, close: @escaping () -> Void, @ViewBuilder key: () -> Key,
        @ViewBuilder chat: () -> Chat, @ViewBuilder board: () -> Board
    ) {
        self.showing = showing
        self.voice = voice
        self.problem = problem
        self.slideUp = slideUp
        self.slideDown = slideDown
        self.close = close
        self.key = key()
        self.chat = chat()
        self.board = board()
    }

    package var body: some View {
        ZStack(alignment: .bottom) {
            board.blur(radius: showing.blur)
            switch showing {
            case .away, .key:
                EmptyView()
            case .voice, .chat:
                // Under the sheet, the board darkened; a tap on it ends the conversation.
                Color.black.opacity(Veil.dim).ignoresSafeArea().onTapGesture(perform: close).transition(.opacity)
            }
            // In one place, whatever's shown: the key it holds is the same key throughout, changing as the
            // call does, never swapped for another.
            switch showing {
            case .away: EmptyView()
            case .key, .voice, .chat: foot
            }
        }
        .animation(.default, value: showing)
        .animation(.default, value: voice)
    }

    /// The sheet over the key; why something went wrong over the key while it's down; the key, but
    /// while the sheet holds the chat.
    private var foot: some View {
        ScreenFoot(alignment: .center) {
            switch showing {
            case .voice, .chat:
                // One glass, holding the voice or the chat.
                AgentSheet {
                    switch showing {
                    case .chat:
                        ChatSheet(slideDown: slideDown, close: close) { chat }.transition(.opacity)
                    case .away, .key, .voice:
                        VoiceSheet(voice: voice, slideUp: slideUp, close: close).transition(.opacity)
                    }
                }
                // It grows out of the key, under it, and back into it.
                .transition(.scale(scale: 0, anchor: .bottom).combined(with: .opacity))
            case .away, .key:
                if let problem { FloatingProblem(problem) }
            }
            switch showing {
            case .chat: EmptyView()
            case .away, .key, .voice: key.transition(.scale(scale: 0, anchor: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

extension ConversationShowing {
    /// How much the board's blurred: as the design's veil has it while the sheet's up; not otherwise.
    fileprivate var blur: CGFloat {
        switch self {
        case .away, .key: 0
        case .voice, .chat: Veil.blur
        }
    }
}

/// The agent's sheet: one glass, as tall as what it holds.
private struct AgentSheet<Content: View>: View {
    @ViewBuilder let content: Content

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Corner.card, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .top)
            .clipShape(shape)
            .glassEffect(.regular, in: shape)
    }
}

/// The voice in the agent's sheet: its head, and under it how the call stands, what was said and
/// what the agent answers. Slid up anywhere, the chat; slid down, it's gone.
private struct VoiceSheet: View {
    let voice: AgentVoice
    let slideUp: () -> Void
    let close: () -> Void

    var body: some View {
        SheetHead(slid: slid, close: close)
        // Slid on anywhere, as a sheet is: it has nothing to scroll.
        VoiceView(voice: voice)
            .padding([.horizontal, .bottom], Spacing.section)
            .contentShape(.rect)
            .gesture(DragGesture().onEnded { slid($0.slide) })
    }

    private func slid(_ slide: Slide) {
        switch slide {
        case .up: slideUp()
        case .down: close()
        }
    }
}

/// The chat in the agent's sheet, over the whole screen: its head over what's said, which scrolls
/// under it, as under a sheet's bar. Slid down at its head, or pulled down from its top, the voice.
private struct ChatSheet<Chat: View>: View {
    let slideDown: () -> Void
    let close: () -> Void
    @ViewBuilder let chat: Chat

    var body: some View {
        chat
            .frame(maxHeight: .infinity)
            .safeAreaBar(edge: .top) { SheetHead(slid: slid, close: close) }
            // Pulled down past its top and let go, as a sheet's content is: it's the voice's again.
            .environment(\.pulledDownAtTop, PulledDownAtTop(slideDown))
    }

    private func slid(_ slide: Slide) {
        switch slide {
        case .up: break
        case .down: slideDown()
        }
    }
}

/// Which way a sheet was slid.
private enum Slide {
    case up
    case down
}

extension DragGesture.Value {
    /// Which way it went.
    fileprivate var slide: Slide { translation.height < 0 ? .up : .down }
}

/// The agent sheet's head: the grabber, slid on to change what the sheet holds; ✕ to end it.
private struct SheetHead: View {
    let slid: (Slide) -> Void
    let close: () -> Void

    var body: some View {
        ZStack {
            Capsule().fill(.tertiary).frame(width: Size.mark, height: Size.dot / 2).allowsHitTesting(false)
            // A sheet's close: ✕ on a glass circle, where a sheet has it.
            Button(role: .close, action: close) { Image(systemName: "xmark") }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        // In the sheet's corner, as a sheet's close is.
        .padding(Spacing.small)
        // Slid on, behind ✕, as large as the head and no larger, so ✕ is tapped alone.
        .background { Color.clear.contentShape(.rect).gesture(DragGesture().onEnded { slid($0.slide) }) }
    }
}

/// The voice, as the sheet says it: its mark and how it stands; what was said, quoted; what the agent
/// answers, in its voice's colour.
private struct VoiceView: View {
    let voice: AgentVoice

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                mark
                Text(voice.status).foregroundStyle(.secondary).wrapping()
            }
            .font(.subheadline)
            if let quote = voice.quote {
                Text("\u{201C}\(quote)\u{201D}").font(.title2.weight(.semibold)).wrapping()
            }
            if let reply = voice.reply {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                    Image(systemName: "waveform")
                    Text(reply).wrapping()
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(Color(Palette.keySpeaking))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var mark: some View {
        switch voice.mark {
        case .quiet:
            Image(systemName: "mic").foregroundStyle(.secondary)
        case .listening:
            Image(systemName: "waveform").foregroundStyle(Color(Palette.yellow))
                .symbolEffect(.variableColor.iterative)
        case .working:
            Image(systemName: "circle.fill").imageScale(.small).foregroundStyle(Color(Palette.keyThinking))
                .symbolEffect(.pulse)
        case .speaking:
            Image(systemName: "waveform").foregroundStyle(Color(Palette.keySpeaking))
                .symbolEffect(.variableColor.iterative)
        case .problem:
            Image(systemName: "exclamationmark.circle").foregroundStyle(Color(Palette.keyError))
        }
    }
}

extension Text {
    /// As many lines as it takes, the room it needs taken, however little it's offered: words as they
    /// come in, never cut short.
    fileprivate func wrapping() -> some View {
        lineLimit(nil).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
    }
}

/// What a scroll view does when it's pulled down past its top and let go, as a sheet's content puts
/// the sheet away: what holds it says.
package struct PulledDownAtTop {
    private let action: () -> Void

    package init(_ action: @escaping () -> Void) {
        self.action = action
    }

    package func callAsFunction() { action() }
}

extension EnvironmentValues {
    /// What a scroll view here does when it's pulled down past its top and let go: none where it's in
    /// nothing that puts itself away so.
    @Entry package var pulledDownAtTop: PulledDownAtTop? = nil
}
