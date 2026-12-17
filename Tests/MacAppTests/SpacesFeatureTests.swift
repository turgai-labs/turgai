import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import Testing
import TurgaiModels

@testable import MacApp
@testable import TurgaiClient

private let turgaiSpace = SpaceID(rawValue: "turgai")
private let familySpace = SpaceID(rawValue: "family")
private let workSpace = SpaceID(rawValue: "work")
/// What a member may in a space: see its people and use its bots.
private let memberMay = SpacePermissions(
    people: .see, bots: .use, requests: nil, tasks: nil, integrations: false, deleteConversations: false,
    configureSpace: false)
/// What an admin may in a space: everything.
private let adminMay = SpacePermissions(
    people: .manage, bots: .configure, requests: .runAny, tasks: .manage, integrations: true,
    deleteConversations: true, configureSpace: true)

/// The connection answering the joins of their spaces and conversations with `spaces` and
/// `conversations`, each push kept in `asked`, in order.
private func joins(
    _ spaces: [SpaceSummary], _ conversations: [Conversation],
    people: [SpacePerson] = [SpacePerson(id: "account-ann", name: "ann", groups: [])],
    asked: LockIsolated<[LiveRequest]> = .init([])
) -> @Sendable (LiveRequest) async throws -> LiveResponse {
    { ask in
        asked.withValue { $0.append(ask) }
        switch ask {
        case .join(.spaces): return .joined(LiveEvent(payload: .spaces(spaces)))
        case .join(.conversations): return .joined(LiveEvent(payload: .conversations(conversations)))
        case .join(.people(let space)): return .joined(LiveEvent(payload: .people(space: space, people: people)))
        default: return .ok
        }
    }
}

/// Each test with its own dependencies, the space kept on the device among them.
@MainActor
@Suite(.dependencies)
struct SpacesFeatureTests {
    let turgai = SpaceSummary(
        id: turgaiSpace, name: "Turgai", permissions: memberMay, status: .active)
    let dinner = Conversation(
        id: ConversationID(rawValue: "dinner"), title: "plan dinner",
        spaceID: turgaiSpace, people: 1)
    let trip = Conversation(
        id: ConversationID(rawValue: "trip"), title: "trip",
        spaceID: turgaiSpace, people: 1)

    /// The latest conversation is opened as the window shows.
    @Test
    func theLatestIsOpenedFirst() async {
        let store = TestStore(initialState: SpacesFeature.State()) {
            SpacesFeature()
        } withDependencies: {
            $0.webSocketClient.request = joins([self.turgai], [self.dinner, self.trip])
            $0.webSocketClient.events = { .finished }
        }
        await store.send(.signedIn)
        await store.receive(\.loaded) {
            $0.lists.spaces = [self.turgai]
            $0.lists.conversations = [
                .init(id: self.dinner.id, title: "plan dinner", spaceID: turgaiSpace, people: 1),
                .init(id: self.trip.id, title: "trip", spaceID: turgaiSpace, people: 1),
            ]
            $0.selected = self.dinner.id
            $0.shownSpaceID = turgaiSpace
            $0.$preferences.withLock { $0.lastSpace = turgaiSpace }
        }
        await store.receive(\.delegate, .open(dinner.id, in: self.turgai))
        // The space shown: the window told, as it's told their spaces.
        await store.receive(\.delegate, .shownSpaceChanged(turgaiSpace))
        await store.receive(\.delegate, .spacesChanged([self.turgai]))
        await store.receive(\.peopleCounted) { $0.peopleCounts[turgaiSpace] = 1 }
        await store.finish()
    }

    /// The space shown last on this device is shown again as their spaces are read, while it's
    /// still theirs: its latest conversation, not the latest of all.
    @Test
    func theLastSpaceIsShownAgain() async {
        @Shared(.preferences) var preferences
        $preferences.withLock { $0.lastSpace = familySpace }
        let family = SpaceSummary(id: familySpace, name: "Family", permissions: memberMay, status: .active)
        let supper = Conversation(
            id: ConversationID(rawValue: "supper"), title: "supper",
            spaceID: familySpace, people: 1)
        let store = TestStore(initialState: SpacesFeature.State()) {
            SpacesFeature()
        } withDependencies: {
            $0.webSocketClient.request = joins([self.turgai, family], [self.dinner, supper])
            $0.webSocketClient.events = { .finished }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.signedIn)
        await store.receive(\.loaded)
        #expect(store.state.shownSpaceID == familySpace)
        #expect(store.state.selected == supper.id)
        await store.receive(\.delegate, .open(supper.id, in: family))
        await store.finish()
    }

    /// A join the connection drops doesn't keep the other from being asked, and isn't a failure: both
    /// lists are joined, so both are joined again as the connection's back.
    @Test
    func bothListsAreJoinedThoughOneIsntAnswered() async {
        let asked = LockIsolated<[LiveRequest]>([])
        let store = TestStore(initialState: SpacesFeature.State()) {
            SpacesFeature()
        } withDependencies: {
            $0.webSocketClient.request = { ask in
                asked.withValue { $0.append(ask) }
                throw URLError(.notConnectedToInternet)
            }
            $0.webSocketClient.events = { .finished }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.signedIn)
        await store.finish()
        // Dropped by the connection isn't failed: they stay loading, to be told as it's back.
        #expect(store.state.lists == .loading)
        #expect(asked.value.contains(.join(.spaces)))
        #expect(asked.value.contains(.join(.conversations)))
    }

    /// The rail follows the person's spaces as the connection tells of them: one joined is added
    /// last, one listed differently is as it lists itself now, and one left goes, the first shown
    /// in its place.
    @Test
    func theRailFollowsTheirSpaces() async {
        var state = SpacesFeature.State()
        state.lists.spaces = [turgai]
        state.shownSpaceID = turgaiSpace
        let started = LockIsolated<[SpaceID]>([])
        let store = TestStore(initialState: state) {
            SpacesFeature()
        } withDependencies: {
            $0.httpClient.startConversation = { space in
                started.withValue { $0.append(space) }
                throw URLError(.notConnectedToInternet)
            }
            // The shown space's tasks: none.
            $0.webSocketClient.request = { _ in .ok }
            $0.webSocketClient.events = { .finished }
        }
        let family = SpaceSummary(id: familySpace, name: "Family", permissions: memberMay, status: .active)
        await store.send(.spaceJoined(family)) { $0.lists.spaces = [self.turgai, family] }
        await store.receive(\.delegate, .spacesChanged([turgai, family]))
        await store.send(.view(.spaceSwitched(familySpace))) {
            $0.shownSpaceID = familySpace
            $0.$preferences.withLock { $0.lastSpace = familySpace }
        }
        await store.receive(\.delegate, .switchedSpace)
        await store.receive(\.delegate, .shownSpaceChanged(familySpace))
        // It has no conversation of theirs: one is started in it.
        await store.receive(\.failed) { $0.problem = "Couldn't start a conversation." }
        #expect(started.value == [familySpace])
        let home = SpaceSummary(id: familySpace, name: "Home", permissions: memberMay, status: .archived)
        await store.send(.spaceListed(home)) { $0.lists.spaces = [self.turgai, home] }
        await store.receive(\.delegate, .spacesChanged([turgai, home]))
        await store.send(.spaceLeft(familySpace)) {
            $0.lists.spaces = [self.turgai]
            $0.shownSpaceID = turgaiSpace
            $0.$preferences.withLock { $0.lastSpace = turgaiSpace }
        }
        await store.receive(\.delegate, .shownSpaceChanged(turgaiSpace))
        await store.receive(\.delegate, .spacesChanged([turgai]))
        await store.finish()
    }

