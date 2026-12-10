import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiDesign
import TurgaiModels

/// The main window, once someone is signed in, as the system splits one: the person's spaces on a
/// rail and the shown space's pages, conversations and tasks in its sidebar; the open conversation,
/// or page, beside them, Turgai's field behind. The objects open in a window of their own.
@ViewAction(for: Workspace.self)
struct MainWindow: View {
    @Bindable var store: StoreOf<Workspace>
    @Environment(\.openWindow) private var openWindow
    /// What opens zooming out of where it was asked for.
    @Namespace private var zoom
    /// The field with the keyboard: the conversation's, as the chat says.
    @FocusState private var focus: ChatFeature.Place?

    var body: some View {
        // A step each, so each is type-checked on its own.
        // The shown space's column: its pages, conversations and tasks, each its own feature's; the
        // spaces' rail and the space's heading around it.
        let column = ScreenColumn {
            // A page and a task's info open in windows of their own; a conversation, beside it.
            Section {
                PagesGrid(
                    store: store.scope(\.pages, action: \.pages), zoom: zoom,
                    opening: .elsewhere { openWindow(id: WindowID.page, value: $0) })
            } header: {
                PagesGridHeader(store: store.scope(\.pages, action: \.pages))
            }
            Section {
                ConversationList(store: store.scope(\.spaces, action: \.spaces)) { send(.conversationTapped($0)) }
            } header: {
                ConversationListHeader(store: store.scope(\.spaces, action: \.spaces))
            }
            Section {
                TaskList(
                    store: store.scope(\.tasks, action: \.tasks),
                    opening: .elsewhere { openWindow(id: WindowID.task, value: $0) })
            } header: {
                TaskListHeader(store: store.scope(\.tasks, action: \.tasks))
            }
        }
        let spaces = WindowSidebar(store: store.scope(\.spaces, action: \.spaces), zoom: zoom) { column }
        let conversation = OpenConversation(
            title: store.spaces.openTitle, focus: $focus, store: store.scope(\.chat, action: \.chat)
        )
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
        .bind($store.writingIn, to: $focus)
        // The space's field, behind the whole window.
        .background { WorkingField(hue: store.spaces.shownSpaceHue) }
        // What the agent did for a reply, beside the window's sides.
        .inspector(isPresented: turnBeside) {
            if let details = turnDetails { TurnDetailsView(store: details) }
        }
        // What waits for an answer.
        split.confirmationDialog($store.scope(\.requests.dialog, action: \.requests.dialog))
    }

    /// A reply's turn, beside the sides.
    private var turnBeside: Binding<Bool> { Binding($store.scope(\.chat?.turnDetails, action: \.chat.turnDetails)) }

    /// The reply's turn that's open.
    private var turnDetails: StoreOf<TurnDetails>? {
        store.scope(\.chat?.turnDetails, action: \.chat.turnDetails.presented)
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

/// The View menu's items: the spaces, every space, and the objects' window.
struct PanelCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // The spaces shown or hidden as the system's command does it; after it, every space and the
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

/// The conversation beside the sidebar: the open one's page, another conversation another view; none
/// open, that none is.
private struct OpenConversation: View {
    let title: String
    let focus: FocusState<ChatFeature.Place?>.Binding
    let store: StoreOf<ChatFeature>?

    var body: some View {
        if let store {
            ConversationPage(title: title, focus: focus, store: store).id(store.id)
        } else {
            EmptyScreen("No Conversation Selected")
        }
    }
}
