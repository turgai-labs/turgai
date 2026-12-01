import SwiftUI

/// Turgai on this Mac, in the menu bar item: how it's running, and quitting it, which stops it
/// first.
public struct ServerMenu: View {
    let runtime: Runtime

    public init(runtime: Runtime) {
        self.runtime = runtime
    }

    public var body: some View {
        Text(status)
        Divider()
        Button("Quit Turgai") { runtime.quit() }
            .keyboardShortcut("q")
            .disabled(runtime.status == .stopping)
    }

    private var status: String {
        switch runtime.status {
        case .running: "Turgai is running"
        case .stopping: "Turgai is stopping…"
        case .stopped(let reason): "Turgai stopped: \(reason)"
        }
    }
}
