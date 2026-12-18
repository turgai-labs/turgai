import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// Someone's spaces, written once for every platform that shows them on one screen: the shown
/// space's pages, conversations and tasks in the spaces, its name heading it, and the open
/// conversation beside them; where the two don't fit side by side, the conversation comes over the
/// spaces. A page, every space, a space's settings and the account open as sheets over everything;
/// a task's info is pushed over the tasks. Where they don't fit side by side, the conversation key is
/// at the foot, over everything, and the sheet it opens above it: its voice as a call's held, or the
/// chat.
@ViewAction(for: Workspace.self)
package struct SpacesScreen: View {
    @Bindable package var store: StoreOf<Workspace>
    @Environment(\.isNarrow) private var isNarrow
    /// What opens zooming out of where it was asked for: every space, out of the space's heading;
    /// a page, out of its tile.
    @Namespace private var zoom
    /// The field with the keyboard: the conversation's, where it's shown, as the chat says.
    @FocusState private var focus: ChatFeature.Place?

    package init(store: StoreOf<Workspace>) {
        self.store = store
    }

    package var body: some View {
        // The shown space's column: its pages, conversations and tasks, each its own feature's; a
        // task's info over it, and the spaces' bar, title and what they open around it. A step each,
        // so each is type-checked on its own.
        let listed = ScreenColumn {
            // A page and a task's info open over the column; a conversation, beside it.
            Section {
                PagesGrid(store: pages, zoom: zoom, opening: .overThePages)
            } header: {
                PagesGridHeader(store: pages)
            }
            Section {
                ConversationList(store: spaces) { send(.conversationTapped($0)) }
            } header: {
                ConversationListHeader(store: spaces)
            }
            Section {
                TaskList(store: tasks, opening: .overTheTasks)
            } header: {
                TaskListHeader(store: tasks)
            }
        }
        let side = Sidebar(
            store: spaces, zoom: zoom,
            account: AccountEntry(initial: store.profile.initial) { send(.accountOpened) }
        ) {
            PagesSheet(store: pages, zoom: zoom) { TaskInfoSheet(store: tasks) { listed } }
        }
        // The two sides, then what opens over them: a page, zooming out of its tile; what waits for an
        // answer; the account.
        // The speak button at the foot, where the sides don't fit side by side; over it, as they speak,
        // the voice; as they write over the spaces, the conversation. Tapped, they speak, or stop; slid
        // up, they write; slid down, they speak again; ✕, or a tap around it, they only read.
        // What waits for an answer is asked over all of it, a sheet that's up included.
        AskingRequests(store: store.scope(\.requests, action: \.requests)) {
            ConversationFoot(
                showing: showing, voice: store.voice, problem: store.callProblem,
                slideUp: { send(.writeSlid, animation: .default) },
                slideDown: { send(.speakSlid, animation: .default) },
                close: { send(.popupClosed, animation: .default) }
            ) {
                SpeakButton(
                    shows: store.speakButtonShows, tap: { send(.speakButtonTapped, animation: .default) },
                    swipeUp: { send(.writeSlid, animation: .default) })
            } chat: {
                // Another conversation is another view.
                if let chat { PopupConversation(focus: $focus, store: chat).id(chat.id) } else { LoadingScreen() }
            } board: {
                SpacesSplit(column: column) {
                    side
                } conversation: {
                    conversation
                }
            }
            .bind($store.writingIn, to: $focus)
            // The space's field, behind the whole window.
            .background { WorkingField(hue: hue) }
            // What the agent did for a reply: beside the window's sides, or over them where there's no
            // room.
            .inspector(isPresented: turnBeside) {
                // A bar of its own, with its title and ✕: it's beside the sides, in no stack of theirs.
                if let details = turnDetails { NavigationStack { TurnDetailsView(store: details) } }
            }
            .sheet(item: turnOver) { (details: StoreOf<TurnDetails>) in
                SheetAskingRequests { NavigationStack { TurnDetailsView(store: details) } }
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: accountShown) {
                SheetAskingRequests { ClosingSheet(close: closeAccount) { ProfileView(store: profile) } }
            }
        }
    }

    /// A reply's turn, beside the sides, where the window has room for it.
    private var turnBeside: Binding<Bool> {
        isNarrow ? .constant(false) : Binding($store.scope(\.chat?.turnDetails, action: \.chat.turnDetails))
    }

    /// A reply's turn, over the sides, where the window is narrow.
    private var turnOver: Binding<StoreOf<TurnDetails>?> {
        isNarrow ? $store.scope(\.chat?.turnDetails, action: \.chat.turnDetails) : .constant(nil)
    }

    /// The reply's turn that's open.
    private var turnDetails: StoreOf<TurnDetails>? {
        store.scope(\.chat?.turnDetails, action: \.chat.turnDetails.presented)
    }

    /// The shown space's colour, its field's.
    private var hue: SpaceHue { store.spaces.shownSpaceHue }

    /// Whether the account's open over the spaces.
    private var accountShown: Binding<Bool> {
        // A sheet's presented as SwiftUI has it, by whether it's up: closed as it's slid away.
        Binding { store.account == .open } set: { up in if !up { send(.accountClosed) } }
    }

    private var profile: StoreOf<ProfileFeature> { store.scope(\.profile, action: \.profile) }

    private var closeAccount: () -> Void { { send(.accountClosed) } }

    /// The conversation's side: the open one's page, another conversation another view; none open,
    /// that none is.
    private var conversation: some View {
        ConversationSide(notKept: store.sessionNotKept, dismissNotKept: dismissNotKept) {
            if let chat {
                ConversationPage(title: store.spaces.openTitle, focus: $focus, store: chat).id(chat.id)
            } else {
                EmptyScreen("No Conversation Selected")
            }
        }
    }

    /// The open conversation: none while none is.
    private var chat: StoreOf<ChatFeature>? { store.scope(\.chat, action: \.chat) }

    /// What's at the foot: nothing where both sides fit; otherwise the speak button, over the spaces;
    /// the voice above it as they speak; the conversation as they write over the spaces.
    private var showing: ConversationShowing {
        guard isNarrow else { return .away }
        switch (store.compactColumn, store.mode) {
        case (_, .speaking): return .voice
        case (.sidebar, .writing(.popup)): return .chat
        case (.sidebar, _): return .key
        default: return .away
        }
    }

    private var spaces: StoreOf<SpacesFeature> { store.scope(\.spaces, action: \.spaces) }

    private var tasks: StoreOf<TasksFeature> { store.scope(\.tasks, action: \.tasks) }

    private var pages: StoreOf<PagesFeature> { store.scope(\.pages, action: \.pages) }

    /// Which side is on top where only one fits.
    private var column: Binding<NavigationSplitViewColumn> { $store.compactColumn.sending(\.view.compactColumnChanged) }

    private var dismissNotKept: () -> Void { { send(.sessionNotKeptDismissed) } }
}

/// The spaces beside the conversation, split as the system splits them: where only one fits,
/// `column` says which is on top.
private struct SpacesSplit<Side: View, Conversation: View>: View {
    @Binding var column: NavigationSplitViewColumn
    @ViewBuilder let side: Side
    @ViewBuilder let conversation: Conversation

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            side
        } detail: {
            conversation
        }
    }
}

/// The open conversation, `chat`, beside the spaces or over them; over it, a note while the sign-in
/// isn't kept; the space's field behind both sides.
private struct ConversationSide<Chat: View>: View {
    let notKept: String?
    let dismissNotKept: () -> Void
    @ViewBuilder let chat: Chat

    var body: some View {
        chat
            .safeAreaInset(edge: .top) {
                if let notKept { SessionNotKeptNote(reason: notKept, dismiss: dismissNotKept) }
            }
            .toolbarTitleDisplayMode(.inline)
            // Its foot is its own field, not a toolbar: the spaces' bottom toolbar is hidden as it comes.
            .withoutBottomBar()
            .clearSplitViewGround()
    }
}
