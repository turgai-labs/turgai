import ComposableArchitecture

/// The conversation key, where the spaces and the conversation don't fit side by side: tapped, a
/// call starts and its sheet shows the voice; slid up, the sheet holds the chat to write in, and the
/// call ends; slid down, the voice again, and a call again; ✕, the sheet's down and the call ends.
/// It knows only what it's told: whether a call is held, and whether a conversation is open to talk
/// in; what it needs done, it asks for.
@Reducer
package struct ConversationKeyFeature {
    @ObservableState
    package struct State: Equatable {
        /// What its sheet shows.
        package var sheet = Sheet.down
        /// What it asked for that waits for a conversation to be open.
        package var waits = Waits.nothing
        /// How the call stands, as it's told.
        package var call = Call.none
        /// Whether a conversation is open to talk in, as it's told.
        package var conversation = Conversation.none
        /// Whether the spaces are on top, as it's told: not while a conversation opened from them is.
        package var spaces = Spaces.onTop

        package init(
            sheet: Sheet = .down, waits: Waits = .nothing, call: Call = .none, conversation: Conversation = .none,
            spaces: Spaces = .onTop
        ) {
            self.sheet = sheet
            self.waits = waits
            self.call = call
            self.conversation = conversation
            self.spaces = spaces
        }

        /// Whether it's on screen: over the spaces while they're on top, and while its sheet's up; not
        /// over a conversation opened from them.
        package var presence: Presence {
            switch (spaces, sheet) {
            case (.onTop, _), (.behind, .voice), (.behind, .chat): .shown
            case (.behind, .down): .hidden
            }
        }
    }

    /// Whether the spaces are on top, or a conversation opened from them is.
    package enum Spaces: Equatable, Sendable {
        case onTop
        case behind
    }

    /// Whether the key is on screen.
    package enum Presence: Equatable, Sendable {
        case shown
        case hidden
    }

    /// What the key's sheet shows: nothing, as it's down; the voice; or the chat.
    package enum Sheet: Equatable, Sendable {
        case down
        case voice
        case chat
    }

    /// What the key asked for that waits until a conversation's open.
    package enum Waits: Equatable, Sendable {
        case nothing
        case call
    }

    /// Whether a call is held.
    package enum Call: Equatable, Sendable {
        case none
        case held
    }

    /// Whether a conversation is open to talk in.
    package enum Conversation: Equatable, Sendable {
        case none
        case open
    }

    package enum Action: Equatable, ViewAction {
        case view(View)
        /// How the call stands now.
        case callIs(Call)
        /// Whether a conversation is open now.
        case conversationIs(Conversation)
        /// Whether the spaces are on top now.
        case spacesAre(Spaces)
        /// It's put down, and forgets what it waited for: another space, or signed out.
        case reset
        case delegate(Delegate)

        @CasePathable
        package enum View: Equatable {
            case tapped
            case slidUp
            case slidDown
            /// Its sheet's ✕, or a tap around it.
            case closed
        }

        /// What it asks to be done.
        @CasePathable
        package enum Delegate: Equatable {
            /// The latest conversation opened, where the person is: not brought up over the spaces.
            case openLatest
            case startCall
            case endCall
            /// The open conversation is what they write in: its field has the keyboard.
            case bringUp
            /// The open conversation is out of sight: its field has no keyboard.
            case putAway
        }
    }

    package init() {}

    package var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .view(.tapped):
                if state.call == .held {
                    state.sheet = .down
                    state.waits = .nothing
                    return .send(.delegate(.endCall))
                }
                state.sheet = .voice
                switch state.conversation {
                case .open:
                    return .send(.delegate(.startCall))
                case .none:
                    state.waits = .call
                    return .send(.delegate(.openLatest))
                }

            case .view(.slidUp):
                guard state.sheet != .chat else { return .none }
                state.sheet = .chat
                state.waits = .nothing
                // What's written isn't heard.
                return .merge(
                    state.conversation == .none ? .send(.delegate(.openLatest)) : .none,
                    .send(.delegate(.bringUp)),
                    state.call == .held ? .send(.delegate(.endCall)) : .none)

            case .view(.slidDown):
                guard state.sheet == .chat else { return .none }
                state.sheet = .voice
                return .merge(
                    .send(.delegate(.putAway)),
                    state.call == .none && state.conversation == .open ? .send(.delegate(.startCall)) : .none)

            case .view(.closed):
                state.sheet = .down
                state.waits = .nothing
                return .merge(.send(.delegate(.putAway)), state.call == .held ? .send(.delegate(.endCall)) : .none)

            case .callIs(let call):
                state.call = call
                return .none

            case .conversationIs(let conversation):
                state.conversation = conversation
                // The call it asked for, now that there's a conversation for it.
                guard conversation == .open, state.waits == .call, state.sheet == .voice else { return .none }
                state.waits = .nothing
                return .send(.delegate(.startCall))

            case .spacesAre(let spaces):
                state.spaces = spaces
                return .none

            case .reset:
                state.sheet = .down
                state.waits = .nothing
                return .none

            case .delegate:
                return .none
            }
        }
    }
}