    /// With no conversations yet, one is started in the space shown, and opened.
    @Test
    func withNoneOneIsStarted() async {
        let started = LockIsolated<[SpaceID]>([])
        let store = TestStore(initialState: SpacesFeature.State()) {
            SpacesFeature()
        } withDependencies: {
            $0.webSocketClient.request = joins([self.turgai], [])
            $0.webSocketClient.events = { .finished }
            $0.httpClient.startConversation = { space in
                started.withValue { $0.append(space) }
                return self.dinner
            }
        }
        await store.send(.signedIn)
        await store.receive(\.loaded) {
            $0.lists.spaces = [self.turgai]
            $0.shownSpaceID = turgaiSpace
            $0.$preferences.withLock { $0.lastSpace = turgaiSpace }
        }
        await store.receive(\.delegate, .shownSpaceChanged(turgaiSpace))
        await store.receive(\.delegate, .spacesChanged([self.turgai]))
        await store.receive(\.started) {
            $0.lists.conversations = [.init(id: self.dinner.id, title: "plan dinner", spaceID: turgaiSpace, people: 1)]
            $0.selected = self.dinner.id
        }
        // Started for them, it opens where they are: nothing's put on top.
        await store.receive(\.delegate, .open(dinner.id, in: self.turgai))
        // Its people, as it's shown.
        await store.receive(\.peopleCounted) { $0.peopleCounts[turgaiSpace] = 1 }
        await store.finish()
        #expect(started.value == [turgaiSpace])
    }

