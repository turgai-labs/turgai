import ComposableArchitecture
import Foundation
import Mosaic
import Testing
import TurgaiModels

@testable import TurgaiClient

/// A page opened from the pages, over them, until it's closed, its object removed, a conversation
/// opened, or another space shown.
@MainActor
struct OpenPageTests {
    private let family = SpaceID(rawValue: "family")
    private let permissions = SpacePermissions(
        people: .see, bots: .use, requests: nil, tasks: nil, integrations: false, deleteConversations: false,
        configureSpace: false)
    private var menu: PageAddress { PageAddress(space: family, page: MadeObjectID(rawValue: "menu")) }
    private var dinner: Conversation {
        Conversation(
            id: ConversationID(rawValue: "dinner"), botID: BotID(rawValue: "conversation"), title: "Dinner",
            spaceID: family, people: 1)
    }

    private func store(open page: PageAddress? = nil) -> TestStoreOf<Workspace> {
        var state = Workspace.State()
        state.spaces.lists.spaces = [
            SpaceSummary(id: family, name: "Family", permissions: permissions, status: .active)
        ]
        state.spaces.lists.conversations = [SpacesFeature.Row(dinner)]
        state.pages.open = page.map { PageFeature.State(address: $0) }
        let store = TestStore(initialState: state) {
            Workspace()
        } withDependencies: {
            // What the chat says to open a conversation goes nowhere here, and a page opened shows
            // nothing yet.
            $0.chat.send = { _ in }
            $0.chat.events = { AsyncStream { _ in } }
            $0.chat.request = { _ in .ok }
            // Who's in a conversation opened, and in its space: no one.
            $0.server.participants = { _, _ in [] }
            $0.server.people = { _ in [] }
        }
        // The spaces and the chat answer what's passed on to them; only what's open is checked.
        store.exhaustivity = .off(showSkippedAssertions: false)
        return store
    }

    /// A page opens over the pages.
    @Test
    func aPageOpensOverThePages() async {
        let store = TestStore(initialState: PagesFeature.State()) {
            PagesFeature()
        } withDependencies: {
            $0.chat.request = { _ in .ok }
            $0.chat.events = { AsyncStream { _ in } }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.opened(menu)) { $0.open = PageFeature.State(address: menu) }
    }

    /// A page opened is followed until it's closed, whatever draws it: opened, its page is joined
    /// and what it shows now is shown; opened again, nothing more is joined; closed, it's left.
    @Test
    func anOpenPageIsFollowedUntilItsClosed() async throws {
        let asked = LockIsolated<[LiveRequest]>([])
        let menu = menu
        let shown = PageShown(widget: .text(try Text("title", "Menu")), version: 1)
        let store = TestStore(initialState: PagesFeature.State()) {
            PagesFeature()
        } withDependencies: {
            $0.chat.events = { AsyncStream { _ in } }
            $0.chat.request = { ask in
                asked.withValue { $0.append(ask) }
                guard case .join = ask else { return .ok }
                return .joined(LiveEvent(payload: .page(space: menu.space, page: menu.page, shown: shown)))
            }
        }

        await store.send(.opened(menu)) { $0.open = PageFeature.State(address: menu) }
        await store.receive(\.open.presented.view.follow)
        await store.receive(\.open.presented.shown) { $0.open?.content = .loaded(.shown(shown)) }
        await store.send(.opened(menu))
        await store.send(.open(.dismiss)) { $0.open = nil }
        await store.finish()
        let page = LiveTopic.page(space: menu.space, page: menu.page)
        #expect(asked.value == [.join(page), .leave(page)])
    }

    /// The open page closes when its object was removed.
    @Test
    func aRemovedPageCloses() async {
        var state = PagesFeature.State()
        state.open = PageFeature.State(address: menu)
        let store = TestStore(initialState: state) { PagesFeature() }
        await store.send(.open(.presented(.removed))) { $0.open = nil }
    }

    /// The page that's open, opened again, stays as it is: what it shows isn't thrown away.
    @Test
    func theOpenPageOpenedAgainStaysAsItIs() async {
        var state = PagesFeature.State()
        var open = PageFeature.State(address: menu)
        open.content = .loaded(.notShown("broken"))
        state.open = open
        let store = TestStore(initialState: state) { PagesFeature() }
        await store.send(.opened(menu))
    }

    /// A conversation opened closes the page that was open.
    @Test
    func aConversationOpenedClosesThePage() async {
        let store = store(open: menu)
        let space = SpaceSummary(id: family, name: "Family", permissions: permissions, status: .active)
        await store.send(.spaces(.delegate(.open(dinner.id, in: space)))) {
            $0.chat = ChatFeature.State(id: dinner.id, in: space)
        }
        await store.receive(\.pages.open.dismiss) { $0.pages.open = nil }
        await store.receive(\.chat.start)
    }

    /// Another space shown: its conversation is open, not the last one's page.
    @Test
    func anotherSpaceClosesThePage() async {
        let store = store(open: menu)
        let work = SpaceSummary(
            id: SpaceID(rawValue: "work"), name: "Work", permissions: permissions, status: .active)
        await store.send(.spaces(.delegate(.spaceChanged(work))))
        await store.receive(\.pages.open.dismiss) { $0.pages.open = nil }
    }
}
