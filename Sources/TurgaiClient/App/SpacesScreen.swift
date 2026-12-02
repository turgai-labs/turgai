import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// Someone's spaces, written once for every platform that shows them on one screen: the shown
/// space's pages, conversations and tasks in the sidebar, its name heading it, and the open
/// conversation beside them; where the two don't fit side by side, the conversation comes over the
/// spaces. A page, every space, a space's settings and the account open as sheets over everything;
/// a task's info is pushed over the tasks.
@ViewAction(for: AppFeature.self)
package struct SpacesScreen: View {
    @Bindable package var store: StoreOf<AppFeature>
    @Environment(\.isNarrow) private var isNarrow
    /// Where every space zooms out of, the space's heading, and where a page zooms out of, its tile.
    @Namespace private var spaces
    @Namespace private var pages
    /// Where a conversation zooms out of: the agent, or its row.
    @Namespace private var conversations

    package init(store: StoreOf<AppFeature>) {
        self.store = store
    }

    package var body: some View {
        // The two sides, then what opens over them.
        let split: SpacesSplit<SpacesSide<SpaceList>, ConversationSide<ChatView>> = SpacesSplit(column: column) {
            SpacesSide(title: store.sidebar.shownSpaceName, bar: bar, actions: barActions, spaces: spaces) {
                SpaceList(store: sidebar, pages: store.scope(\.pages, action: \.pages), opening: opening)
            }
        } conversation: {
            ConversationSide(
                notKept: store.sessionNotKept, hue: store.sidebar.shownSpaceHue,
                zoom: ConversationZoomFrom(source: store.conversationZoom, namespace: conversations),
                dismissNotKept: dismissNotKept
            ) {
                ChatView(title: store.sidebar.openTitle, store: store.scope(\.chat, action: \.chat))
            }
        }
        SpacesPresenting(store: store, spaces: spaces, pages: pages) { split }
            .environment(\.conversationZoom, conversations)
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
            openAccount: { send(.accountShown(true)) }, openAgent: { send(.agentTapped) })
    }
}

/// What opens over the spaces, presented over `content`: the sidebar's dialogs and every space,
/// zooming out of the space's head; a page, zooming out of its tile; what waits for an answer; the
/// account. Part of the screen, which holds the store.
@ViewAction(for: AppFeature.self)
private struct SpacesPresenting<Content: View>: View {
    @Bindable var store: StoreOf<AppFeature>
    let spaces: Namespace.ID
    let pages: Namespace.ID
    @ViewBuilder let content: Content

    var body: some View {
        let sidebarPresented =
            content
            .modifier(SidebarDialogs(store: store.scope(\.sidebar, action: \.sidebar)))
            .modifier(SpacesSheet(store: store.scope(\.sidebar, action: \.sidebar), namespace: spaces))
            .environment(\.pageZoom, pages)
        sidebarPresented
            .sheet(item: $store.scope(\.openPage, action: \.openPage)) { page in PageSheet(page: page, namespace: pages)
            }
            .modifier(RequestDialog(store: store.scope(\.requests, action: \.requests)))
            .sheet(isPresented: $store.accountShown.sending(\.view.accountShown)) {
                AccountSheet(profile: store.scope(\.profile, action: \.profile)) { send(.accountShown(false)) }
            }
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
        let openAgent: () -> Void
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
            // Where the conversation isn't beside the spaces, the agent at their foot, where the
            // conversation's field is once it's open.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if bar.showsAgent {
                    ScreenFoot(alignment: .trailing) {
                        AgentButton(open: actions.openAgent).modifier(ConversationZoomSource(source: .agent))
                    }
                }
            }
            // Rows a finger's worth tall.
            .fingerRows()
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
                .matchedTransitionSource(id: SpacesSheet.source, in: spaces)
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
    @Environment(\.isNarrow) private var isNarrow
    let notKept: String?
    let hue: SpaceHue
    let zoom: ConversationZoomFrom
    let dismissNotKept: () -> Void
    @ViewBuilder let chat: Chat

    var body: some View {
        chat
            .safeAreaInset(edge: .top) {
                if let notKept { SessionNotKeptNote(reason: notKept, dismiss: dismissNotKept) }
            }
            .inlineTitle()
            // A reply's turn over the conversation where the window is narrow; beside it where it
            // isn't.
            .environment(\.detailsPresentation, isNarrow ? .sheet : .inspector)
            .splitViewGround(WorkingField(hue: hue))
            // Coming over the spaces, it zooms out of what opened it.
            .zooming(from: zoom.source, in: zoom.namespace)
    }
}

/// What a conversation zooms out of, and where those it can are.
private struct ConversationZoomFrom {
    let source: ConversationZoom
    let namespace: Namespace.ID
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
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { page.send(.view(.closeTapped)) }
                }
            }
        }
        .zooming(from: page.address, in: namespace)
    }
}

/// The account, as a sheet over everything, with ✕ to close it.
private struct AccountSheet: View {
    let profile: StoreOf<ProfileFeature>
    let close: () -> Void

    var body: some View {
        NavigationStack {
            ProfileView(store: profile, signedOut: close)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close, action: close) }
                }
        }
    }
}

/// The agent, at the screen's foot where a conversation's send is: glass in the listening blue, its
/// light drifting inside; pressed, it carries on the latest conversation.
private struct AgentButton: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) { AgentLight() }
            .buttonStyle(FootActionStyle(tint: .agentLightDeep))
            .accessibilityLabel("Open the last conversation")
    }
}

/// The account: the person's initial on a stamp of their messages' yellow.
private struct AccountButton: View {
    let initial: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            PersonMark(initial: initial).markTapArea()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Account")
    }
}