    /// While the window's shown, what the connection says about their conversations is heard: one
    /// joined comes first, marked; one deleted goes; the lists a new connection tells replace them,
    /// the open one, gone, as if left. The shown space's people are followed while it's shown.
    /// Signed out, it leaves their spaces and conversations, and shows nothing.
    @Test
    func whatTheConnectionSaysIsHeard() async {
        let asked = LockIsolated<[LiveRequest]>([])
        let connection = Saying()
        let store = TestStore(initialState: SpacesFeature.State()) {
            SpacesFeature()
        } withDependencies: {
            $0.webSocketClient.request = joins([self.turgai], [self.dinner], asked: asked)
            $0.webSocketClient.events = connection.events
        }
        await store.send(.signedIn)
        await store.receive(\.loaded) {
            $0.lists.spaces = [self.turgai]
            $0.lists.conversations = [.init(id: self.dinner.id, title: "plan dinner", spaceID: turgaiSpace, people: 1)]
            $0.selected = self.dinner.id
            $0.shownSpaceID = turgaiSpace
            $0.$preferences.withLock { $0.lastSpace = turgaiSpace }
        }
        await store.receive(\.delegate, .open(dinner.id, in: self.turgai))
        await store.receive(\.delegate, .shownSpaceChanged(turgaiSpace))
        await store.receive(\.delegate, .spacesChanged([self.turgai]))
        await store.receive(\.peopleCounted) { $0.peopleCounts[turgaiSpace] = 1 }

        connection.say(.conversationJoined(trip))
        await store.receive(\.conversationJoined) {
            $0.lists.conversations.insert(
                .init(id: self.trip.id, title: "trip", spaceID: turgaiSpace, people: 1, news: .new), at: 0)
        }
        connection.say(.conversationDeleted(conversationID: trip.id))
        await store.receive(\.conversationLeft) { $0.lists.conversations.remove(id: self.trip.id) }

        connection.say(.conversations([trip]))
        await store.receive(\.conversationsRead) {
            $0.lists.conversations = [.init(id: self.trip.id, title: "trip", spaceID: turgaiSpace, people: 1)]
            $0.selected = self.trip.id
        }
        await store.receive(\.delegate, .open(trip.id, in: self.turgai))
        let family = SpaceSummary(id: familySpace, name: "Family", permissions: memberMay, status: .active)
        connection.say(.spaces([family]))
        await store.receive(\.spacesRead) {
            $0.lists.spaces = [family]
            $0.shownSpaceID = familySpace
            $0.$preferences.withLock { $0.lastSpace = familySpace }
        }
        await store.receive(\.delegate, .shownSpaceChanged(familySpace))
        await store.receive(\.delegate, .spacesChanged([family]))
        await store.receive(\.peopleCounted) { $0.peopleCounts[familySpace] = 1 }
        // Signed out: nothing of theirs heard or shown any more.
        await store.send(.signedOut) { $0 = SpacesFeature.State() }
        await store.receive(\.delegate, .shownSpaceChanged(nil))
        await store.receive(\.delegate, .spacesChanged([]))
        await store.finish()
        // The shown space's people followed while it's shown: the next one's joined as it's shown.
        #expect(
            asked.value == [
                .join(.spaces), .join(.conversations), .join(.people(space: turgaiSpace)),
                .join(.people(space: familySpace)), .leave(.people(space: turgaiSpace)), .leave(.spaces),
                .leave(.conversations), .leave(.people(space: familySpace)),
            ])
    }

    /// Something said in another conversation brings it to the top, marked, until it's opened.
    @Test
    func aChangedConversationComesFirstMarked() async {
        var state = SpacesFeature.State()
        state.lists.conversations = [
            .init(id: dinner.id, title: "plan dinner", spaceID: turgaiSpace, people: 1),
            .init(id: trip.id, title: "trip", spaceID: turgaiSpace, people: 1),
        ]
        state.lists.spaces = [turgai]
        state.selected = dinner.id
        state.shownSpaceID = turgaiSpace
        state.peopleCounts = [turgaiSpace: 1]
        let store = TestStore(initialState: state) { SpacesFeature() }

        let changed = Conversation(
            id: trip.id, title: "trip to Rome", spaceID: turgaiSpace, people: 1)
        await store.send(.conversationSaid(changed)) {
            $0.lists.conversations = [
                .init(id: self.trip.id, title: "trip to Rome", spaceID: turgaiSpace, people: 1, news: .new),
                .init(id: self.dinner.id, title: "plan dinner", spaceID: turgaiSpace, people: 1),
            ]
        }
        await store.send(.view(.selected(trip.id))) {
            $0.selected = self.trip.id
            $0.lists.conversations[id: self.trip.id]?.news = .seen
        }
        await store.receive(\.delegate, .open(trip.id, in: self.turgai))
        await store.finish()
    }

    /// Rename… writes a conversation's new title; a blank name does nothing.
    @Test
    func aConversationIsRenamed() async {
        let titled = LockIsolated<[String]>([])
        var state = SpacesFeature.State()
        state.lists.spaces = [turgai]
        state.lists.conversations = [.init(id: dinner.id, title: "plan dinner", spaceID: turgaiSpace, people: 1)]
        let store = TestStore(initialState: state) {
            SpacesFeature()
        } withDependencies: {
            $0.httpClient.titleConversation = { _, _, title in titled.withValue { $0.append(title) } }
        }

        await store.send(.view(.conversationMenuPicked(dinner.id, .rename))) {
            $0.destination = .renaming(
                .init(subject: .conversation(self.dinner.id, in: turgaiSpace), name: "plan dinner"))
        }
        await store.send(.destination(.presented(.renaming(.binding(.set(\.name, " Dinner ")))))) {
            $0.destination = .renaming(.init(subject: .conversation(self.dinner.id, in: turgaiSpace), name: " Dinner "))
        }
        await store.send(.view(.renameConfirmed)) { $0.destination = nil }
        await store.receive(\.renamed) { $0.lists.conversations[id: self.dinner.id]?.title = "Dinner" }
        await store.send(.view(.conversationMenuPicked(dinner.id, .rename))) {
            $0.destination = .renaming(.init(subject: .conversation(self.dinner.id, in: turgaiSpace), name: "Dinner"))
        }
        await store.send(.destination(.presented(.renaming(.binding(.set(\.name, " ")))))) {
            $0.destination = .renaming(.init(subject: .conversation(self.dinner.id, in: turgaiSpace), name: " "))
        }
        await store.send(.view(.renameConfirmed)) { $0.destination = nil }
        #expect(titled.value == ["Dinner"])
    }

    /// + makes a space by its name and then its first bot, its model picked from what the provider
    /// offers, or joins one by an invite's link; either is then shown. A link that isn't one can't
    /// be joined, and one that doesn't work says so, the dialog still open.
    @Test
    func aSpaceIsMadeOrJoined() async {
        // An answer the test lets through when it's ready for it.
        let (answering, answer) = AsyncStream<Void>.makeStream()
        let family = SpaceSummary(id: familySpace, name: "Family", permissions: adminMay, status: .active)
        let space = "8F3C1E2A-4B5D-4E6F-8A9B-0C1D2E3F4A5B"
        let work = SpaceSummary(
            id: SpaceID(rawValue: space), name: "Work", permissions: memberMay, status: .active)
        let joined = LockIsolated<[SpaceInviteLink]>([])
        let made = LockIsolated<[BotConfiguration]>([])
        var state = SpacesFeature.State()
        state.lists.spaces = [turgai]
        state.lists.conversations = [.init(id: dinner.id, title: "plan dinner", spaceID: familySpace, people: 1)]
        let store = TestStore(initialState: state) {
            SpacesFeature()
        } withDependencies: {
            // Each space shown's tasks: none.
            $0.webSocketClient.request = { _ in .ok }
            $0.webSocketClient.events = { .finished }
            $0.httpClient.makeSpace = { _, bot in
                made.withValue { $0.append(bot) }
                return family
            }
            $0.httpClient.models = { _ in .found(["llama3"]) }
            $0.continuousClock = ImmediateClock()
            $0.httpClient.joinSpace = { link in
                joined.withValue { $0.append(link) }
                guard link.token == "good" else { throw URLError(.badServerResponse) }
                return work
            }
            // Answered once the test lets it, so each step shows only what it changes.
            $0.httpClient.startConversation = { _ in
                for await _ in answering { break }
                return self.trip
            }
        }
        let adding = SpacesFeature.AddSpace.State()

        await store.send(.view(.addSpaceTapped)) { $0.destination = .addSpace(adding) }
        await store.send(.destination(.presented(.addSpace(.binding(.set(\.text, "Family")))))) {
            $0.destination = .addSpace(.init(text: "Family"))
        }
        // A name: Next, and the step that makes the space with its bot, which it writes.
        var named = SpacesFeature.AddSpace.State(text: "Family")
        named.making = SpacesFeature.MakingSpace.State(name: "Family")
        await store.send(.destination(.presented(.addSpace(.view(.confirmTapped))))) {
            $0.destination = .addSpace(named)
        }
        await store.receive(\.destination.presented.addSpace.making.presented.shown)
        named.making?.bot.models = .asking
        await store.receive(\.destination.presented.addSpace.making.presented.bot.shown) {
            $0.destination = .addSpace(named)
        }
        // The provider's first model, picked.
        named.making?.bot.models = .found(["llama3"])
        named.making?.bot.model = "llama3"
        await store.receive(\.destination.presented.addSpace.making.presented.bot.modelsAnswered) {
            $0.destination = .addSpace(named)
        }
        named.making?.progress = .sending
        await store.send(.destination(.presented(.addSpace(.making(.presented(.view(.makeTapped))))))) {
            $0.destination = .addSpace(named)
        }
        // The space shown is kept at once, as the step says it's made: shared, it's seen first here.
        await store.receive(\.destination.presented.addSpace.making.presented.delegate, .made(family)) {
            $0.$preferences.withLock { $0.lastSpace = familySpace }
        }
        await store.receive(\.destination.presented.addSpace.delegate, .added(family)) {
            $0.destination = nil
            $0.lists.spaces = [self.turgai, family]
            $0.shownSpaceID = familySpace
            $0.selected = self.dinner.id
        }
        await store.receive(\.delegate, .open(dinner.id, in: family))
        await store.receive(\.delegate, .shownSpaceChanged(familySpace))
        await store.receive(\.delegate, .spacesChanged([turgai, family]))

        // A link that isn't an invite names no space, and can't be confirmed.
        await store.send(.view(.addSpaceTapped)) { $0.destination = .addSpace(adding) }
        await store.send(.destination(.presented(.addSpace(.binding(.set(\.text, "turgai://join/family/x")))))) {
            $0.destination = .addSpace(.init(text: "turgai://join/family/x"))
        }
        #expect(store.state.destination?.addSpace?.intent == nil)
        await store.send(.destination(.presented(.addSpace(.view(.confirmTapped)))))
        // An invite's link: Join, and one used up says so.
        let bad = "turgai://join/\(space)/bad"
        await store.send(.destination(.presented(.addSpace(.binding(.set(\.text, bad)))))) {
            $0.destination = .addSpace(.init(text: bad))
        }
        #expect(store.state.destination?.addSpace?.confirmTitle == "Join")
        await store.send(.destination(.presented(.addSpace(.view(.confirmTapped))))) {
            $0.destination = .addSpace(.init(text: bad, progress: .sending))
        }
        await store.receive(\.destination.presented.addSpace.failed) {
            $0.destination = .addSpace(
                .init(
                    text: bad,
                    error: "That link didn't work: it may be used up or out of date."))
        }
        let good = "turgai://join/\(space)/good"
        await store.send(.destination(.presented(.addSpace(.binding(.set(\.text, good)))))) {
            $0.destination = .addSpace(.init(text: good))
        }
        await store.send(.destination(.presented(.addSpace(.view(.confirmTapped))))) {
            $0.destination = .addSpace(.init(text: good, progress: .sending))
        }
        await store.receive(\.destination.presented.addSpace.delegate, .added(work)) {
            $0.destination = nil
            $0.lists.spaces = [self.turgai, family, work]
            $0.shownSpaceID = work.id
            $0.$preferences.withLock { $0.lastSpace = work.id }
        }
        await store.receive(\.delegate, .shownSpaceChanged(work.id))
        await store.receive(\.delegate, .spacesChanged([turgai, family, work]))
        answer.yield()
        await store.receive(\.started) {
            $0.lists.conversations.insert(
                .init(id: self.trip.id, title: "trip", spaceID: turgaiSpace, people: 1), at: 0)
            $0.selected = self.trip.id
            $0.shownSpaceID = turgaiSpace
            $0.$preferences.withLock { $0.lastSpace = turgaiSpace }
        }
        await store.receive(\.delegate, .open(trip.id, in: self.turgai))
        await store.receive(\.delegate, .shownSpaceChanged(turgaiSpace))
        await store.finish()
        #expect(joined.value.map(\.token) == ["bad", "good"])
        #expect(
            made.value == [
                BotConfiguration(
                    name: "Family", instructions: "", model: ModelChoice(provider: .ollama, model: "llama3"))
            ])
    }

    /// A space's settings push the page of what's picked, which reads what it shows; its name too,
    /// saved by the sidebar while the settings stay open.
    @Test
    func aSpacesSettingsPushTheirPages() async {
        let family = SpaceSummary(id: familySpace, name: "Family", permissions: adminMay, status: .active)
        var state = SpacesFeature.State()
        state.lists.spaces = [family]
        state.shownSpaceID = familySpace
        let store = TestStore(initialState: state) {
            SpacesFeature()
        } withDependencies: {
            $0.httpClient.renameSpace = { id, name in
                SpaceSummary(id: id, name: name, permissions: adminMay, status: .active)
            }
            // The bots page follows the space's bots: none.
            $0.webSocketClient.request = { ask in
                guard case .join(.bots(let space)) = ask else { return .ok }
                return .joined(LiveEvent(payload: .bots(space: space, bots: [])))
            }
            $0.webSocketClient.events = { .finished }
        }

        let items = store.state.shownSpaceMenu
        #expect(items.contains(.bots) && items.contains(.rename))
        await store.send(.view(.spaceMenuPicked(.settings))) {
            $0.destination = .settings(.init(space: family, items: items, people: nil))
        }
        await store.send(.destination(.presented(.settings(.view(.picked(.bots)))))) {
            $0.destination?.modify(\.settings) { $0.path[id: 0] = .bots(.init(space: family)) }
        }
        await store.receive(\.destination.presented.settings.path)
        await store.receive(\.destination.presented.settings.path)

        // Its name is a page of its own; saved, it goes back, the space is renamed, and the settings,
        // still open, say its new name.
        await store.send(.destination(.presented(.settings(.view(.picked(.rename)))))) {
            $0.destination?.modify(\.settings) {
                $0.path[id: 1] = .rename(.init(subject: .space(familySpace), name: "Family"))
            }
        }
        await store.send(\.destination.presented.settings.path[id: 1].rename.binding.name, "Home") {
            $0.destination?.modify(\.settings) {
                $0.path[id: 1] = .rename(.init(subject: .space(familySpace), name: "Home"))
            }
        }
        await store.send(.destination(.presented(.settings(.view(.nameSaved))))) {
            $0.destination?.modify(\.settings) { $0.path.removeLast() }
        }
        await store.receive(\.destination.presented.settings.delegate.renamed)
        let home = SpaceSummary(id: familySpace, name: "Home", permissions: adminMay, status: .active)
        await store.receive(\.spaceRenamed) {
            $0.lists.spaces = [home]
            $0.destination?.modify(\.settings) { $0.space = home }
        }
        await store.receive(\.delegate, .spacesChanged([home]))
    }

    /// Bots… lists the shown space's bots; one added or changed is saved by its form, which says
    /// why when it's refused, still open, and they're read again once it's saved; one made main or
    /// removed is saved too.
    @Test
    func aSpacesBotsAreConfigured() async {
        let family = SpaceSummary(id: familySpace, name: "Family", permissions: adminMay, status: .active)
        let helper = SpaceBot(
            id: BotID(rawValue: "helper"), name: "Helper", instructions: "", provider: .ollama, address: nil,
            hasKey: false, model: "llama3", contextWindow: nil, isMain: true)
        let chef = SpaceBot(
            id: BotID(rawValue: "chef"), name: "Chef", instructions: "Cook.", provider: .openAI, address: nil,
            hasKey: true, model: "gpt-5", contextWindow: nil, isMain: false)
        let saved = LockIsolated<[String]>([])
        let (events, heard) = AsyncStream.makeStream(of: LiveEvent.self)
        let asked = LockIsolated<[LiveRequest]>([])
        let store = TestStore(initialState: SpacesFeature.SpaceBots.State(space: family)) {
            SpacesFeature.SpaceBots()
        } withDependencies: {
            $0.webSocketClient.events = { events }
            $0.webSocketClient.request = { ask in
                asked.withValue { $0.append(ask) }
                guard case .join(.bots(familySpace)) = ask else { return .ok }
                return .joined(LiveEvent(payload: .bots(space: familySpace, bots: [helper])))
            }
            $0.httpClient.addBot = { space, bot in
                saved.withValue { $0.append("added \(bot.name) to \(space.rawValue)") }
                return chef
            }
            $0.httpClient.changeBot = { _, id, bot in
                guard bot.model.apiKey == nil else { throw ServerRefusal(error: ChatError(code: "x", message: "No.")) }
                saved.withValue { $0.append("changed \(id.rawValue): \(bot.name)") }
                return chef
            }
            $0.httpClient.chooseMainBot = { _, id in saved.withValue { $0.append("main \(id.rawValue)") } }
            $0.httpClient.removeBot = { _, id in saved.withValue { $0.append("removed \(id.rawValue)") } }
            $0.httpClient.models = { _ in .found(["gpt-5"]) }
            $0.continuousClock = ImmediateClock()
        }

        let following = await store.send(.shown)
        await store.receive(\.told) { $0.bots = [helper] }
        await store.send(.view(.addTapped)) { $0.editing = BotForm.State(adding: familySpace) }
        await store.receive(\.editing.presented.shown)
        await store.receive(\.editing.presented.draft.shown) { $0.editing?.draft.models = .asking }
        await store.receive(\.editing.presented.draft.modelsAnswered) {
            $0.editing?.draft.models = .found(["gpt-5"])
            $0.editing?.draft.model = "gpt-5"
        }
        await store.send(.editing(.presented(.draft(.binding(.set(\.name, "Chef")))))) {
            $0.editing?.draft.name = "Chef"
        }
        await store.send(.editing(.presented(.view(.saveTapped)))) { $0.editing?.progress = .sending }
        await store.receive(\.editing.presented.delegate, .saved) { $0.editing = nil }
        // Its bots as the space says they are now, whoever changed them.
        heard.yield(LiveEvent(payload: .bots(space: familySpace, bots: [helper, chef])))
        await store.receive(\.told) { $0.bots = [helper, chef] }

        // Changed with a key typed, it's refused, and says why; its saved key is kept when none is.
        // Past here, the provider is asked for its models again, which isn't what's checked.
        store.exhaustivity = .off
        await store.send(.view(.changeTapped(chef))) {
            $0.editing = BotForm.State(changing: chef, in: familySpace)
        }
        await store.send(.editing(.presented(.draft(.binding(.set(\.apiKey, "sk-new"))))))
        await store.send(.editing(.presented(.view(.saveTapped))))
        await store.receive(\.editing.presented.failed) {
            $0.editing?.error = "No."
            $0.editing?.progress = .editing
        }
        await store.send(.editing(.presented(.draft(.binding(.set(\.apiKey, ""))))))
        await store.send(.editing(.presented(.view(.saveTapped))))
        await store.receive(\.editing.presented.delegate, .saved) { $0.editing = nil }
        await store.send(.view(.mainTapped(chef)))
        await store.send(.view(.removeTapped(helper)))
        heard.finish()
        await following.finish()
        await store.finish()
        #expect(
            saved.value == [
                "added Chef to family", "changed chef: Chef", "main chef", "removed helper",
            ])
        #expect(asked.value == [.join(.bots(space: familySpace)), .leave(.bots(space: familySpace))])
    }

    /// Integrations… lists the shown space's integrations as the space says they are, then as they
    /// change; one added with the chats written, or changed, is saved by its form; chats that aren't
    /// ids can't be saved.
    @Test
    func aSpacesIntegrationsAreConfigured() async {
        let family = SpaceSummary(id: familySpace, name: "Family", permissions: adminMay, status: .active)
        let kids = SpaceIntegration(
            id: "kids", label: "Kids", enabled: true, platform: .telegram(chatIDs: [42]), hasToken: true,
            running: true, stopped: nil)
        let saved = LockIsolated<[IntegrationSettings]>([])
        let (events, heard) = AsyncStream.makeStream(of: LiveEvent.self)
        let store = TestStore(initialState: SpacesFeature.SpaceIntegrations.State(space: family)) {
            SpacesFeature.SpaceIntegrations()
        } withDependencies: {
            $0.webSocketClient.events = { events }
            $0.webSocketClient.request = { ask in
                guard case .join(.integrations(familySpace)) = ask else { return .ok }
                return .joined(LiveEvent(payload: .integrations(space: familySpace, integrations: [])))
            }
            $0.httpClient.addIntegration = { _, settings in saved.withValue { $0.append(settings) } }
            $0.httpClient.changeIntegration = { _, _, settings in saved.withValue { $0.append(settings) } }
        }

        let following = await store.send(.shown)
        await store.receive(\.told)
        await store.send(.view(.addTapped)) { $0.editing = SpacesFeature.IntegrationForm.State(in: familySpace) }
        await store.send(.editing(.presented(.binding(.set(\.label, "Kids"))))) { $0.editing?.label = "Kids" }
        await store.send(.editing(.presented(.binding(.set(\.power, .on))))) { $0.editing?.power = .on }
        await store.send(.editing(.presented(.binding(.set(\.chatIDs, "42, x"))))) { $0.editing?.chatIDs = "42, x" }
        #expect(store.state.editing?.readiness == .notYet)
        await store.send(.editing(.presented(.binding(.set(\.chatIDs, "42"))))) { $0.editing?.chatIDs = "42" }
        await store.send(.editing(.presented(.binding(.set(\.token, "123:abc"))))) { $0.editing?.token = "123:abc" }
        await store.send(.editing(.presented(.view(.saveTapped)))) { $0.editing?.progress = .sending }
        await store.receive(\.editing.presented.delegate, .saved) { $0.editing = nil }
        heard.yield(LiveEvent(payload: .integrations(space: familySpace, integrations: [kids])))
        await store.receive(\.told) { $0.integrations = [kids] }

        await store.send(.view(.changeTapped(kids))) {
            $0.editing = SpacesFeature.IntegrationForm.State(in: familySpace, changing: kids)
        }
        await store.send(.editing(.presented(.view(.saveTapped)))) { $0.editing?.progress = .sending }
        await store.receive(\.editing.presented.delegate, .saved) { $0.editing = nil }
        heard.finish()
        await following.finish()
        #expect(
            saved.value == [
                IntegrationSettings(label: "Kids", enabled: true, platform: .telegram(chatIDs: [42]), token: "123:abc"),
                IntegrationSettings(label: "Kids", enabled: true, platform: .telegram(chatIDs: [42]), token: nil),
            ])
    }

    /// Invite People… makes a link to the shown space, shown to copy; one that can't be made says so.
    @Test
    func anInviteIsMadeAndCopied() async {
        let family = SpaceSummary(id: familySpace, name: "Family", permissions: adminMay, status: .active)
        let link = "turgai://join/8F3C1E2A-4B5D-4E6F-8A9B-0C1D2E3F4A5B/abc"
        let copied = LockIsolated<[String]>([])
        let makes = LockIsolated(0)
        var state = SpacesFeature.State()
        state.lists.spaces = [family]
        state.shownSpaceID = familySpace
        let store = TestStore(initialState: state) {
            SpacesFeature()
        } withDependencies: {
            $0.httpClient.makeInvite = { space in
                makes.withValue { $0 += 1 }
                guard makes.value == 1 else { throw URLError(.badServerResponse) }
                return SpaceInviteOffer(id: "invite", token: "abc", link: link, expiresAt: nil)
            }
            $0.pasteboard.copy = { text in copied.withValue { $0.append(text) } }
        }
        let inviting = SpacesFeature.Inviting.State(space: family)

        await store.send(.view(.spaceMenuPicked(.invite))) { $0.destination = .inviting(inviting) }
        await store.receive(\.destination.presented.inviting.shown)
        await store.receive(\.destination.presented.inviting.made) {
            $0.destination = .inviting(.init(space: family, invite: .made(link: link)))
        }
        await store.send(.destination(.presented(.inviting(.view(.copyTapped)))))
        await store.finish()
        #expect(copied.value == [link])
        await store.send(.destination(.dismiss)) { $0.destination = nil }

        await store.send(.view(.spaceMenuPicked(.invite))) { $0.destination = .inviting(inviting) }
        await store.receive(\.destination.presented.inviting.shown)
        await store.receive(\.destination.presented.inviting.failed) {
            $0.destination = .inviting(.init(space: family, invite: .failed))
        }
    }

    /// A new title renames a conversation where it is, marking nothing; one joined comes first,
    /// marked, unless it's listed already.
    @Test
    func aTitleOrAJoinChangesOnlyWhatItSays() async {
        var state = SpacesFeature.State()
        state.lists.conversations = [
            .init(id: dinner.id, title: "plan dinner", spaceID: turgaiSpace, people: 1),
            .init(id: trip.id, title: "trip", spaceID: turgaiSpace, people: 1),
        ]
        state.selected = dinner.id
        let store = TestStore(initialState: state) { SpacesFeature() }

        let rome = Conversation(id: trip.id, title: "Rome", spaceID: turgaiSpace, people: 1)
        await store.send(.conversationTitled(rome)) { $0.lists.conversations[id: self.trip.id]?.title = "Rome" }
        await store.send(.conversationJoined(rome))
        let lunch = Conversation(
            id: ConversationID(rawValue: "lunch"), spaceID: turgaiSpace, people: 1)
        await store.send(.conversationJoined(lunch)) {
            $0.lists.conversations.insert(
                .init(id: lunch.id, title: nil, spaceID: turgaiSpace, people: 1, news: .new), at: 0)
        }
    }

    /// The sidebar shows the open conversation's space; its rail has every space in use, the one
    /// something was last said in first, dotted where something's new; switching opens a space's
    /// latest conversation, or starts one in a space with none; New conversation starts one in the
    /// space shown.
    @Test
    func theRailShowsOneSpaceAtATime() async {
        let family = SpaceSummary(id: familySpace, name: "Family", permissions: adminMay, status: .active)
        let work = SpaceSummary(id: workSpace, name: "Work", permissions: memberMay, status: .active)
        let started = LockIsolated<[SpaceID]>([])
        var state = SpacesFeature.State()
        state.lists.spaces = [turgai, family, work]
        state.lists.conversations = [
            .init(id: dinner.id, title: "plan dinner", spaceID: familySpace, people: 1),
            .init(id: trip.id, title: nil, spaceID: turgaiSpace, people: 1, news: .new),
        ]
        state.selected = dinner.id
        state.shownSpaceID = familySpace
        #expect(state.shownSpace == family)
        #expect(
            state.entries == [
                .init(
                    id: dinner.id, title: "plan dinner", detail: nil, standing: .open,
                    menu: [.rename, .delete])
            ])
        #expect(state.spaceChoices.map(\.initial) == ["F", "T", "W"])
        #expect(state.spaceChoices.map(\.news) == [.seen, .new, .seen])
        #expect(state.spaceChoices.map(\.showing) == [.shown, .other, .other])
        #expect(state.spaceChoices.map(\.fill) == [.filled, .outlined, .outlined])
        #expect(state.shownSpaceMenu == [.invite, .bots, .integrations, .rename, .archive])
        #expect(state.canStartConversation)
        #expect(state.shownSpaceName == "Family")
        #expect(state.spaceChoices.map(\.hue) == [.yellow, .blue, .blue])
        #expect(state.shownSpaceHue == .yellow)
        #expect(state.shownSpacePeople == nil)
        state.peopleCounts[familySpace] = 1
        #expect(state.shownSpacePeople == nil)
        state.peopleCounts[familySpace] = 3
        #expect(state.shownSpacePeople == 3)

        let lunch = Conversation(
            id: ConversationID(rawValue: "lunch"), spaceID: workSpace, people: 1)
        let store = TestStore(initialState: state) {
            SpacesFeature()
        } withDependencies: {
            $0.httpClient.startConversation = { space in
                started.withValue { $0.append(space) }
                return lunch
            }
            // Each space shown's people: none.
            $0.webSocketClient.request = { ask in
                guard case .join(.people(let space)) = ask else { return .ok }
                return .joined(LiveEvent(payload: .people(space: space, people: [])))
            }
            $0.webSocketClient.events = { .finished }
        }
        await store.send(.view(.spaceSwitched(familySpace)))
        await store.receive(\.delegate, .switchedSpace)
        await store.send(.view(.spaceSwitched(turgaiSpace))) {
            $0.shownSpaceID = turgaiSpace
            $0.$preferences.withLock { $0.lastSpace = turgaiSpace }
            $0.selected = self.trip.id
            $0.lists.conversations[id: self.trip.id]?.news = .seen
        }
        await store.receive(\.delegate, .open(trip.id, in: self.turgai))
        await store.receive(\.delegate, .switchedSpace)
        await store.receive(\.delegate, .shownSpaceChanged(turgaiSpace))
        await store.receive(\.peopleCounted) { $0.peopleCounts[turgaiSpace] = 0 }
        await store.send(.view(.spaceSwitched(workSpace))) {
            $0.shownSpaceID = workSpace
            $0.$preferences.withLock { $0.lastSpace = workSpace }
        }
        await store.receive(\.delegate, .switchedSpace)
        await store.receive(\.delegate, .shownSpaceChanged(workSpace))
        await store.receive(\.started) {
            $0.lists.conversations.insert(.init(id: lunch.id, spaceID: workSpace, people: 1), at: 0)
            $0.selected = lunch.id
        }
        await store.receive(\.delegate, .open(lunch.id, in: work))
        await store.receive(\.peopleCounted) { $0.peopleCounts[workSpace] = 0 }
        await store.finish()
        #expect(started.value == [workSpace])
    }

    /// An admin archives the space shown, asked first: it's off the rail, and the rail's first is
    /// shown instead. Still in the Spaces list, it opens read only, its menu offering only to use it
    /// again. With nothing left in it, it shows no conversation.
    @Test
    func anAdminArchivesASpace() async {
        // An answer the test lets through when it's ready for it.
        let (answering, answer) = AsyncStream<Void>.makeStream()
        let asks = LockIsolated<[LiveRequest]>([])
        let family = SpaceSummary(id: familySpace, name: "Family", permissions: adminMay, status: .active)
        let archived = SpaceSummary(
            id: familySpace, name: "Family", permissions: adminMay, status: .archived)
        let ours = SpaceSummary(
            id: turgaiSpace, name: "Turgai", permissions: adminMay, status: .active)
        let row = SpacesFeature.Row(id: dinner.id, title: "plan dinner", spaceID: familySpace, people: 1)
        var state = SpacesFeature.State()
        state.lists.spaces = [ours, family]
        state.lists.conversations = [row, .init(id: trip.id, title: "trip", spaceID: turgaiSpace, people: 1)]
        state.selected = dinner.id
        state.shownSpaceID = familySpace
        state.peopleCounts = [familySpace: 1, turgaiSpace: 1]
        let store = TestStore(initialState: state) {
            SpacesFeature()
        } withDependencies: {
            $0.webSocketClient.request = { ask in
                // What's asked of the space and its conversations; the shown space's tasks, none.
                switch ask {
                case .join, .leave: break
                default: asks.withValue { $0.append(ask) }
                }
                // Archiving answered once the test lets it, so each step shows only what it changes.
                if case .archiveSpace = ask { for await _ in answering { break } }
                return .ok
            }
        }

        await store.send(.view(.spaceMenuPicked(.archive))) { $0.destination = .alert(.archive(family)) }
        await store.send(.destination(.presented(.alert(.archiveConfirmed(familySpace))))) { $0.destination = nil }
        answer.yield()
        await store.receive(\.spaceStatusChanged) {
            $0.lists.spaces = [ours, archived]
            $0.shownSpaceID = turgaiSpace
            $0.$preferences.withLock { $0.lastSpace = turgaiSpace }
            $0.selected = self.trip.id
        }
        await store.receive(\.delegate, .spaceChanged(archived))
        await store.receive(\.delegate, .open(trip.id, in: ours))
        await store.receive(\.delegate, .shownSpaceChanged(turgaiSpace))
        await store.receive(\.delegate, .spacesChanged([ours, archived]))
        #expect(store.state.spaceChoices.map(\.id) == [turgaiSpace])
        #expect(store.state.spaceSections.map(\.status) == [.active, .archived])

        await store.send(.view(.spaceSwitched(familySpace))) {
            $0.shownSpaceID = familySpace
            $0.$preferences.withLock { $0.lastSpace = familySpace }
            $0.selected = self.dinner.id
        }
        await store.receive(\.delegate, .open(dinner.id, in: archived))
        await store.receive(\.delegate, .switchedSpace)
        await store.receive(\.delegate, .shownSpaceChanged(familySpace))
        #expect(store.state.shownSpaceIsArchived)
        #expect(!store.state.canStartConversation)
        #expect(store.state.shownSpaceMenu == [.unarchive])
        #expect(store.state.entries.map(\.menu) == [[.delete]])

        await store.send(.view(.conversationMenuPicked(dinner.id, .delete))) { $0.destination = .alert(.delete(row)) }
        await store.send(.destination(.presented(.alert(.deleteConfirmed(dinner.id))))) { $0.destination = nil }
        await store.receive(\.conversationLeft) {
            $0.lists.conversations.remove(id: self.dinner.id)
            $0.selected = nil
        }
        await store.receive(\.delegate, .close(archived))
        #expect(store.state.openTitle == "")

        await store.send(.view(.spaceMenuPicked(.unarchive)))
        await store.receive(\.spaceStatusChanged) { $0.lists.spaces = [ours, family] }
        await store.receive(\.delegate, .spaceChanged(family))
        await store.receive(\.delegate, .spacesChanged([ours, family]))
        await store.finish()
        #expect(
            asks.value == [
                .archiveSpace(familySpace), .deleteConversation(dinner.id, of: familySpace),
                .unarchiveSpace(familySpace),
            ])

        var turgais = SpacesFeature.State()
        turgais.lists.spaces = [ours]
        turgais.shownSpaceID = ours.id
        #expect(turgais.shownSpaceMenu == [.invite, .bots, .integrations, .rename, .archive])
    }

    /// Leaving or deleting the conversation open opens the next in its space; what's refused says
    /// why. Others in it, a member only leaves it.
    @Test
    func leavingOrDeletingOpensTheNext() async {
        let family = SpaceSummary(id: familySpace, name: "Family", permissions: memberMay, status: .active)
        let lunch = ConversationID(rawValue: "lunch")
        let refused = LockIsolated(true)
        let row = SpacesFeature.Row(id: dinner.id, title: "plan dinner", spaceID: familySpace, people: 1)
        var state = SpacesFeature.State()
        state.lists.spaces = [family]
        state.lists.conversations = [row, .init(id: lunch, title: "lunch", spaceID: familySpace, people: 3)]
        state.selected = dinner.id
        state.shownSpaceID = familySpace
        state.peopleCounts = [familySpace: 3]
        #expect(state.entries.map(\.menu) == [[.rename, .delete], [.rename, .leave]])
        let store = TestStore(initialState: state) {
            SpacesFeature()
        } withDependencies: {
            $0.webSocketClient.request = { _ in
                refused.value ? .failed(ChatError(code: "refused", message: "Not now.")) : .ok
            }
        }

        await store.send(.view(.conversationMenuPicked(lunch, .leave)))
        await store.receive(\.failed) { $0.problem = "Not now." }
        refused.setValue(false)
        await store.send(.view(.conversationMenuPicked(dinner.id, .delete))) { $0.destination = .alert(.delete(row)) }
        await store.send(.destination(.presented(.alert(.deleteConfirmed(dinner.id))))) { $0.destination = nil }
        await store.receive(\.conversationLeft) {
            $0.lists.conversations.remove(id: self.dinner.id)
            $0.selected = lunch
            $0.problem = nil
        }
        await store.receive(\.delegate, .open(lunch, in: family))
        await store.finish()
    }

    /// Spaces, or ⌘K, lists every space, those in use first; what's written finds them by name, and
    /// Return shows the first found.
    @Test
    func theSpacesListFindsASpace() async {
        let work = SpaceSummary(id: workSpace, name: "Work", permissions: memberMay, status: .archived)
        var state = SpacesFeature.State()
        state.lists.spaces = [turgai, work]
        state.lists.conversations = [
            .init(id: dinner.id, title: "plan dinner", spaceID: turgaiSpace, people: 1),
            .init(id: trip.id, title: "trip", spaceID: workSpace, people: 1),
        ]
        state.selected = dinner.id
        state.shownSpaceID = turgaiSpace
        state.peopleCounts = [turgaiSpace: 1, workSpace: 1]
        let store = TestStore(initialState: state) {
            SpacesFeature()
        } withDependencies: {
            // The shown space's tasks: none.
            $0.webSocketClient.request = { _ in .ok }
            $0.webSocketClient.events = { .finished }
        }

        await store.send(.view(.spacesTapped)) { $0.destination = .choosingSpace(.init()) }
        #expect(store.state.spaceSections.map(\.status) == [.active, .archived])
        await store.send(.destination(.presented(.choosingSpace(.binding(.set(\.search, "wo")))))) {
            $0.destination = .choosingSpace(.init(search: "wo"))
        }
        #expect(store.state.spaceSections.map { $0.choices.map(\.id) } == [[workSpace]])
        await store.send(.destination(.presented(.choosingSpace(.binding(.set(\.search, "home")))))) {
            $0.destination = .choosingSpace(.init(search: "home"))
        }
        #expect(store.state.spaceSections.isEmpty)
        await store.send(.view(.spacesSubmitted))
        await store.send(.destination(.presented(.choosingSpace(.binding(.set(\.search, "WO")))))) {
            $0.destination = .choosingSpace(.init(search: "WO"))
        }
        await store.send(.view(.spacesSubmitted)) {
            $0.destination = nil
            $0.shownSpaceID = workSpace
            $0.$preferences.withLock { $0.lastSpace = workSpace }
            $0.selected = self.trip.id
        }
        await store.receive(\.delegate, .open(trip.id, in: work))
        await store.receive(\.delegate, .shownSpaceChanged(workSpace))
        await store.finish()
    }
}

