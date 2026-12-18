import ComposableArchitecture
import Foundation
import Mosaic
import Testing
import TurgaiDesign
import TurgaiModels

@testable import MacApp
@testable import TurgaiClient

@MainActor
struct PageFeatureTests {
    private let address = PageAddress(space: SpaceID(rawValue: "family"), page: MadeObjectID(rawValue: "menu"))

    private func shown(_ count: Int, version: Int) throws -> PageShown {
        PageShown(
            widget: .stack(
                try Stack(
                    "page", .vertical(),
                    [.text(try Text("count", "\(count) ordered")), .button(try Button("order", "Order"))])),
            version: version)
    }

    /// The page shows what the server tells it shows, having joined its topic, and again each
    /// time it tells it; a press goes with the layout it was pressed on; one that can't be shown
    /// says why; closed, it leaves the topic.
    @Test
    func aPageIsShownPressedAndFollowed() async throws {
        let (events, heard) = AsyncStream.makeStream(of: LiveEvent.self)
        let asked = LockIsolated<[LiveRequest]>([])
        let first = try shown(0, version: 7)
        let second = try shown(1, version: 8)
        let store = TestStore(initialState: PageFeature.State(address: address)) {
            PageFeature()
        } withDependencies: {
            $0.webSocketClient.events = { events }
            $0.webSocketClient.request = { ask in
                asked.withValue { $0.append(ask) }
                return .ok
            }
        }

        let task = await store.send(.view(.follow))
        heard.yield(LiveEvent(payload: .page(space: address.space, page: address.page, shown: first)))
        await store.receive(\.shown) { $0.content = .loaded(.shown(first)) }
        let order = try #require(PiecePath("page/order"))
        await store.send(.view(.acted(order, .pressed)))
        heard.yield(LiveEvent(payload: .page(space: address.space, page: address.page, shown: second)))
        await store.receive(\.shown) { $0.content = .loaded(.shown(second)) }
        // Another page's isn't taken.
        heard.yield(
            LiveEvent(payload: .page(space: address.space, page: MadeObjectID(rawValue: "other"), shown: first)))
        heard.yield(LiveEvent(payload: .pageFailed(space: address.space, page: address.page, reason: "broken")))
        await store.receive(\.notShown) { $0.content = .loaded(.notShown("broken")) }
        heard.finish()
        await task.finish()
        #expect(
            asked.value == [
                .join(.page(space: address.space, page: address.page)),
                .actOnPage(space: address.space, page: address.page, path: order, version: 7, event: .pressed),
                .leave(.page(space: address.space, page: address.page)),
            ])
    }

    /// A page whose object was removed closes: told so, or answered so as it joins, it's removed and
    /// followed no more.
    @Test
    func aRemovedPageCloses() async throws {
        let (events, heard) = AsyncStream.makeStream(of: LiveEvent.self)
        let asked = LockIsolated<[LiveRequest]>([])
        let first = try shown(0, version: 7)
        let store = TestStore(initialState: PageFeature.State(address: address)) {
            PageFeature()
        } withDependencies: {
            $0.webSocketClient.events = { events }
            $0.webSocketClient.request = { ask in
                asked.withValue { $0.append(ask) }
                return .ok
            }
        }

        await store.send(.view(.follow))
        heard.yield(LiveEvent(payload: .page(space: address.space, page: address.page, shown: first)))
        await store.receive(\.shown) { $0.content = .loaded(.shown(first)) }
        heard.yield(LiveEvent(payload: .pageRemoved(space: address.space, page: address.page)))
        await store.receive(\.removed) { $0.content = .loaded(.removed) }
        await store.finish()
        #expect(
            asked.value == [
                .join(.page(space: address.space, page: address.page)),
                .leave(.page(space: address.space, page: address.page)),
            ])

        let address = address
        let joining = TestStore(initialState: PageFeature.State(address: address)) {
            PageFeature()
        } withDependencies: {
            $0.webSocketClient.events = { .never }
            $0.webSocketClient.request = { ask in
                guard case .join = ask else { return .ok }
                return .joined(LiveEvent(payload: .pageRemoved(space: address.space, page: address.page)))
            }
        }
        await joining.send(.view(.follow))
        await joining.receive(\.removed) { $0.content = .loaded(.removed) }
        await joining.finish()
    }

    /// The page shows what its join answers it shows now, as the chat shows the history its open
    /// answers: nothing has to be told after it.
    @Test
    func aPageShowsWhatItsJoinAnswers() async throws {
        let first = try shown(0, version: 7)
        let address = address
        let store = TestStore(initialState: PageFeature.State(address: address)) {
            PageFeature()
        } withDependencies: {
            $0.webSocketClient.events = { .never }
            $0.webSocketClient.request = { ask in
                guard case .join = ask else { return .ok }
                return .joined(LiveEvent(payload: .page(space: address.space, page: address.page, shown: first)))
            }
        }

        let task = await store.send(.view(.follow))
        await store.receive(\.shown) { $0.content = .loaded(.shown(first)) }
        await task.cancel()
    }

    /// Tiles go in the order their pages are listed; a medium preview's takes the board's width,
    /// a small one's, or a page's with none, two cells.
    @Test
    func tilesGoInTheirPagesOrder() throws {
        let widget = Mosaic.Widget.text(try Text("degrees", "7°"))
        func page(_ name: String, _ preview: PagePreview?) -> PageListing {
            PageListing(id: MadeObjectID(rawValue: name), title: name, summary: nil, preview: preview)
        }
        let pages = [
            page("clock", .small(widget)), page("weather", .medium(widget)), page("menu", nil),
            page("timer", .small(widget)), page("notes", .small(widget)),
        ]
        var state = PagesFeature.State(space: address.space)
        state.listing = .loaded(IdentifiedArray(uniqueElements: pages))
        #expect(state.tiles == pages.map { Tile(page: $0, preview: $0.preview) })
    }

    /// A page moved goes in front of the one it's dropped on, and the space's pages go in that order
    /// from then on, the same on each of the person's devices: what's kept is only that space's
    /// order, as they put it.
    @Test
    func aMovedPageGoesWhereItsDropped() async throws {
        func page(_ name: String) -> PageListing {
            PageListing(id: MadeObjectID(rawValue: name), title: name, summary: nil)
        }
        let (clock, menu, notes) = (page("clock"), page("menu"), page("notes"))
        let (asks, asking) = AsyncStream.makeStream(of: LiveRequest.self)
        let answering: @Sendable (inout DependencyValues) -> Void = {
            $0.webSocketClient.request = { ask in
                asking.yield(ask)
                return .ok
            }
        }
        let state = withDependencies(answering) {
            var state = PagesFeature.State(space: address.space)
            state.listing = .loaded(IdentifiedArray(uniqueElements: [clock, menu, notes]))
            return state
        }
        let store = TestStore(initialState: state, reducer: { PagesFeature() }, withDependencies: answering)

        await store.send(.moved([notes.id], before: clock.id)) {
            $0.$preferences.withLock { $0.pageOrder = [address.space: [notes.id, clock.id, menu.id]] }
        }
        #expect(store.state.tiles.map(\.id) == [notes.id, clock.id, menu.id])
        var asked = asks.makeAsyncIterator()
        #expect(
            await asked.next()
                == .setPreferences(Preferences(pageOrder: [address.space: [notes.id, clock.id, menu.id]])))
    }

    /// On a board 288 points wide, cells 63: two smalls share a row; a small before a medium keeps
    /// its half; every other size takes the row; rows 12 apart.
    @Test
    func theBoardPlacesWidgetsInTheirCells() {
        let cells = WidgetCells(width: 288)
        let sizes: [WidgetSize] = [.small, .medium, .small, .small, .small, .slim]
        let places = WidgetGrid.places(of: sizes.map(cells.frame(of:)), width: 288)
        #expect(
            places == [
                CGRect(x: 0, y: 0, width: 138, height: 138), CGRect(x: 0, y: 150, width: 288, height: 138),
                CGRect(x: 0, y: 300, width: 138, height: 138), CGRect(x: 150, y: 300, width: 138, height: 138),
                CGRect(x: 0, y: 450, width: 138, height: 138), CGRect(x: 0, y: 600, width: 288, height: 63),
            ])
    }

    /// The pages list follows each page it lists: its tile draws the preview it gives now, as the
    /// server tells it; none while it gives none.
    @Test
    func eachTileIsDrawnAgainWhenItsPageChanges() async throws {
        let (events, heard) = AsyncStream.makeStream(of: LiveEvent.self)
        let asked = LockIsolated<[LiveRequest]>([])
        let first = try shown(0, version: 7)
        let small = Mosaic.Widget.text(try Text("small", "Small"))
        let second = PageShown(widget: first.widget, version: 8, preview: .small(small))
        let menu = PageListing(id: address.page, title: "Menu", summary: nil)
        let store = TestStore(initialState: PagesFeature.State()) {
            PagesFeature()
        } withDependencies: {
            $0.webSocketClient.events = { events }
            $0.webSocketClient.request = { ask in
                asked.withValue { $0.append(ask) }
                return .ok
            }
        }

        let task = await store.send(.spaceChanged(address.space)) { $0.space = self.address.space }
        heard.yield(LiveEvent(payload: .pages(space: address.space, pages: [menu])))
        await store.receive(\.listed) {
            $0.listing = .loaded([menu])
            $0.followed = [menu.id]
        }
        heard.yield(LiveEvent(payload: .page(space: address.space, page: address.page, shown: first)))
        await store.receive(\.shown) { $0.shown[menu.id] = first }
        #expect(store.state.preview(of: menu) == nil)
        heard.yield(LiveEvent(payload: .page(space: address.space, page: address.page, shown: second)))
        await store.receive(\.shown) { $0.shown[menu.id] = second }
        #expect(store.state.preview(of: menu) == .small(small))
        heard.finish()
        await task.finish()
        #expect(asked.value.contains(.join(.pages(space: address.space))))
        #expect(asked.value.contains(.join(.page(space: address.space, page: address.page))))
    }
}
