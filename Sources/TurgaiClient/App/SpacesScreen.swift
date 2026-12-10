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
            PageTiles(store: pages, zoom: zoom, opening: opening.page)
            SpaceConversations(store: spaces, open: opening.conversation)
            TasksSection(store: tasks, opening: opening.task)
        }
        let side = SpacesFrame(
            store: spaces, zoom: zoom,
            frame: .screen(AccountEntry(initial: store.profile.initial) { send(.accountShown(true)) })
        ) {
            PagesSheet(store: pages, zoom: zoom) { TaskInfoSheet(store: tasks) { listed } }
        }
        // The two sides, then what opens over them: a page, zooming out of its tile; what waits for an
        // answer; the account.
        ChatKey(store: store.scope(\.chat, action: \.chat), side: store.compactColumn == .sidebar ? .spaces : .conversation) {
            conversation(in: .keySheet)
        } board: {
            SpacesSplit(column: column) {
                side
            } conversation: {
                conversation
            }
        }
        .bind($store.chat.writingIn, to: $focus)
        // The space's field, behind the whole window.
        .background { WorkingField(hue: hue) }
        // What the agent did for a reply: beside the window's sides, or over them where there's no
        // room.
        .inspector(isPresented: turnBeside) {
            // A bar of its own, with its title and ✕: it's beside the sides, in no stack of theirs.
            if let details = turnDetails { NavigationStack { TurnDetailsView(store: details) } }
        }
        .sheet(item: turnOver) { (details: StoreOf<TurnDetails>) in
            NavigationStack { TurnDetailsView(store: details) }.presentationDetents([.medium, .large])
        }
        .confirmationDialog($store.scope(\.requests.dialog, action: \.requests.dialog))
        .sheet(isPresented: accountShown) {
            ClosingSheet(close: closeAccount) { ProfileView(store: profile) }
        }
    }

    /// A reply's turn, beside the sides, where the window has room for it.
    private var turnBeside: Binding<Bool> {
        isNarrow ? .constant(false) : Binding($store.scope(\.chat.turnDetails, action: \.chat.turnDetails))
    }

    /// A reply's turn, over the sides, where the window is narrow.
    private var turnOver: Binding<StoreOf<TurnDetails>?> {
        isNarrow ? $store.scope(\.chat.turnDetails, action: \.chat.turnDetails) : .constant(nil)
    }

    /// The reply's turn that's open.
    private var turnDetails: StoreOf<TurnDetails>? {
        store.scope(\.chat.turnDetails, action: \.chat.turnDetails.presented)
    }

    /// The shown space's colour, its field's.
    private var hue: SpaceHue { store.spaces.shownSpaceHue }

    /// Whether the account's open over the spaces.
    private var accountShown: Binding<Bool> { $store.accountShown.sending(\.view.accountShown) }

    private var profile: StoreOf<ProfileFeature> { store.scope(\.profile, action: \.profile) }

    private var closeAccount: () -> Void { { send(.accountShown(false)) } }

    /// The open conversation's side.
    private var conversation: ConversationSide<ChatView> { conversation(in: .column) }

    /// The open conversation, shown in `place`.
    private func conversation(in place: ChatFeature.Place) -> ConversationSide<ChatView> {
        ConversationSide(
            notKept: store.sessionNotKept, dismissNotKept: dismissNotKept
        ) {
            ChatView(
                title: store.spaces.openTitle, place: place, focus: $focus,
                store: store.scope(\.chat, action: \.chat))
        }
    }

    private var spaces: StoreOf<SpacesFeature> { store.scope(\.spaces, action: \.spaces) }

    private var tasks: StoreOf<TasksFeature> { store.scope(\.tasks, action: \.tasks) }

    private var pages: StoreOf<PagesFeature> { store.scope(\.pages, action: \.pages) }

    /// Which side is on top where only one fits.
    private var column: Binding<NavigationSplitViewColumn> { $store.compactColumn.sending(\.view.compactColumnChanged) }

    private var dismissNotKept: () -> Void { { send(.sessionNotKeptDismissed) } }

    /// How what's in the space's column opens: a conversation beside it, a page over everything, a
    /// task's info pushed over the tasks.
    private var opening: SpaceOpening {
        SpaceOpening(
            conversation: { send(.conversationTapped($0)) }, page: .overThePages,
            task: .overTheTasks)
    }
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