@MainActor
struct ChatOpeningTests {
    /// A conversation, started, follows itself on the connection, and waits a moment for what was
    /// said; what's heard of another conversation isn't shown in it.
    @Test
    func aConversationShowsOnlyItself() async {
        let asked = LockIsolated<[LiveRequest]>([])
        let dinner = ConversationID(rawValue: "dinner")
        let trip = ConversationID(rawValue: "trip")
        let turgai = SpaceSummary(
            id: turgaiSpace, name: "Turgai", permissions: memberMay, status: .active)
        let store = TestStore(initialState: ChatFeature.State(id: trip, in: turgai)) {
            ChatFeature()
        } withDependencies: {
            // Followed on the connection, as any topic is.
            $0.webSocketClient.request = { ask in
                asked.withValue { $0.append(ask) }
                return .ok
            }
            $0.webSocketClient.events = { AsyncStream { _ in } }
            $0.webSocketClient.status = { AsyncStream { _ in } }
            // Who's in it, and in its space: no one.
        }
        // Who's in it, and in its space, read for `@`, come in either order: not what's checked here.
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.start)
        #expect(store.state.messageList == .loading)

        let late = Message(id: MessageID(), text: "late", author: .you, at: Date(timeIntervalSince1970: 2))
        await store.send(
            .received(LiveEvent(payload: .message(conversationID: dinner, message: late))))
        #expect(store.state.messageList == .loading)
        await store.skipInFlightEffects()
        #expect(asked.value.contains(.join(.conversation(space: turgaiSpace, id: trip))))
    }

    /// A conversation opening shows a moment's wait, not an empty one: then that nothing's said in
    /// it yet, or what is. What it says afterwards that's wrong is its banner.
    @Test
    func openingIsToldApartFromEmpty() async {
        let trip = ConversationID(rawValue: "trip")
        let store = TestStore(
            initialState: ChatFeature.State(
                connection: .connected, open: .init(id: trip))
        ) {
            ChatFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 3))
        }
        #expect(store.state.messageList == .loading)
        await store.send(
            .received(LiveEvent(payload: .conversation(ConversationShown(conversationID: trip, participants: [], messages: MessagePage(messages: [], hasEarlier: false)))))
        ) {
            $0.open.history = .loaded(ChatFeature.History(messages: [], today: Date(timeIntervalSince1970: 3)))
        }
        #expect(store.state.messageList == .empty)
        let busy = ChatError(code: "busy", message: "It's busy.")
        await store.send(.received(LiveEvent(payload: .notice(conversationID: trip, error: busy)))) {
            $0.open.error = busy
        }
        #expect(store.state.messageList == .empty)
    }

    /// A conversation that can't be opened says why, and isn't shown as one with nothing in it.
    @Test
    func aConversationThatCantBeOpenedSaysWhy() async {
        let gone = ConversationID(rawValue: "gone")
        let store = TestStore(
            initialState: ChatFeature.State(
                connection: .connected, open: .init(id: gone))
        ) {
            ChatFeature()
        }
        let missing = ChatError(code: "conversation_not_found", message: "The conversation does not exist.")
        await store.send(.received(LiveEvent(payload: .notice(conversationID: gone, error: missing)))) {
            $0.open.history = .failed(.refused(missing))
        }
        #expect(store.state.messageList == .failed(.refused(missing)))
        #expect(store.state.sendable == nil)
    }
}

