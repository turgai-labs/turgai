import ComposableArchitecture
import Foundation
import Mosaic
import OSLog
import TurgaiModels

/// What the pages list does that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "pages")

/// The pages of the space the sidebar shows, live, as the server tells them: listed again whenever
/// its objects change, and each one's tile drawn again whenever that page changes.
@Reducer
package struct PagesFeature {
    package init() {}

    @ObservableState
    package struct State: Equatable {
        package var space: SpaceID?
        package var listing: LoadingState<IdentifiedArrayOf<PageListing>> = .loading

        /// The pages listed so far: none while they're read, or when they can't be.
        package var listed: IdentifiedArrayOf<PageListing> { listing.loaded ?? [] }
        /// What each page shows now, as it was last told: for its tile.
        package var shown: [MadeObjectID: PageShown] = [:]
        /// The pages whose changes are followed: those listed.
        package var followed: Set<MadeObjectID> = []
        /// How the person arranges what they see, the same on each of their devices.
        @Shared(.preferences) package var preferences
        /// The page open over them, where the app opens pages over them: none while none is.
        @Presents package var open: PageFeature.State?

        /// The pages in the order the person put them: none until they do.
        package var order: [MadeObjectID] { space.flatMap { preferences.pageOrder?[$0] } ?? [] }

        /// Where a page's window opens: its space, and the page.
        /// How far the shown space's pages are loaded, as their tiles: empty with no space shown,
        /// or none in it.
        package var loadingState: LoadingState<[Tile]> {
            guard space != nil else { return .empty }
            switch listing {
            case .loading: return .loading
            case .failed(let failure): return .failed(failure)
            case .empty: return .empty
            case .loaded: return tiles.isEmpty ? .empty : .loaded(tiles)
            }
        }

        package func address(of page: PageListing) -> PageAddress? {
            space.map { PageAddress(space: $0, page: page.id) }
        }

        /// What `page`'s tile draws: its own preview, as it was last told, or as listed until it's
        /// told; none when it gives none.
        package func preview(of page: PageListing) -> PagePreview? {
            shown[page.id].map(\.preview) ?? page.preview
        }

        /// The tiles, in the order the person put them, the pages they haven't placed after, as
        /// they're listed: the board places them.
        package var tiles: [Tile] {
            let placed = order.compactMap { listed[id: $0] }
            let rest = listed.filter { !order.contains($0.id) }
            return (placed + rest).map { Tile(page: $0, preview: preview(of: $0)) }
        }
    }

    package enum Action {
        /// The sidebar shows another space: its pages are listed instead; none while it shows none.
        case spaceChanged(SpaceID?)
        case listed([PageListing])
        /// They can't be listed, and why.
        case failed(ScreenFailure)
        /// What one of them shows now, for its tile.
        case shown(MadeObjectID, PageShown)
        /// The person moved `pages` in front of `before`, or to the end.
        case moved([MadeObjectID], before: MadeObjectID?)
        /// The page at `address` opened from its tile, over them.
        case opened(PageAddress)
        case open(PresentationAction<PageFeature.Action>)
    }

    @Dependency(\.webSocketClient) package var webSocketClient

    fileprivate enum CancelID { case live }

    package var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .spaceChanged(let space):
                guard space != state.space else { return .none }
                let left = state.space.map { old in state.followed.map { PageAddress(space: old, page: $0) } } ?? []
                state.space = space
                state.open = nil
                state.listing = .loading
                state.shown = [:]
                state.followed = []
                return .merge(leave(left), follow(space))

            case .listed(let listed):
                state.listing = .loaded(IdentifiedArray(uniqueElements: listed))
                let ids = Set(listed.map(\.id))
                state.shown = state.shown.filter { ids.contains($0.key) }
                guard let space = state.space else { return .none }
                let joined = ids.subtracting(state.followed).map { PageAddress(space: space, page: $0) }
                let left = state.followed.subtracting(ids).map { PageAddress(space: space, page: $0) }
                state.followed = ids
                return .merge(join(joined), leave(left))

            case .failed(let failure):
                state.listing = .failed(failure)
                return .none

            case .shown(let page, let shown):
                guard state.followed.contains(page) else { return .none }
                state.shown[page] = shown
                return .none

            case .moved(let pages, let before):
                guard let space = state.space else { return .none }
                var order = state.tiles.map(\.id).filter { !pages.contains($0) }
                order.insert(contentsOf: pages, at: before.flatMap { order.firstIndex(of: $0) } ?? order.endIndex)
                state.$preferences.withLock { $0.pageOrder = ($0.pageOrder ?? [:]).merging([space: order]) { $1 } }
                return .none

            case .opened(let address):
                // The page that's open already stays as it is.
                guard state.open?.address != address else { return .none }
                state.open = PageFeature.State(address: address)
                return .send(.open(.presented(.view(.follow))))

            // The open page's object was removed: it closes.
            case .open(.presented(.removed)):
                state.open = nil
                return .none

            case .open:
                return .none
            }
        }
        .ifLet(\.$open, action: \.open) { PageFeature() }
    }

    /// `space`'s pages followed: as the server tells them now, and again each time its objects
    /// change, with what each followed page shows each time that changes, until another space is
    /// shown.
    private func follow(_ space: SpaceID?) -> Effect<Action> {
        guard let space else { return .cancel(id: CancelID.live) }
        return .run { send in
            do throws(ScreenFailure) {
                try await webSocketClient.following(.pages(space: space)) { heard in
                    for await event in heard {
                        switch event.payload {
                        case .pages(space, let listed): await send(.listed(listed))
                        case .page(space, let page, let shown): await send(.shown(page, shown))
                        default: break
                        }
                    }
                }
            } catch {
                await send(.failed(error))
            }
        }
        .cancellable(id: CancelID.live, cancelInFlight: true)
    }

    /// These pages followed: what each shows now, as its join answers, then each change, each as
    /// `shown`.
    private func join(_ pages: [PageAddress]) -> Effect<Action> {
        pages.isEmpty
            ? .none
            : .run { send in
                // A tile whose page isn't joined shows what the list says of it.
                for page in pages {
                    do {
                        if case .page(_, let id, let shown)? = try await webSocketClient.join(
                            .page(space: page.space, page: page.page))?.payload
                        {
                            await send(.shown(id, shown))
                        }
                    } catch {
                        log.info("A tile's page not joined: \(error, privacy: .public)")
                    }
                }
            }
    }

    /// These pages' changes no longer told.
    private func leave(_ pages: [PageAddress]) -> Effect<Action> {
        pages.isEmpty
            ? .none
            : .run { _ in
                for page in pages {
                    do {
                        try await webSocketClient.perform(.leave(.page(space: page.space, page: page.page)))
                    } catch {
                        log.info("A tile's page not left: \(error, privacy: .public)")
                    }
                }
            }
    }
}

/// One page's tile: the page, and its preview, when it gives one.
package struct Tile: Equatable, Identifiable {
    package let page: PageListing
    package let preview: PagePreview?

    package var id: MadeObjectID { page.id }
}
