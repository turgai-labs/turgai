import ComposableArchitecture
import Mosaic
import MosaicSwiftUI
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// A page's content, as its widget says, pressed where it can be, with why the last press wasn't
/// taken when it wasn't: or that it's loading, can't show anything now, or can't be had.
package struct PageContentView: View {
    package let content: LoadingState<PageFeature.State.Content>
    package let pressRefused: String?
    package let act: @MainActor (PiecePath, PieceEvent) -> Void

    package init(
        content: LoadingState<PageFeature.State.Content>, pressRefused: String?,
        act: @escaping @MainActor (PiecePath, PieceEvent) -> Void
    ) {
        self.content = content
        self.pressRefused = pressRefused
        self.act = act
    }

    package var body: some View {
        switch content {
        case .loading:
            LoadingScreen()
        case .failed(let failure):
            ErrorScreen("This page can't be opened", why: failure.words)
        case .empty:
            EmptyScreen("This page shows nothing")
        case .loaded(.notShown(let reason)):
            ErrorScreen("This page can't be shown", why: reason)
        case .loaded(.removed):
            EmptyScreen("This page was removed")
        case .loaded(.shown(let shown)):
            VStack(alignment: .leading, spacing: 0) {
                if let pressRefused { ProblemLine(pressRefused) }
                // The page on the screen's margins, with air at its foot.
                ScreenColumn { WidgetView(shown.widget, act: act) }
            }
            .animation(.smooth, value: shown)
        }
    }
}

/// Where a page opens, as its app has it: over the pages, as theirs; or elsewhere, as the app opens
/// it, in a window of its own.
package enum PageOpening {
    case overThePages
    case elsewhere((PageAddress) -> Void)
}

/// The shown space's pages, as widgets, row by row: a medium one the row's whole width, small ones
/// two to a row; each opening where `opening` says; each what its page zooms out of, in `zoom`, where
/// it opens zooming. Nothing while there are none.
package struct PagesGrid: View {
    let store: StoreOf<PagesFeature>
    let opening: PageOpening
    let zoom: Namespace.ID

    package init(store: StoreOf<PagesFeature>, zoom: Namespace.ID, opening: PageOpening) {
        self.store = store
        self.zoom = zoom
        self.opening = opening
    }

    package var body: some View {
        switch store.loadingState {
        case .loading:
            PagesLoading()
        case .failed(let failure):
            PagesFailed(why: failure.words)
        case .empty:
            // A space with no pages shows none.
            EmptyView()
        case .loaded(let tiles):
            PagesGridTiles(
                tiles: tiles.map { PagesGridTiles.Placed(tile: $0, address: store.state.address(of: $0.page)) },
                zoom: zoom, open: open, moved: moved)
        }
    }

    /// The tiles dragged, in front of a tile or to the end.
    private func moved(_ difference: ReorderDifference<MadeObjectID, ReorderableSingleCollectionIdentifier>) {
        switch difference.destination.position {
        case .before(let page): store.send(.moved(difference.sources, before: page))
        case .end: store.send(.moved(difference.sources, before: nil))
        }
    }

    /// The page at `address` opened, where it opens.
    private func open(_ address: PageAddress) {
        switch opening {
        case .overThePages: store.send(.opened(address))
        case .elsewhere(let open): open(address)
        }
    }

}

/// The pages' header, in the space's column: their title, while there's something to head.
package struct PagesGridHeader: View {
    let store: StoreOf<PagesFeature>

    package init(store: StoreOf<PagesFeature>) {
        self.store = store
    }

    package var body: some View {
        switch store.loadingState {
        case .empty: EmptyView()
        case .loading, .failed, .loaded: SectionTitle("Pages")
        }
    }
}

/// The pages while they're read.
private struct PagesLoading: View {
    /// Tiles standing in for the pages to come: drawn as grey shapes, as the system redacts a
    /// placeholder.
    private static let placeholders = ["Weather", "Shopping"]

