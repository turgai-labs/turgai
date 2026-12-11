import ComposableArchitecture
import Foundation
import SwiftUI
import Testing
import TurgaiDesign
import TurgaiModels

@testable import TurgaiClient

/// Where things are on a screen of spaces, as the app's state says: which side is on top where the
/// two don't fit side by side, and what's open over them.
@MainActor
struct SpacesScreenTests {
    private let space = SpaceID(rawValue: "family")
    private let dinner = ConversationID(rawValue: "dinner")

    private func store(_ state: Workspace.State = Workspace.State()) -> TestStoreOf<Workspace> {
        let store = TestStore(initialState: state) {
            Workspace()
        } withDependencies: {
            // A page opened, or what's remembered, shows nothing yet; a conversation opened, no
            // one in it.
            $0.chat.events = { AsyncStream { _ in } }
            $0.chat.request = { _ in .ok }
            $0.chat.send = { _ in }
            $0.server.people = { _ in [] }
            $0.server.participants = { _, _ in [] }
        }
        // The app's features answer the actions passed on to them; only where things are is
        // checked here.
        store.exhaustivity = .off(showSkippedAssertions: false)
        return store
    }

    /// A page opens over the spaces, which stay where they are; closed, it's gone.
    @Test
    func aPageOpensOverTheSpaces() async {
        let store = store()
        let page = PageAddress(space: space, page: MadeObjectID(rawValue: "menu"))
        await store.send(.pages(.opened(page))) { $0.pages.open = PageFeature.State(address: page) }
        await store.send(.pages(.open(.dismiss))) { $0.pages.open = nil }
        #expect(store.state.compactColumn == .sidebar)
    }

    /// A page whose object was removed closes; the spaces stay as they are.
    @Test
    func aRemovedPageCloses() async {
        let store = store()
        let page = PageAddress(space: space, page: MadeObjectID(rawValue: "menu"))
        await store.send(.pages(.opened(page))) { $0.pages.open = PageFeature.State(address: page) }
        await store.send(.pages(.open(.presented(.removed)))) { $0.pages.open = nil }
        #expect(store.state.compactColumn == .sidebar)
    }

    /// The account's sheet follows what's remembered while it's up.
    @Test
    func theAccountFollowsTheirMemoryWhileItsUp() async {
        let store = store()
        await store.send(.view(.accountOpened)) { $0.account = .open }
        await store.receive(\.profile.shown)
        await store.send(.view(.accountClosed)) { $0.account = .closed }
        await store.receive(\.profile.hidden)
    }

    /// A conversation tapped is opened by the sidebar, and comes over the spaces, its field with
    /// the keyboard.
    @Test
    func aConversationComesOverTheSpaces() async {
        var state = Workspace.State()
        state.spaces.lists.spaces = [
            SpaceSummary(
                id: space, name: "Family",
                permissions: SpacePermissions(
                    people: .see, bots: .use, requests: nil, tasks: nil, integrations: false,
                    deleteConversations: false, configureSpace: false),
                status: .active)
        ]
        state.spaces.lists.conversations = [SpacesFeature.Row(id: dinner, title: "Dinner", spaceID: space, people: 1)]
        let store = store(state)
        await store.send(.view(.conversationTapped(dinner)))
        await store.receive(\.spaces.open)
        // It's a conversation of its own before it's on top: nothing of the one before is shown.
        await store.receive(\.spaces.delegate.open)
        #expect(store.state.chat?.id == dinner)
        await store.receive(\.spaces.delegate.chosen) { $0.compactColumn = .detail }
        await store.receive(\.chat.broughtUp) { $0.chat?.mode = .writing(.column) }
        await store.skipInFlightEffects()
    }

    /// Another space shown: its spaces' side first.
    @Test
    func switchingSpacesGoesBackToTheSpaces() async {
        var state = Workspace.State()
        state.compactColumn = .detail
        // A conversation open, written in: put away as the spaces come back.
        state.chat = ChatFeature.State(open: .told(dinner), mode: .writing(.column))
        let store = store(state)
        await store.send(.spaces(.view(.spaceSwitched(SpaceID(rawValue: "work")))))
        await store.receive(\.spaces.delegate.switchedSpace) { $0.compactColumn = .sidebar }
        await store.receive(\.chat.putAway)
    }
}

/// Every space, as its list sets them out: only the first section listed leads; an empty one isn't
/// listed, so the next leads in its place.
@MainActor
struct SpaceSectionsTests {
    private func space(_ name: String, _ status: SpaceSummary.Status) -> SpaceSummary {
        SpaceSummary(
            id: SpaceID(rawValue: name), name: name,
            permissions: SpacePermissions(
                people: .see, bots: .use, requests: nil, tasks: nil, integrations: false, deleteConversations: false,
                configureSpace: false),
            status: status)
    }

    @Test
    func theSpacesAreListedInUseThenArchived() {
        var state = SpacesFeature.State()
        state.lists.spaces = [space("Family", .active), space("Trip", .archived)]
        #expect(state.spaceSections.map(\.status) == [.active, .archived])
        #expect(state.spaceSections(matching: "trip").map(\.status) == [.archived])
    }

    /// The conversations' list says how far it's loaded: loading, failed, empty with no space or none
    /// in the shown one, or loaded.
    @Test
    func theConversationListSaysHowFarItsLoaded() {
        var state = SpacesFeature.State()
        #expect(state.conversationList == .loading)
        state.lists = .failed(.unreadable("a reply"))
        #expect(state.conversationList == .failed(.unreadable("a reply")))
        state.lists = .loaded(SpacesFeature.Lists(spaces: [], conversations: []))
        #expect(state.conversationList == .empty)
        let family = space("Family", .active)
        state.lists = .loaded(SpacesFeature.Lists(spaces: [family], conversations: []))
        state.shownSpaceID = family.id
        #expect(state.conversationList == .empty)
        state.lists.conversations = [SpacesFeature.Row(id: ConversationID(rawValue: "c"), spaceID: family.id, people: 1)]
        #expect(state.conversationList.loaded?.entries.map(\.id) == [ConversationID(rawValue: "c")])
    }

    /// The pages say how far they're loaded: empty with no space, loading, failed, or empty with none.
    @Test
    func thePagesSayHowFarTheyreLoaded() {
        var state = PagesFeature.State()
        #expect(state.loadingState == .empty)
        state.space = SpaceID(rawValue: "family")
        #expect(state.loadingState == .loading)
        state.listing = .failed(.unreadable("a reply"))
        #expect(state.loadingState == .failed(.unreadable("a reply")))
        state.listing = .loaded([])
        #expect(state.loadingState == .empty)
    }
}