@MainActor
struct MentionTests {
    /// Typing `@` suggests the participants, but you, whose name starts with what follows it.
    @Test
    func typingAtSuggestsWhoItCouldBe() {
        var state = ChatFeature.State(
            open: .told(
                ConversationID(rawValue: "dinner"),
                participants: [
                    ParticipantSummary(kind: .person, id: "account-ann", name: "ann"),
                    ParticipantSummary(kind: .person, id: "account-bob", name: "Bob"),
                    ParticipantSummary(kind: .person, id: "account-bea", name: "bea"),
                    ParticipantSummary(kind: .agent, id: "conversation", name: "Turgai"),
                ],
                you: "account-ann"))

        state.draft = "pasta? @"
        #expect(state.suggestions.map(\.id) == ["account-bob", "account-bea", "conversation"])
        state.draft = "pasta? @b"
        #expect(state.suggestions.map(\.id) == ["account-bob", "account-bea"])
        state.draft = "pasta? @bo"
        #expect(state.suggestions.map(\.id) == ["account-bob"])
        state.draft = "pasta? @Bob "
        #expect(state.suggestions.isEmpty)
        state.draft = "ann@bob"
        #expect(state.suggestions.isEmpty)
    }

    /// `@` also suggests the people in the space who aren't in it, marked as joining by it; once a
    /// message mentioning one is taken, who's in it is read again.
    @Test
    func mentioningSomeoneFromTheSpaceBringsThemIn() async {
        let bob = ParticipantSummary(kind: .person, id: "account-bob", name: "bob")
        let cat = ParticipantSummary(kind: .person, id: "account-cat", name: "cat")
        var state = ChatFeature.State(
            connection: .connected,
            space: SpaceSummary(id: familySpace, name: "Family", permissions: memberMay, status: .active),
            open: .told(ConversationID(rawValue: "dinner"), participants: [bob], you: "account-ann"))
        state.open.spacePeople = [
            SpacePerson(id: "account-ann", name: "ann", groups: []),
            SpacePerson(id: "account-bob", name: "bob", groups: ["members"]),
            SpacePerson(id: "account-cat", name: "cat", groups: ["members"]),
        ]
        #expect(state.participantsLine == "bob")
        state.open.participants = [
            ParticipantSummary(kind: .agent, id: "agent", name: "Turgai"), bob,
            ParticipantSummary(kind: .person, id: "account-ann", name: "ann"),
        ]
        #expect(state.participantsLine == "You, Turgai, bob")
        state.open.participants = [bob]
        #expect(state.integrationNotice == nil)
        state.connection = .disconnected(why: "gone")
        #expect(state.integrationNotice == "Reconnecting…")
        state.connection = .connected
        state.draft = "@"
        #expect(state.suggestions == [bob, cat])
        #expect(
            state.suggesting
                == .some(
                    [
                        ShownSuggestion(participant: bob, membership: .member),
                        ShownSuggestion(participant: cat, membership: .joins),
                    ], picked: bob))

