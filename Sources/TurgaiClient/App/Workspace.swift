import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// Someone signed in, at work: their spaces and the conversation they're having, the space's pages
/// and objects, the page open, what waits for their answer, and who they are. Made as they sign in,
/// gone as they sign out.
@Reducer
package struct Workspace {
    package init() {}

    /// The account's sheet, where it's shown as one: closed, or open.
    package enum Account: Equatable, Sendable {
        case closed
        case open
    }

    @ObservableState
    package struct State: Equatable {
        package var spaces = SpacesFeature.State()
        /// The conversation they're having: none while none is open. Another opened is another state.
        package var chat: ChatFeature.State?
        /// How the next conversation opened is had, as they asked with none open: none otherwise.
        package var wanted: ChatFeature.Mode?
        /// The call held in the open conversation, if one is.
        package var call = CallFeature.State()
        /// The shown space's tasks.
        package var tasks = TasksFeature.State()
        package var objects = ObjectsFeature.State()
        /// The space's pages.
        package var pages = PagesFeature.State()
        /// Who's signed in, and what's remembered about them.
        package var profile = ProfileFeature.State()
        /// What waits for their answer in their spaces.
        package var requests = RequestsFeature.State()
        /// Which side is on top where the spaces and the conversation don't fit side by side: the
        /// conversation, once one's open.
        package var compactColumn = NavigationSplitViewColumn.sidebar
        /// The account, over everything where it's shown as a sheet: closed, or open.
        package var account = Account.closed
        /// Why this sign-in isn't kept for next time, until it's dismissed: none while it is.
        package var sessionNotKept: String?

        package init(sessionNotKept: String? = nil) {
            self.sessionNotKept = sessionNotKept
        }

        /// The call, as the chat shows it.
        var callInChat: ChatFeature.Call { ChatFeature.Call(line: call.line, voice: call.voice) }

        /// How they're having the conversation, or asked to have the one that's opening.
        package var mode: ChatFeature.Mode { chat?.mode ?? wanted ?? .reading }

        /// Where the field with the keyboard is, in the open conversation: none with none open.
        package var writingIn: ChatFeature.Place? {
            get { chat?.writingIn }
            set { chat?.writingIn = newValue }
        }
    }

    package enum Action: BindableAction, ViewAction {
        case binding(BindingAction<State>)
        /// Signed in just now: their spaces and conversations followed, the connection opened.
        case started
        /// The session ended without them signing out: the server refused it, or it ran out.
        case sessionEnded
        case spaces(SpacesFeature.Action)
        case chat(ChatFeature.Action)
        case call(CallFeature.Action)
        case tasks(TasksFeature.Action)
        case objects(ObjectsFeature.Action)
        case pages(PagesFeature.Action)
        case profile(ProfileFeature.Action)
        case requests(RequestsFeature.Action)
        case view(View)
        case delegate(Delegate)

        @CasePathable
        package enum View {
            /// The note that it isn't kept, dismissed.
            case sessionNotKeptDismissed
            /// A conversation picked in the spaces: it opens, on top where only one side fits.
            case conversationTapped(ConversationID)
            /// Which side is on top where only one fits, as the split view says.
            case compactColumnChanged(NavigationSplitViewColumn)
            /// The account opened as a sheet, from its button.
            case accountOpened
            /// Its sheet closed: ✕, or slid away.
            case accountClosed
            /// The speak button tapped: they speak, or stop.
            case speakButtonTapped
            /// Slid down from the popup's conversation: they speak again.
            case speakSlid
            /// Slid up from the speak button or the voice: they write.
            case writeSlid
            /// ✕ on the popup, or a tap around it: they only read.
            case popupClosed
        }

        @CasePathable
        package enum Delegate {
            /// Signed out, saying `notice` as they sign in again: the call ended, the connection closed.
            case signedOut(SignIn.Notice?)
        }
    }

    package var body: some ReducerOf<Self> {
        CombineReducers {
            BindingReducer()
            features
            Reduce(relay)
        }
        // The conversation, while one's open: its work ends as it's closed, or another takes its place.
        .ifLet(\.chat, action: \.chat) { ChatFeature() }
        // While they speak, a conversation to talk in has a call: one they spoke before it opened.
        .onChange(of: \.chat?.talkingIn) { _, state in
            guard state.chat?.mode == .speaking else { return .none }
            return Self.startingCall(state)
        }
        // The conversation, while one's open, told how the call stands, in its own words.
        .onChange(of: \.callInChat) { _, state in
            state.chat == nil ? .none : .send(.chat(.callIs(state.callInChat)))
        }
    }

    /// Its features, each on its part of the state.
    private var features: some ReducerOf<Self> {
        CombineReducers {
            Scope(\.spaces, action: \.spaces) { SpacesFeature() }
            Scope(\.call, action: \.call) { CallFeature() }
            Scope(\.tasks, action: \.tasks) { TasksFeature() }
            Scope(\.objects, action: \.objects) { ObjectsFeature() }
            Scope(\.pages, action: \.pages) { PagesFeature() }
            Scope(\.profile, action: \.profile) { ProfileFeature() }
            Scope(\.requests, action: \.requests) { RequestsFeature() }
        }
    }

    /// What `action` does beyond its features' own: what one says to another.
    private func relay(_ state: inout State, _ action: Action) -> Effect<Action> {
        switch action {
        case .started:
            return .send(.spaces(.signedIn))

        case .sessionEnded:
            return signingOut(state, notice: .sessionEnded)
        case .profile(.delegate(.signOut)):
            return signingOut(state, notice: nil)

        case .view(.sessionNotKeptDismissed):
            state.sessionNotKept = nil
            return .none

        // The spaces says what the chat shows.
        case .spaces(.delegate(.open(let id, let space))):
            // The one open already stays as it is.
            guard id != state.chat?.open.id else { return closingPage(state) }
            // Another conversation is another state: had as they asked before it opened, or as the one
            // before it was. Opened in place of a page; a call is held in one conversation, so it ends
            // as another opens.
            let ending = endingCall(state)
            state.chat = ChatFeature.State(id: id, in: space, mode: state.mode)
            state.wanted = nil
            return .merge(closingPage(state), ending, .send(.chat(.start)))
        case .spaces(.delegate(.close)):
            state.chat = nil
            return endingCall(state)
        // The space shown: its tasks, objects and pages followed; none while it shows none.
        case .spaces(.delegate(.shownSpaceChanged(let space))):
            return .merge(
                .send(.tasks(.follow(space))), .send(.objects(.spaceChanged(space))), .send(.pages(.spaceChanged(space))))
        // What a task couldn't do is said where the space's problems are.
        case .tasks(.delegate(.failed(let why))):
            return .send(.spaces(.failed(why)))
        // What waits for an answer is followed in each of their spaces, as their spaces are now.
        case .spaces(.delegate(.spacesChanged(let spaces))):
            return .send(.requests(.spacesChanged(spaces)))
        case .spaces(.delegate(.spaceChanged(let space))):
            // Another space: its conversation is what's open, not the last one's page.
            return .merge(
                closingPage(state), state.chat?.space.id == space.id ? .send(.chat(.spaceChanged(space))) : .none)

        case .view(.conversationTapped), .view(.compactColumnChanged), .view(.accountOpened), .view(.accountClosed),
            .spaces(.delegate(.chosen)), .spaces(.delegate(.switchedSpace)):
            return arrange(&state, action)

        case .view(.speakButtonTapped), .view(.speakSlid), .view(.writeSlid), .view(.popupClosed):
            return having(&state, action)

        // ＋ in the chat: the spaces starts a conversation in the shown space, and opens it.
        case .chat(.delegate(.newConversation)):
            return .send(.spaces(.startConversation))
        // They speak in the open conversation, or the latest where none's open: a call in it; they
        // stop: it ends.
        case .chat(.delegate(.startSpeaking)):
            return Self.startingCall(state)
        case .chat(.delegate(.stopSpeaking)):
            return endingCall(state)
        default:
            return .none
        }
    }

    /// Signing out, saying `notice` as they sign in again: the call ended and the connection closed
    /// first, then they're signed out.
    private func signingOut(_ state: State, notice: SignIn.Notice?) -> Effect<Action> {
        let ending = state.call.line.isHeld
        return .run { send in
            if ending { await send(.call(.end)) }
            await send(.delegate(.signedOut(notice)))
        }
    }


    /// The page open over the pages closed: nothing while none is.
    private func closingPage(_ state: State) -> Effect<Action> {
        state.pages.open == nil ? .none : .send(.pages(.open(.dismiss)))
    }

    /// The call held ends: nothing while none is.
    private func endingCall(_ state: State) -> Effect<Action> {
        state.call.line.isHeld ? .send(.call(.end)) : .none
    }

    /// A call in the open conversation starts, while none's held and it can be talked in: one that
    /// can't yet has its call as it can.
    private static func startingCall(_ state: State) -> Effect<Action> {
        guard !state.call.line.isHeld, let conversation = state.chat?.talkingIn else { return .none }
        return .send(.call(.start(conversation)))
    }

    /// How they have the conversation, as the speak button and its popup say: the open one's told;
    /// with none open, the latest is opened where they are, to be had that way.
    private func having(_ state: inout State, _ action: Action) -> Effect<Action> {
        let asked: ChatFeature.Action.View
        switch action {
        case .view(.speakButtonTapped): asked = state.mode == .speaking ? .read : .speak
        case .view(.speakSlid): asked = .speak
        // Where they write: in the popup over the spaces; in the conversation's own field over it.
        case .view(.writeSlid): asked = .write(state.compactColumn == .sidebar ? .popup : .column)
        case .view(.popupClosed): asked = .read
        default: return .none
        }
        guard state.chat == nil else { return .send(.chat(.view(asked))) }
        switch asked {
        case .speak:
            state.wanted = .speaking
        case .write(let place):
            state.wanted = .writing(place)
        case .read:
            state.wanted = nil
            return .none
        case .newConversationTapped, .turnTapped, .earlierReached, .requestAnswered, .mentioned, .submitted, .newLineTyped,
            .markMoved, .sendTapped, .stopTapped:
            return .none
        }
        return .send(.spaces(.openLatest))
    }


    /// Which side is on top, where only one fits, and what's over them, as `action` moves them.
    private func arrange(_ state: inout State, _ action: Action) -> Effect<Action> {
        switch action {
        case .view(.conversationTapped(let id)):
            return .send(.spaces(.open(id)))
        case .view(.compactColumnChanged(let column)):
            state.compactColumn = column
            // Back at the spaces' side, the conversation's out of sight.
            return column == .sidebar && state.chat != nil ? .send(.chat(.putAway)) : .none
        case .view(.accountOpened):
            state.account = .open
            return .send(.profile(.shown))
        case .view(.accountClosed):
            state.account = .closed
            return .send(.profile(.hidden))
        // A conversation they asked for, or started, is open: it's on top, its field to write in.
        case .spaces(.delegate(.chosen)):
            state.compactColumn = .detail
            return state.chat == nil ? .none : .send(.chat(.broughtUp(.column)))
        // Another space: its spaces' side first.
        case .spaces(.delegate(.switchedSpace)):
            state.compactColumn = .sidebar
            return state.chat == nil ? .none : .send(.chat(.putAway))
        default:
            return .none
        }
    }
}
