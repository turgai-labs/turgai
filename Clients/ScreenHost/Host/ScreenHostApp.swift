import SwiftUI

/// The app the screen tests are drawn in: nothing of its own, only a window for the system to draw
/// what it draws only in an app.
@main
struct ScreenHostApp: App {
    var body: some Scene {
        WindowGroup { Color.clear }
    }
}
