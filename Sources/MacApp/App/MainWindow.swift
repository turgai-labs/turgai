import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiModels

/// The main window, once someone is signed in: Turgai's field behind everything, the open
/// conversation over it, and a glass panel on the left, from the window's top, the traffic lights
/// in its corner and the button that hides it just after them, with the person's spaces on a rail
/// and the shown space's conversations. Hidden, its glass shrinks into a button in the same place
/// that brings it back, and grows out of it again. The objects open in a window of their own.
@ViewAction(for: AppFeature.self)
struct MainWindow: View {
    let session: Session
    @Bindable var store: StoreOf<AppFeature>
    @Environment(\.openWindow) private var openWindow

    @ScaledMetric(relativeTo: .body) private var sidebarWidth = Size.panel
    /// Between the panel and the window's edges, and between the panel and the conversation.
    private static let gap = Spacing.small

    var body: some View {
        ZStack {
            WorkingField(hue: store.sidebar.shownSpaceHue)
            // What's open: the page opened from the panel, or else the open conversation. It keeps
            // clear of the panel; the field runs under it.
            Group {
                if let page = store.scope(\.openPage, action: \.openPage) {
                    PageContentView(content: page.content, pressRefused: page.pressRefused) {
                        page.send(.view(.acted($0, $1)))
                    }
                    .navigationTitle(page.address.page.rawValue)
                } else {
                    ChatView(title: store.sidebar.openTitle, store: store.scope(\.chat, action: \.chat))
                }
            }
            .safeAreaInset(edge: .top) {
                if let reason = store.sessionNotKept {
                    SessionNotKeptNote(reason: reason) { send(.sessionNotKeptDismissed) }
                }
            }
            .safeAreaPadding(.leading, store.showsSidebar ? sidebarWidth + Self.gap : 0)
            .toolbar { WindowToolbar(initial: store.profile.initial, name: store.profile.me.loaded?.name) }
            // The left panel's glass, as tall as the window and as wide as the panel when shown.
            GeometryReader { geometry in
                SidebarGlass(
                    isShown: store.showsSidebar, size: CGSize(width: sidebarWidth, height: geometry.size.height),
                    toggle: { withAnimation(.panelMorph) { _ = send(.sidebarToggled) } }
                ) {
                    SpacesPanel(
                        store: sidebar, pages: store.scope(\.pages, action: \.pages),
                        openConversation: { sidebar.send(.view(.selected($0))) }, openPage: { send(.pageOpened($0)) },
                        openPageInWindow: { openWindow(id: WindowID.page, value: $0) })
                }
            }
            .padding(Self.gap)
            // From the window's top, as the system's own sidebars are: the traffic lights sit in it.
            .ignoresSafeArea(.container, edges: .top)
        }
        .modifier(SidebarDialogs(store: sidebar))
        .modifier(
            RequestDialog(store: store.scope(\.requests, action: \.requests)))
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

/// The View menu's items: the conversations panel, with the shortcut it had, every space, and the
/// objects' window.
struct PanelCommands: Commands {
    let store: StoreOf<AppFeature>
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .sidebar) {
            Button(store.sidebarCommand) { withAnimation(.panelMorph) { _ = store.send(.view(.sidebarToggled)) } }
                .keyboardShortcut("s", modifiers: [.control, .command])
            Button("Spaces…") { store.send(.sidebar(.view(.spacesTapped))) }
                .keyboardShortcut("k", modifiers: .command)
            Button("Objects") { openWindow(id: WindowID.objects) }
                .keyboardShortcut("o", modifiers: [.option, .command])
        }
    }
}

/// Who's signed in, as their initial on a stamp of their messages' yellow: it opens their profile.
private struct AccountButton: View {
    @ScaledMetric(relativeTo: .headline) private var side = Size.mark
    let initial: String
    /// Their name, once it's read.
    let name: String?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: WindowID.profile)
        } label: {
            Text(initial)
                .font(.headline.weight(.heavy))
                .foregroundStyle(Color.inkOnSignal)
                .frame(width: side, height: side)
                .background(StampBackground(color: .bubbleYours, lean: Lean(degrees: 4)))
                .contentShape(.rect)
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
