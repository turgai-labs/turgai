import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The conversation had by its key, where the spaces and it take turns: the key at the foot of
/// `board`; over it, as they speak, the voice; as they write over the spaces, `chat`. Tapped, they
/// speak, or stop; slid up, they write; slid down, they speak again; ✕, or a tap around it, they
/// only read. Where both fit, there's no key.
@ViewAction(for: ChatFeature.self)
package struct ChatKey<Chat: View, Board: View>: View {
    /// Which side is on top, where only one fits.
    package enum Side: Equatable, Sendable {
        case spaces
        case conversation

        /// Where they write, slid up from the key: in its sheet over the spaces; in the
        /// conversation's own field over it.
        fileprivate var writing: ChatFeature.Place {
            switch self {
            case .spaces: .keySheet
            case .conversation: .column
            }
        }
    }

    package let store: StoreOf<ChatFeature>
    let side: Side
    let chat: Chat
    let board: Board
    @Environment(\.isNarrow) private var isNarrow

    package init(store: StoreOf<ChatFeature>, side: Side, @ViewBuilder chat: () -> Chat, @ViewBuilder board: () -> Board) {
        self.store = store
        self.side = side
        self.chat = chat()
        self.board = board()
    }

    package var body: some View {
        ConversationFoot(
            showing: showing, voice: store.voice, problem: store.callProblem,
            slideUp: { send(.write(side.writing), animation: .default) },
            slideDown: { send(.speak, animation: .default) },
            close: { send(.read, animation: .default) }
        ) {
            ConversationKey(
                shows: store.keyShows, tap: { send(store.mode == .speaking ? .read : .speak, animation: .default) },
                swipeUp: { send(.write(side.writing), animation: .default) })
        } chat: {
            chat
        } board: {
            board
        }
    }

    /// What it shows: nothing where both sides fit; otherwise the key, over the spaces; the voice
    /// above it as they speak; the chat as they write over the spaces.
    private var showing: ConversationShowing {
        guard isNarrow else { return .away }
        switch (side, store.mode) {
        case (_, .speaking): return .voice
        case (.spaces, .writing(.keySheet)): return .chat
        case (.spaces, .reading), (.spaces, .writing(.column)): return .key
        case (.conversation, .reading), (.conversation, .writing): return .away
        }
    }
}

extension ChatFeature.State {
    /// What the key shows of the call: nothing going on; listening; the bot at work; speaking; just
    /// ended; or failed.
    var keyShows: ConversationKey.Shows {
        switch call {
        case .none: .idle
        // Getting ready is the agent at work, as the key has it.
        case .gettingReady: .thinking
        case .hearing: open?.turn == nil ? .listening : .thinking
        case .speaking: .speaking
        case .ended: .completed
        case .failed: .error
        }
    }

    /// Why the call ended, said over the key while its sheet's down: none while it didn't fail.
    var callProblem: String? {
        guard case .failed(let why) = call else { return nil }
        return "The call ended: \(why)"
    }

    /// What the key's sheet says while they speak.
    var voice: AgentVoice {
        AgentVoice(call: call, messages: open?.messages ?? [], turn: open?.turn)
    }
}

extension AgentVoice {
    /// What the agent sheet says of a call that stands as `call` says, in a conversation where
    /// `messages` were said and the agent's reply is `turn` while it's worked on: what's heard now,
    /// or else what they said last; the reply as it's typed, or else the last one.
    init(call: ChatFeature.Call, messages: [Message], turn: ChatFeature.Turn?) {
        let (mark, status) = Self.standing(call, turn: turn)
        let lastSaid = messages.lastIndex { $0.role == .user }
        let heard: String? = if case .hearing(let heard) = call, !heard.isEmpty { heard } else { nil }
        let answered = messages.last.flatMap { last in
            last.role == .assistant && lastSaid.map { messages.index(before: messages.endIndex) > $0 } != false
                ? last.text : nil
        }
        self.init(
            mark: mark, status: status, quote: heard ?? lastSaid.map { messages[$0].text },
            reply: turn?.partial.map(\.text).flatMap { $0.isEmpty ? nil : $0 } ?? answered)
    }

    /// The mark and the words for a call that stands as `call`, the agent's reply `turn` while it's
    /// worked on.
    private static func standing(_ call: ChatFeature.Call, turn: ChatFeature.Turn?) -> (Mark, String) {
        switch call {
        case .none: (.quiet, "Tap the key to talk")
        case .gettingReady: (.working, "Getting ready to listen…")
        case .hearing:
            turn == nil ? (.listening, "I\u{2019}m listening…") : (.working, turn?.activity ?? "Thinking…")
        case .speaking: (.speaking, "Speaking…")
        case .ended: (.quiet, "The call ended")
        case .failed(let why): (.problem, "The call ended: \(why)")
        }
    }
}
