import ComposableArchitecture

#if os(macOS)
    import AppKit
#endif

/// Bringing the app forward: on a Mac, where it may sit behind other apps, or only in the menu
/// bar; elsewhere it's already in front while it's used.
@DependencyClient
package struct AppActivation: Sendable {
    package var bringForward: @Sendable () async -> Void
}

extension AppActivation: DependencyKey {
    package static let liveValue = AppActivation(bringForward: {
        #if os(macOS)
            await MainActor.run { NSApplication.shared.activate() }
        #endif
    })
}

extension DependencyValues {
    package var appActivation: AppActivation {
        get { self[AppActivation.self] }
        set { self[AppActivation.self] = newValue }
    }
}
