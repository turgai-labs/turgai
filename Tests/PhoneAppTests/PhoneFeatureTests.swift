import ComposableArchitecture
import Foundation
import SwiftUI
import Testing
import TurgaiModels

@testable import PhoneApp
@testable import TurgaiClient

/// Where things are on a phone, as its state says: whether what's open is over the spaces, where
/// the two don't fit side by side. What's open, the app keeps.
@MainActor
struct PhoneFeatureTests {
    private let space = SpaceID(rawValue: "family")
    private let dinner = ConversationID(rawValue: "dinner")

    private func store(_ state: PhoneFeature.State = PhoneFeature.State(app: AppFeature.State(server: nil)))
        -> TestStoreOf<PhoneFeature>
    {
        let store = TestStore(initialState: state) {
            PhoneFeature()
        } withDependencies: {
            // A page opened, or what's remembered, shows nothing yet.
            $0.chat.events = { AsyncStream { _ in } }
            $0.chat.ask = { _ in .ok }
        }
        // The app's own features answer the actions passed on to them; only the phone's part is
        // checked here.
        store.exhaustivity = .off(showSkippedAssertions: false)
        return store
    }

    /// A page comes over the spaces, and the app opens it; back to the spaces, it's closed.
    @Test
    func aPageComesOverTheSpaces() async {
        let store = store()
        let page = PageAddress(space: space, page: MadeObjectID(rawValue: "menu"))
        await store.send(.view(.pageTapped(page))) { $0.compactColumn = .detail }
        await store.receive(\.app.view.pageOpened) { $0.app.openPage = PageFeature.State(address: page) }
        await store.send(.view(.compactColumnChanged(.sidebar))) { $0.compactColumn = .sidebar }
        await store.receive(\.app.pageClosed) { $0.app.openPage = nil }
    }

    /// A page over the spaces whose object was removed closes, and the spaces show again.
    @Test
    func aRemovedPageGoesBackToTheSpaces() async {
        let store = store()
        let page = PageAddress(space: space, page: MadeObjectID(rawValue: "menu"))
        await store.send(.view(.pageTapped(page))) { $0.compactColumn = .detail }
        await store.receive(\.app.view.pageOpened) { $0.app.openPage = PageFeature.State(address: page) }
        await store.send(.app(.openPage(.removed))) {
            $0.compactColumn = .sidebar
            $0.app.openPage = nil
        }
    }

    /// The account's sheet follows what's remembered while it's up.
    @Test
    func theAccountFollowsTheirMemoryWhileItsUp() async {
        let store = store()
        await store.send(.view(.accountShown(true))) { $0.accountShown = true }
        await store.receive(\.app.profile.shown)
        await store.send(.view(.accountShown(false))) { $0.accountShown = false }
        await store.receive(\.app.profile.hidden)
    }

    /// A conversation comes over the spaces, and the sidebar selects it.
    @Test
    func aConversationComesOverTheSpaces() async {
        let store = store()
        await store.send(.view(.conversationTapped(dinner))) { $0.compactColumn = .detail }
        await store.receive(\.app.sidebar.view.selected)
    }

    /// Another space shown: its spaces' side first.
    @Test
    func switchingSpacesGoesBackToTheSpaces() async {
        var state = PhoneFeature.State(app: AppFeature.State(server: nil))
        state.compactColumn = .detail
        let store = store(state)
        await store.send(.app(.sidebar(.view(.spaceSwitched(SpaceID(rawValue: "work")))))) {
            $0.compactColumn = .sidebar
        }
    }

    /// Signed out, the phone's as it was.
    @Test
    func signingOutClosesEverything() async {
        var state = PhoneFeature.State(app: AppFeature.State(server: nil))
        state.compactColumn = .detail
        state.accountShown = true
        let store = store(state)
        await store.send(.app(.profile(.view(.signOutTapped)))) {
            $0.compactColumn = .sidebar
            $0.accountShown = false
        }
    }
}
