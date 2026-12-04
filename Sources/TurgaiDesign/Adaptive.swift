import SwiftUI

// What a screen asks for, said once for every platform: each platform does the closest it has, so
// a screen is written once and never asks which platform it's on.

extension View {
    /// Opens zooming out of `source` in `namespace`, where the platform zooms what it presents; as
    /// it opens anything otherwise.
    package func zooming(from source: some Hashable, in namespace: Namespace.ID) -> some View {
        #if os(iOS)
            navigationTransition(.zoom(sourceID: source, in: namespace))
        #else
            self
        #endif
    }

    /// A screen with no bottom toolbar of its own: the one of what it's pushed over is hidden as it
    /// comes, where the platform has one.
    package func withoutBottomBar() -> some View {
        #if os(iOS)
            toolbarVisibility(.hidden, for: .bottomBar)
        #else
            self
        #endif
    }

    /// A screen's title set large at its head, scrolling small into the bar, where the platform does
    /// that; its bar's own way otherwise.
    package func largeTitle() -> some View {
        #if os(iOS)
            toolbarTitleDisplayMode(.large)
        #else
            self
        #endif
    }
}

extension ToolbarItemPlacement {
    /// A screen's own head, in place of its large title, where the platform has one; its bar's
    /// middle otherwise.
    package static var screenHead: ToolbarItemPlacement {
        #if os(iOS)
            .largeTitle
        #else
            .principal
        #endif
    }

    /// A screen's main action, at its foot where the platform has a bar there; with its other
    /// actions otherwise.
    package static var foot: ToolbarItemPlacement {
        #if os(iOS)
            .bottomBar
        #else
            .primaryAction
        #endif
    }
}

extension View {
    /// A split view's side with no ground of its own, nor the split view, so what's behind the
    /// window shows through, where the platform gives them one.
    package func clearSplitViewGround() -> some View {
        #if os(iOS)
            containerBackground(.clear, for: .navigation)
                .containerBackground(.clear, for: .navigationSplitView)
        #else
            self
        #endif
    }
}

extension View {
    /// A split view's side as a ground of its own, light, with what's behind the split view showing
    /// through it, where the platform lets a side have its own; the side's own otherwise.
    package func sideGround() -> some View {
        #if os(iOS)
            containerBackground(.ultraThinMaterial, for: .navigation)
        #else
            self
        #endif
    }
}

extension Spacing {
    /// Above and below a row's text: a finger's worth where people touch; a pointer's otherwise.
    package static var row: CGFloat {
        #if os(iOS)
            medium
        #else
            tight
        #endif
    }
}

extension EnvironmentValues {
    /// Whether the window is narrow, one side of a split view at a time: a phone's, or an iPad's
    /// sharing its screen. Never where the platform has no narrow windows.
    package var isNarrow: Bool {
        #if os(iOS)
            horizontalSizeClass == .compact
        #else
            false
        #endif
    }
}
