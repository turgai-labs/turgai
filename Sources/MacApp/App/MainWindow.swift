import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiDesign
import TurgaiModels

/// The main window, once someone is signed in, as the system splits one: the person's spaces on a
/// rail and the shown space's pages, conversations and tasks in its sidebar; the open conversation,
/// or page, beside them, Turgai's field behind. The objects open in a window of their own.
@ViewAction(for: AppFeature.self)
struct MainWindow: View {
    @Bindable var store: StoreOf<AppFeature>
    @Environment(\.openWindow) private var openWindow
    /// What opens zooming out of where it was asked for.
    @Namespace private var zoom
    /// The field with the keyboard: the conversation's, as the chat says.
    @FocusState private var focus: ChatFeature.Place?

    var body: some View {
        // A step each, so each is type-checked on its own.
        let spaces = SpacesPanel(
            choices: store.sidebar.spaceChoices, heading: store.sidebar.heading,
            actions: .init(
                switchTo: { sidebar.send(.view(.spaceSwitched($0))) }, add: told(.addSpaceTapped),
                all: { openWindow(id: WindowID.spaces) }, pick: { menuPicked($0) })
        ) {
            SpaceList(store: sidebar, opening: opening, zoom: zoom) {
                PageTiles(store: store.scope(\.pages, action: \.pages), zoom: zoom, open: opening.page)
            }
        }
        let conversation = ChatView(
            title: store.sidebar.openTitle, place: .column, focus: $focus, call: store.call.line,
            store: store.scope(\.chat, action: \.chat))
            .safeAreaInset(edge: .top) {
                if let reason = store.sessionNotKept {
                    SessionNotKeptNote(reason: reason) { send(.sessionNotKeptDismissed) }
                }
            }
        let split = NavigationSplitView {
            spaces
        } detail: {
            conversation
        }
        .toolbar { WindowToolbar(initial: store.profile.initial, name: store.profile.currentUser?.name) }
        .bind($store.chat.focus, to: $focus)
        // The space's field, behind the whole window.
        .background { WorkingField(hue: store.sidebar.shownSpaceHue) }
        // What the agent did for a reply, beside the window's sides.
        .inspector(isPresented: turnBeside) {
            if let details = turnDetails { TurnDetailsView(store: details) }
        }
        // What waits for an answer.
        split.confirmationDialog($store.scope(\.requests.dialog, action: \.requests.dialog))
    }

    /// A reply's turn, beside the sides.
    private var turnBeside: Binding<Bool> { Binding($store.scope(\.chat.turnDetails, action: \.chat.turnDetails)) }

    /// The reply's turn that's open.
    private var turnDetails: StoreOf<TurnDetails>? {
        store.scope(\.chat.turnDetails, action: \.chat.turnDetails.presented)
    }

    /// How what's in the space's column opens: a conversation beside it; a page or a task's info in
    /// a window of its own.
    private var opening: SpaceOpening {
        SpaceOpening(
            conversation: { send(.conversationTapped($0)) }, page: { openWindow(id: WindowID.page, value: $0) },
            task: { openWindow(id: WindowID.task, value: $0) })
    }

    /// Tells the sidebar what the person did.
    private func told(_ action: SidebarFeature.Action.View) -> () -> Void {
        { sidebar.send(.view(action)) }
    }

    /// The space's menu: its settings in a window of their own; the rest as the sidebar does them.
    private func menuPicked(_ item: SidebarFeature.SpaceMenuItem) {
        switch item {
        case .settings:
            if let space = store.sidebar.shownSpaceID { openWindow(id: WindowID.spaceSettings, value: space) }
        case .invite, .bots, .integrations, .rename, .archive, .unarchive:
            sidebar.send(.view(.spaceMenuPicked(item)))
        }
    }

    private var sidebar: StoreOf<SidebarFeature> {
        store.scope(\.sidebar, action: \.sidebar)
    }
}

/// The window's toolbar: the objects, and who's signed in.
private struct WindowToolbar: ToolbarContent {
    let initial: String
    /// Their name, once it's read.
    let name: String?

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) { ObjectsButton() }
        ToolbarItem(placement: .primaryAction) { AccountButton(initial: initial, name: name) }
            // A stamp of its own, not on the toolbar's glass.
            .sharedBackgroundVisibility(.hidden)
    }
}

/// The View menu's items: the sidebar, every space, and the objects' window.
struct PanelCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // The sidebar shown or hidden as the system's command does it; after it, every space and the
        // objects.
        SidebarCommands()
        CommandGroup(after: .sidebar) {
            Button("Spaces…") { openWindow(id: WindowID.spaces) }
                .keyboardShortcut("k", modifiers: .command)
            Button("Objects") { openWindow(id: WindowID.objects) }
                .keyboardShortcut("o", modifiers: [.option, .command])
        }
    }
}

/// Who's signed in, as their initial on a stamp of their messages' yellow: it opens their profile.
private struct AccountButton: View {
    let initial: String
    /// Their name, once it's read.
    let name: String?
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button {
            openSettings()
        } label: {
            PersonMark(initial: initial)
        }
        .buttonStyle(.plain)
        .help(name ?? "Profile")
        .accessibilityLabel("Profile")
    }
}

/// Opens the objects' window.
private struct ObjectsButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: WindowID.objects)
        } label: {
            Label("Objects", systemImage: "cube")
        }
        .help("Objects")
    }
}
