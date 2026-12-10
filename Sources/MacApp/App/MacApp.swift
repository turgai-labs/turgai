import AppKit
import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiDesign
import TurgaiModels

/// The Mac app's client: the store its windows show, which asks Turgai on this Mac what to show.
/// The app bundle runs it beside that Turgai, and tells it when Turgai listens.
@MainActor
public final class MacClient {
    let store = AppFeature.store(server: .own(.onThisMac))

    /// The port of this Mac that Turgai listens on, for the client.
    public static let port = ServerAddress.onThisMac.url.port ?? 3333

    public init() {}

    /// Turgai on this Mac listens now: the client asks it again, instead of asking until it does.
    public func serverListening() async {
        await store.send(.serverListening).finish()
    }
}

/// The Mac app's windows: the conversations and live objects, each page and card in its own, and
/// the profile.
public struct TurgaiWindows: Scene {
    let client: MacClient

    public init(_ client: MacClient) {
        self.client = client
    }

    public var body: some Scene {
        let app = client.store
        // Open as the app starts, in front, with the app in the Dock while it is.
        Window("Turgai", id: WindowID.chat) {
            RootView(store: app)
                .onAppear {
                    DockPresence.shared.windowOpening()
                    NSApplication.shared.activate()
                }
        }
        .defaultLaunchBehavior(.presented)
        .defaultSize(width: 960, height: 720)
        .commands { PanelCommands() }

        Window("Objects", id: WindowID.objects) {
            if let workspace = app.scope(state: \.session.signedIn, action: \.session.signedIn) {
                ObjectsView(store: workspace.scope(\.objects, action: \.objects))
                    .windowMinimum(.list)
            }
        }
        .defaultSize(width: 380, height: 600)

        // Each page in a window of its own, drawn as it says.
        WindowGroup("Page", id: WindowID.page, for: PageAddress.self) { $address in
            if let address {
                PageWindow(address: address)
                    .windowMinimum(.page)
            }
        }
        .defaultSize(width: 420, height: 560)

        // Each object's card in a window of its own, as long as its code is.
        WindowGroup("Card", id: WindowID.card, for: ObjectCardAddress.self) { $address in
            if let address {
                ObjectCardWindow(address: address)
                    .windowMinimum(.card)
            }
        }
        .defaultSize(width: 760, height: 820)

        // Every space, found and picked.
        Window("Spaces", id: WindowID.spaces) {
            if let workspace = app.scope(state: \.session.signedIn, action: \.session.signedIn) {
                SpacesWindow(store: workspace.scope(\.spaces, action: \.spaces))
            }
        }
        .defaultSize(width: 420, height: 560)

        // Each task's info in a window of its own.
        WindowGroup("Task", id: WindowID.task, for: TaskListing.ID.self) { $id in
            // A task gone, the window says so.
            if let id, let workspace = app.scope(state: \.session.signedIn, action: \.session.signedIn),
                let task = workspace.scope(\.tasks.rows[id: id], action: \.tasks.rows[id: id])
            {
                TaskWindowPage(store: task)
            } else {
                EmptyScreen("This task is gone")
            }
        }
        .defaultSize(width: 380, height: 320)

        // Each space's settings in a window of its own.
        WindowGroup("Space Settings", id: WindowID.spaceSettings, for: SpaceID.self) { $id in
            if let id, let workspace = app.scope(state: \.session.signedIn, action: \.session.signedIn) {
                SpaceSettingsWindow(store: workspace.scope(\.spaces, action: \.spaces), id: id)
            }
        }
        .defaultSize(width: 460, height: 560)

        // The profile is the app's settings: ⌘, or the person's stamp opens it.
        Settings {
            if let workspace = app.scope(state: \.session.signedIn, action: \.session.signedIn) {
                ProfileView(store: workspace.scope(\.profile, action: \.profile))
                    // Their memory followed while the window's open: its task ends as the window closes.
                    .task { await workspace.send(.profile(.shown)).finish() }
            }
        }
    }
}

/// The skylark the menu bar item shows, tinted by the system like any status item.
public struct MenuBarSkylark: View {
    public init() {}

    public var body: some View {
        Image(nsImage: .menuBarSkylark)
    }
}

enum WindowID {
    static let chat = "chat"
    static let objects = "objects"
    static let card = "card"
    static let page = "page"
    static let spaces = "spaces"
    static let task = "task"
    static let spaceSettings = "space-settings"
}

/// The menu bar item's Open Chat: the conversations window, in front.
public struct OpenChatButton: View {
    @Environment(\.openWindow) private var openWindow

    public init() {}

    public var body: some View {
        Button("Open Chat") { open(WindowID.chat) }
            .keyboardShortcut("o")
    }

    private func open(_ id: String) {
        DockPresence.shared.windowOpening()
        openWindow(id: id)
        NSApplication.shared.activate()
        // Activation from a menu bar item can be refused while another app is
        // frontmost; bring the window itself forward once SwiftUI has made it.
        Task { @MainActor in
            let window = NSApplication.shared.windows.first { $0.identifier?.rawValue.hasPrefix(id) == true }
            window?.makeKeyAndOrderFront(nil)
            window?.orderFrontRegardless()
        }
    }
}

/// Like Docker: in the Dock while a window is open, menu bar only otherwise. A
/// menu-bar-only app can't reliably bring its windows forward, so a window opened
/// from the menu would stay behind the frontmost app until clicked again.
@MainActor
private final class DockPresence {
    static let shared = DockPresence()

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { notification in
            // Menus and the menu bar extra close windows too; only ours count.
            guard let closing = notification.object as? NSWindow else { return }
            MainActor.assumeIsolated {
                guard closing.canBecomeMain else { return }
                Self.shared.windowClosing(closing)
            }
        }
    }

    func windowOpening() {
        NSApplication.shared.setActivationPolicy(.regular)
        // An app launched menu bar only doesn't load its Dock icon, so the tile
        // would be blank; hand it the bundle's icon.
        NSApplication.shared.applicationIconImage = NSImage(named: NSImage.applicationIconName)
    }

    private func windowClosing(_ closing: NSWindow) {
        let othersOpen = NSApplication.shared.windows.contains {
            $0 !== closing && $0.isVisible && $0.canBecomeMain
        }
        if !othersOpen { NSApplication.shared.setActivationPolicy(.accessory) }
    }
}

extension NSImage {
    /// The skylark at menu bar size, tinted by the system like any status item.
    fileprivate static let menuBarSkylark: NSImage = {
        let image = NSImage.skylark
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()
}