    var body: some View {
        WidgetGrid {
            ForEach(Self.placeholders, id: \.self) { title in
                Widget(title, size: .small, tone: .surface) { Text(verbatim: title) }.inGrid(.small)
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading pages")
    }
}

/// The pages that can't be read, and why.
private struct PagesFailed: View {
    let why: String

    var body: some View {
        ProblemLine("The space's pages can't be read: \(why)")
    }
}

/// The pages' tiles on the grid, each a widget in its cells, dragged into the order the person wants.
private struct PagesGridTiles: View {
    /// A tile, and where its page is.
    struct Placed: Equatable, Identifiable {
        let tile: Tile
        let address: PageAddress?

        var id: MadeObjectID { tile.id }
    }

    let tiles: [Placed]
    let zoom: Namespace.ID
    let open: (PageAddress) -> Void
    let moved: (ReorderDifference<MadeObjectID, ReorderableSingleCollectionIdentifier>) -> Void

    var body: some View {
        WidgetGrid {
            ForEach(tiles) { placed in
                PageTile(tile: placed.tile, address: placed.address, zoom: zoom, open: open)
                    .inGrid(placed.tile.size)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            .reorderable()
        }
        // Dragged into the order the person wants, the same on each of their devices.
        .reorderContainer(for: Placed.self, move: moved)
        // Pages come, go and move into place, as they're listed.
        .animation(.smooth(duration: 0.25), value: tiles)
    }
}

/// One page's widget, its name under it: pressed, it opens.
private struct PageTile: View {
    let tile: Tile
    let address: PageAddress?
    let zoom: Namespace.ID
    let open: (PageAddress) -> Void

    var body: some View {
        Button {
            if let address { open(address) }
        } label: {
            Widget(tile.page.title, size: tile.size, tone: .surface) { TileContent(tile: tile) }
        }
        .buttonStyle(TilePress())
        // What its page zooms out of: the tile, by its page.
        .matchedTransitionSource(id: tile.id, in: zoom)
        // One that can't be reached now shows, dimmed, and doesn't open.
        .opacity(tile.page.available ? 1 : 0.45)
        .disabled(!tile.page.available)
        .accessibilityLabel(tile.page.title)
    }
}

/// A tile, pressed: it gives a little under the finger.
private struct TilePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

/// What a tile shows under its head, only to see: its page's preview, at its widget's size, what
/// doesn't fit cut off; or, for a page that gives none, what the page is.
private struct TileContent: View {
    let tile: Tile

    var body: some View {
        Group {
            switch tile.preview {
            case .small(let widget), .medium(let widget): Drawn(widget: widget)
            case nil: Plain(summary: tile.page.summary)
            }
        }
        .transition(.blurReplace)
        // What it shows changes smoothly: words cross-fade, and what moves, moves.
        .contentTransition(.opacity)
        .animation(.smooth, value: tile.preview)
    }
}

extension Tile {
    /// Its widget's size: a medium preview's, the grid's width; a small one's, or none, two cells.
    var size: WidgetSize {
        switch preview {
        case .medium: .medium
        case .small, nil: .small
        }
    }
}

/// `widget`, laid out in what it's offered.
private struct Drawn: View {
    let widget: Mosaic.Widget

    var body: some View {
        WidgetView(widget) { _, _ in }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
    }
}

/// A page that gives no preview: what it is, when it says, or that it's a page.
private struct Plain: View {
    let summary: String?

    var body: some View {
        if let summary {
            Text(verbatim: summary)
                .font(.support)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            Image(systemName: "doc.text")
                .font(.heading)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// `content`, with the page opened from its tiles over it, as a sheet zooming out of its tile, where
/// its app opens pages so: around the lazy rows it's opened from, so it's always there to open.
package struct PagesSheet<Content: View>: View {
    @Bindable package var store: StoreOf<PagesFeature>
    /// Where its tile is.
    let zoom: Namespace.ID
    let content: Content

    package init(store: StoreOf<PagesFeature>, zoom: Namespace.ID, @ViewBuilder content: () -> Content) {
        self.store = store
        self.zoom = zoom
        self.content = content()
    }

    package var body: some View {
        content.sheet(item: $store.scope(\.open, action: \.open)) { (page: StoreOf<PageFeature>) in
            SheetAskingRequests { PageSheet(store: page, namespace: zoom) }
        }
    }
}

/// The page opened, as a sheet zooming out of its tile: its name in the bar, with ✕.
@ViewAction(for: PageFeature.self)
package struct PageSheet: View {
    package let store: StoreOf<PageFeature>
    /// Where its tile is.
    let namespace: Namespace.ID

    package init(store: StoreOf<PageFeature>, namespace: Namespace.ID) {
        self.store = store
        self.namespace = namespace
    }

    package var body: some View {
        NavigationStack {
            PageContentView(content: store.content, pressRefused: store.pressRefused) { send(.acted($0, $1)) }
                .navigationTitle(store.address.page.rawValue)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { send(.closeTapped) }
                    }
                }
        }
        .zooming(from: store.address.page, in: namespace)
    }
}
