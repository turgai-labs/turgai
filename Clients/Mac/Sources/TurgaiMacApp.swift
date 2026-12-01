import MacApp
import MacServer
import SwiftUI

/// The Mac app: a skylark in the menu bar, the client's windows, and Turgai itself running in this
/// process beside them.
@main
struct TurgaiMacApp: App {
    @State private var client: MacClient
    @State private var server: Runtime

    init() {
        let client = MacClient()
        _client = State(initialValue: client)
        // The client asks this Mac's Turgai again once it listens, instead of asking until it does.
        _server = State(initialValue: Runtime(port: MacClient.port) { await client.serverListening() })
    }

    var body: some Scene {
        MenuBarExtra {
            OpenChatButton()
            Divider()
            ServerMenu(runtime: server)
        } label: {
            MenuBarSkylark()
        }
        TurgaiWindows(client)
    }
}
