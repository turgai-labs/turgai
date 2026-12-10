import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// Someone's spaces, written once for every platform that shows them on one screen: the shown
/// space's pages, conversations and tasks in the sidebar, its name heading it, and the open
/// conversation beside them; where the two don't fit side by side, the conversation comes over the
/// spaces. A page, every space, a space's settings and the account open as sheets over everything;
/// a task's info is pushed over the tasks. Where they don't fit side by side, the conversation key is
/// at the foot, over everything, and the sheet it opens above it: its voice as a call's held, or the
/// chat.
@ViewAction(for: AppFeature.self)
package struct SpacesScreen: View {
    @Bindable package var store: StoreOf<AppFeature>
    @Environment(\.isNarrow) private var isNarrow
    /// What opens zooming out of where it was asked for: every space, out of the space's heading;
    /// a page, out of its tile.
    @Namespace private var zoom
    /// The field with the keyboard: the conversation's, where it's shown, as the chat says.
    @FocusState private var focus: ChatFeature.Place?

    package init(store: StoreOf<AppFeature>) {
        self.store = store
    }

    package var body: some View {
        // The two sides, then what opens over them: a page, zooming out of its tile; what waits for an
        // answer; the account.
        keyed {
            SpacesSplit(column: column) {
                side
            } conversation: {
                conversation
            }
        }
        .bind($store.chat.focus, to: $focus)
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
        .sheet(item: openPage) { (page: StoreOf<PageFeature>) in PageSheet(page: page, namespace: zoom) }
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
    private var hue: SpaceHue { store.sidebar.shownSpaceHue }

    /// The page open over the spaces.
    private var openPage: Binding<StoreOf<PageFeature>?> { $store.scope(\.openPage, action: \.openPage) }

    /// Whether the account's open over the spaces.
    private var accountShown: Binding<Bool> { $store.accountShown.sending(\.view.accountShown) }

    private var profile: StoreOf<ProfileFeature> { store.scope(\.profile, action: \.profile) }

    private var closeAccount: () -> Void { { send(.accountShown(false)) } }

    /// The spaces' side: the shown space's column, under its bar.
    private var side: SpacesSide<SpaceList<PageTiles>> {
        SpacesSide(title: store.sidebar.shownSpaceName, bar: bar, actions: barActions, spaces: zoom) {
            SpaceList(store: sidebar, opening: opening, zoom: zoom) {
                PageTiles(store: store.scope(\.pages, action: \.pages), zoom: zoom, open: opening.page)
            }
        }
    }

    /// The open conversation's side.
    private var conversation: ConversationSide<ChatView> { conversation(in: .column) }

    /// The open conversation, shown in `place`.
    private func conversation(in place: ChatFeature.Place) -> ConversationSide<ChatView> {
        ConversationSide(
            notKept: store.sessionNotKept, dismissNotKept: dismissNotKept
        ) {
            ChatView(
                title: store.sidebar.openTitle, place: place, focus: $focus, call: store.call.line,
                store: store.scope(\.chat, action: \.chat))
        }
    }

    /// What a call that failed says.
    private static func callEnded(_ why: String) -> String { "The call ended: \(why)" }

    /// `board` under the conversation key, and the sheet it opens: its voice as a call's held, or the
    /// chat, the board blurred and darkened under it.
    private func keyed(@ViewBuilder board: () -> some View) -> some View {
        ConversationFoot(
            showing: keyShowing, voice: voice, problem: store.callState.problem.map(Self.callEnded),
            slideUp: { key(.slidUp) }, slideDown: { key(.slidDown) }, close: { key(.closed) }
        ) {
            ConversationKey(
                shows: ConversationKey.Shows(store.callState), tap: { key(.tapped) }, swipeUp: { key(.slidUp) })
        } chat: {
            conversation(in: .keySheet)
        } board: {
            board()
        }
    }

    /// What the conversation key shows: nothing where both sides fit, or while it's hidden; otherwise
    /// the key, its sheet as it is.
    private var keyShowing: ConversationShowing {
        guard isNarrow else { return .away }
        switch store.key.presence {
        case .hidden: return .away
        case .shown: return store.key.sheet.showing
        }
    }

    /// The conversation key's own store.
    private var keyStore: StoreOf<ConversationKeyFeature> { store.scope(\.key, action: \.key) }

    /// `action` done to the key, what it changes on screen animated.
    private func key(_ action: ConversationKeyFeature.Action.View) {
        withAnimation { _ = keyStore.send(.view(action)) }
    }

    /// What the sheet says while someone's speaking.
    private var voice: AgentVoice {
        let hearing: String? = if case .open(let heard) = store.call.line { heard } else { nil }
        return AgentVoice(
            call: store.callState, hearing: hearing, messages: store.chat.open?.messages ?? [],
            turn: store.chat.open?.turn)
    }

    private var sidebar: StoreOf<SidebarFeature> { store.scope(\.sidebar, action: \.sidebar) }

    /// Which side is on top where only one fits.
    private var column: Binding<NavigationSplitViewColumn> { $store.compactColumn.sending(\.view.compactColumnChanged) }

    private var dismissNotKept: () -> Void { { send(.sessionNotKeptDismissed) } }

    /// How what's in the space's column opens: a conversation beside it, a page over everything, a
    /// task's info pushed over the tasks.
    private var opening: SpaceOpening {
        SpaceOpening(
            conversation: { send(.conversationTapped($0)) }, page: { send(.pageOpened($0)) },
            task: { sidebar.send(.tasks(.view(.infoOpened($0)))) })
    }

    /// What the spaces' bar shows.
    private var bar: SpacesBar {
        SpacesBar(
            header: store.sidebar.header, choices: store.sidebar.spaceChoices,
            configures: store.sidebar.configuresShownSpace, initial: store.profile.initial, showsAgent: isNarrow)
    }

    /// What the spaces' bar does.
    private var barActions: SpacesBar.Actions {
        SpacesBar.Actions(
            openSpaces: { sidebar.send(.view(.spacesTapped)) },
            switchTo: { sidebar.send(.view(.spaceSwitched($0))) },
            addSpace: { sidebar.send(.view(.addSpaceTapped)) },
            openSettings: { sidebar.send(.view(.spaceMenuPicked(.settings))) },
            openAccount: { send(.accountShown(true)) })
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

/// What the spaces' bar shows: the space heading it, every space in use for its small title's menu,
/// whether its settings open, the person's initial, and whether the agent's at its foot.
private struct SpacesBar: Equatable {
    struct Actions {
        let openSpaces: () -> Void
        let switchTo: (SpaceID) -> Void
        let addSpace: () -> Void
        let openSettings: () -> Void
        let openAccount: () -> Void
    }

    let header: SpaceHeader.Presentation
    let choices: [SidebarFeature.SpaceChoice]
    let configures: Bool
    let initial: String
    /// Where the conversation isn't beside the spaces.
    let showsAgent: Bool
}

/// The shown space's side: `list`, its pages, conversations and tasks, under its name, which drops
/// every space down; its bar.
private struct SpacesSide<List: View>: View {
    let title: String
    let bar: SpacesBar
    let actions: SpacesBar.Actions
    let spaces: Namespace.ID
    @ViewBuilder let list: List

    var body: some View {
        list
            // The space heads the screen, its own way; scrolled away, the bar says its name small, and
            // drops every space down as a menu.
            .navigationTitle(title)
            .largeTitle()
            .toolbarTitleMenu {
                SpaceTitleMenu(
                    choices: bar.choices,
                    actions: .init(switchTo: actions.switchTo, add: actions.addSpace, all: actions.openSpaces))
            }
            .toolbar { SpacesToolbar(bar: bar, actions: actions, spaces: spaces) }
            // A ground of its own, apart from the conversation, its cards standing out on it: light,
            // and the space's field showing through.
            .sideGround()
    }
}

/// The spaces' bar: the space heading it, zooming every space out of it; its settings and the
/// account.
private struct SpacesToolbar: ToolbarContent {
    let bar: SpacesBar
    let actions: SpacesBar.Actions
    let spaces: Namespace.ID

    var body: some ToolbarContent {
        ToolbarItem(placement: .screenHead) {
            SpaceHeader(presentation: bar.header, open: actions.openSpaces)
                .matchedTransitionSource(id: SpacesChooser.zoomSource, in: spaces)
        }
        ToolbarItem(placement: .primaryAction) {
            SpaceSettingsButton(available: bar.configures, open: actions.openSettings)
        }
        ToolbarItem(placement: .primaryAction) { AccountButton(initial: bar.initial, open: actions.openAccount) }
            // A person's picture, as the system has it: not on the bar's glass.
            .sharedBackgroundVisibility(.hidden)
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

/// The page opened, as a sheet zooming out of its tile: its name in the bar, with ✕.
private struct PageSheet: View {
    let page: StoreOf<PageFeature>
    let namespace: Namespace.ID

    var body: some View {
        NavigationStack {
            PageContentView(content: page.content, pressRefused: page.pressRefused) {
                page.send(.view(.acted($0, $1)))
            }
            .navigationTitle(page.address.page.rawValue)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { page.send(.view(.closeTapped)) }
                }
            }
        }
        .zooming(from: page.address.page, in: namespace)
    }
}

/// The account: the person's initial on a stamp of their messages' yellow.
private struct AccountButton: View {
    let initial: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            PersonMark(initial: initial).mark()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Account")
    }
}

extension ConversationKeyFeature.Sheet {
    /// What the key's sheet holds.
    fileprivate var showing: ConversationShowing {
        switch self {
        case .down: .key
        case .voice: .voice
        case .chat: .chat
        }
    }
}
