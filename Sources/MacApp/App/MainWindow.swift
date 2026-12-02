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
    let session: Session
    @Bindable var store: StoreOf<AppFeature>
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            SpacesPanel(
                choices: store.sidebar.spaceChoices, heading: store.sidebar.heading,
                actions: .init(
                    switchTo: { sidebar.send(.view(.spaceSwitched($0))) },
                    add: { sidebar.send(.view(.addSpaceTapped)) },
                    all: { openWindow(id: WindowID.spaces) }, pick: { menuPicked($0) })
            ) {
                SpaceList(
                    store: sidebar, pages: store.scope(\.pages, action: \.pages),
                    opening: SpaceOpening(
                        conversation: { send(.conversationTapped($0)) },
                        page: { openWindow(id: WindowID.page, value: $0) },
                        task: { openWindow(id: WindowID.task, value: $0) }))
            }
        } detail: {
            ChatView(title: store.sidebar.openTitle, store: store.scope(\.chat, action: \.chat))
                .safeAreaInset(edge: .top) {
                    if let reason = store.sessionNotKept {
                        SessionNotKeptNote(reason: reason) { send(.sessionNotKeptDismissed) }
                    }
                }
                // The space's field, behind the conversation.
                .background { WorkingField(hue: store.sidebar.shownSpaceHue) }
        }
        .toolbar { WindowToolbar(initial: store.profile.initial, name: store.profile.me.loaded?.name) }
        .modifier(SidebarDialogs(store: sidebar))
        .modifier(
            RequestDialog(store: store.scope(\.requests, action: \.requests)))
    }

    /// The space's menu: its settings in a window of their own; the rest as the sidebar does them.
    private func menuPicked(_ item: SidebarFeature.SpaceMenuItem) {
        switch item {
        case .settings:
            if let space = store.sidebar.shownSpaceID { openWindow(id: WindowID.spaceSettings, value: space) }
        case .invite, .bots, .connections, .rename, .archive, .unarchive:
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
    let store: StoreOf<AppFeature>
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

extension Animation {
    /// How the panel's glass draws into its show button and grows out of it.
    fileprivate static let panelMorph = Animation.spring(duration: 0.45, bounce: 0.18)
}