        let store = TestStore(initialState: state) {
            ChatFeature()
        } withDependencies: {
            $0.webSocketClient.send = { _ in }
            $0.uuid = .incrementing
            $0.date = .constant(Date(timeIntervalSince1970: 2))
        }
        await store.send(.view(.mentioned(cat))) {
            $0.draft = "@cat "
            $0.to = [cat]
        }
        let request = SendMessageRequest(
            id: MessageID(rawValue: UUID(0)), text: "@cat", to: [ParticipantRef(kind: .person, id: "account-cat")])
        await store.send(.view(.submitted)) {
            $0.draft = ""
            $0.to = []
            $0.open.pending = [request]
        }
        let taken = Message(id: request.id, text: "@cat", author: .you, at: Date(timeIntervalSince1970: 1))
        let accepted = LiveEvent(
            payload: .message(conversationID: ConversationID(rawValue: "dinner"), message: taken))
        await store.send(.received(accepted)) {
            $0.open.pending = []
            $0.open.history = .loaded(ChatFeature.History(messages: [taken], today: Date(timeIntervalSince1970: 2)))
        }
        // Cat is in it now, as it says.
        await store.send(
            .received(LiveEvent(payload: .participantJoined(conversationID: ConversationID(rawValue: "dinner"), cat)))
        ) {
            $0.open.participants = [bob, cat]
        }
    }

    /// A bot of the space that isn't in the conversation is suggested too, as one who joins by being
    /// mentioned, as a person is: the second bot, not only the one already answering.
    @Test
    func aBotOfTheSpaceIsSuggested() {
        let helper = ParticipantSummary(kind: .agent, id: "helperrole", name: "Helper")
        var state = ChatFeature.State(
            connection: .connected,
            open: .told(ConversationID(rawValue: "dinner"), participants: [helper], you: "account-ann"))
        state.open.spaceBots = [
            SpaceBot(
                id: BotID(rawValue: "helperrole"), name: "Helper", instructions: "", provider: .ollama, address: nil,
                hasKey: false, model: "llama3", contextWindow: nil, isMain: true),
            SpaceBot(
                id: BotID(rawValue: "chefrole"), name: "Chef", instructions: "", provider: .ollama, address: nil,
                hasKey: false, model: "llama3", contextWindow: nil, isMain: false),
        ]
        state.draft = "@"
        #expect(state.suggestions.map(\.name) == ["Helper", "Chef"])
        state.draft = "@c"
        let chef = ParticipantSummary(kind: .agent, id: "chefrole", name: "Chef")
        #expect(state.suggesting == .some([ShownSuggestion(participant: chef, membership: .joins)], picked: chef))
    }

    /// A suggestion picked is who the message is said to, while its name is still in the message.
    @Test
    func aMentionSaysTheMessageToThem() async {
        let sent = LockIsolated<[LiveCommand]>([])
        let bob = ParticipantSummary(kind: .person, id: "account-bob", name: "bob")
        let cat = ParticipantSummary(kind: .person, id: "account-cat", name: "cat")
        let store = TestStore(
            initialState: ChatFeature.State(
                connection: .connected,
                open: .told(ConversationID(rawValue: "dinner")))
        ) {
            ChatFeature()
        } withDependencies: {
            $0.webSocketClient.send = { command in sent.withValue { $0.append(command) } }
            $0.uuid = .incrementing
        }

        await store.send(.binding(.set(\.draft, "@b"))) {
            $0.draft = "@b"
            $0.toldTyping = true
        }
        await store.send(.view(.mentioned(bob))) {
            $0.draft = "@bob "
            $0.to = [bob]
        }
        await store.send(.binding(.set(\.draft, "@bob @"))) { $0.draft = "@bob @" }
        await store.send(.view(.mentioned(cat))) {
            $0.draft = "@bob @cat "
            $0.to = [bob, cat]
        }
        // Cat's name typed away: the message isn't said to them.
        await store.send(.binding(.set(\.draft, "@bob pasta?"))) { $0.draft = "@bob pasta?" }
        let request = SendMessageRequest(
            id: MessageID(rawValue: UUID(0)), text: "@bob pasta?",
            to: [ParticipantRef(kind: .person, id: "account-bob")])
        await store.send(.view(.sendTapped)) {
            $0.draft = ""
            $0.to = []
            $0.open.pending = [request]
            $0.toldTyping = false
        }
        // Typing once they start, the message, then that they stopped: not on every key.
        let dinner = ConversationID(rawValue: "dinner")
        #expect(sent.value == [.status(.typing, in: dinner), .message(request, in: dinner), .status(.idle, in: dinner)])
    }

    /// ↑ and ↓ move the mark round the suggestions; Return picks the one marked while someone is
    /// suggested, and sends otherwise.
    @Test
    func returnPicksTheMarkedSuggestionOrSends() async {
        let sent = LockIsolated<[LiveCommand]>([])
        let bob = ParticipantSummary(kind: .person, id: "account-bob", name: "bob")
        let bea = ParticipantSummary(kind: .person, id: "account-bea", name: "bea")
        let store = TestStore(
            initialState: ChatFeature.State(
                connection: .connected,
                open: .told(ConversationID(rawValue: "dinner"), participants: [bob, bea]))
        ) {
            ChatFeature()
        } withDependencies: {
            $0.webSocketClient.send = { command in sent.withValue { $0.append(command) } }
            $0.uuid = .incrementing
        }

        await store.send(.binding(.set(\.draft, "@b"))) {
            $0.draft = "@b"
            $0.toldTyping = true
        }
        #expect(store.state.picked == bob)
        await store.send(.view(.markMoved(by: 1))) { $0.marked = bea }
        await store.send(.view(.markMoved(by: 1))) { $0.marked = bob }
        await store.send(.view(.markMoved(by: -1))) { $0.marked = bea }
        await store.send(.view(.submitted)) {
            $0.draft = "@bea "
            $0.to = [bea]
            $0.marked = nil
        }
        let dinner = ConversationID(rawValue: "dinner")
        #expect(sent.value == [.status(.typing, in: dinner)])

        let request = SendMessageRequest(
            id: MessageID(rawValue: UUID(0)), text: "@bea", to: [ParticipantRef(kind: .person, id: "account-bea")])
        await store.send(.view(.submitted)) {
            $0.draft = ""
            $0.to = []
            $0.open.pending = [request]
            $0.toldTyping = false
        }
        #expect(sent.value == [.status(.typing, in: dinner), .message(request, in: dinner), .status(.idle, in: dinner)])
    }
}
