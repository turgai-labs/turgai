import ComposableArchitecture
import Foundation
import OSLog
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The window's sidebar, Slack's way: the spaces in use the person is in, on a rail, the one
/// something was last said in first, and every space, archived ones too, in a list; the one shown,
/// with its conversations, the one something was last said in first; the one open; and which have
/// something new since they were last open.
/// What the sidebar does that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "sidebar")

@Reducer
package struct SpacesFeature {
    package init() {}

    /// A conversation, as the sidebar lists it.
    package struct Row: Equatable, Identifiable, Sendable {
        package let id: ConversationID
        package var title: String?
        package let spaceID: SpaceID
        /// How many people are in it.
        package var people: Int
        /// Whether something was said in it since it was last open.
        package var news = News.seen

        /// `conversation`, as it's listed.
        package init(_ conversation: Conversation, news: News = .seen) {
            self.init(
                id: conversation.id, title: conversation.title, spaceID: conversation.spaceID,
                people: conversation.people, news: news)
        }

        package init(id: ConversationID, title: String? = nil, spaceID: SpaceID, people: Int, news: News = .seen) {
            self.id = id
            self.title = title
            self.spaceID = spaceID
            self.people = people
            self.news = news
        }

        /// What it's called where it's shown: its title, or else that it's new.
        package var shownTitle: String { title ?? "New conversation" }
    }

    /// Where one of the spaces' forms is: being written, or what's written being sent.
    package enum Progress: Equatable, Sendable {
        case editing
        case sending
    }

    /// Why a conversation is started: they asked for one, and it comes on top; or one's started for
    /// them, where a space has none, and it opens where they are.
    package enum Start: Equatable, Sendable {
        case asked
        case forThem
    }

    /// Whether something was said in a conversation, or a space's, since it was last open.
    package enum News: Equatable, Sendable {
        case seen
        case new
    }

    /// How a conversation stands in the list: the one open; one with something new in it; or one
    /// seen as it is.
    package enum Standing: Equatable, Sendable {
        case open
        case new
        case seen
    }

    /// Whether a space on the rail is the one shown, or another.
    package enum Showing: Equatable, Sendable {
        case shown
        case other
    }

    /// A conversation as a line in the list: what it's called, and how it stands.
    package struct Entry: Equatable, Identifiable {
        package let id: ConversationID
        package let title: String
        /// What's said under its title: who's in it, when it's more than one.
        package let detail: String?
        package let standing: Standing
        /// What its menu offers.
        package let menu: [ConversationMenuItem]

        /// Whether it stands out of the list: open, or with something new in it. The rest recede.
        package var standsOut: Bool {
            switch standing {
            case .open, .new: true
            case .seen: false
            }
        }

        /// How its stamp leans while it's open.
        package var lean: Lean { Lean(seed: id.rawValue) }
    }

    /// A space on the rail: whether it's the one shown, and whether something's new in it.
    package struct SpaceChoice: Equatable, Identifiable {
        package let space: SpaceSummary
        package let showing: Showing
        package let news: News

        package var id: SpaceID { space.id }
        /// How its tile is drawn: filled in while it's shown, as the open conversation's row is;
        /// an outline otherwise.
        package var fill: StampFill {
            switch showing {
            case .shown: .filled
            case .other: .outlined
            }
        }
        /// What its tile says: the first letter of its name.
        package var initial: String { space.name.prefix(1).uppercased() }
        package var hue: SpaceHue { SpaceHue(name: space.name) }
        /// How its tile leans.
        package var lean: Lean { Lean(seed: space.id.rawValue) }
    }

    /// What a conversation's menu offers: renaming it while its space is in use; leaving it while
    /// others are in it; deleting it, for everyone, when they're the only one in it, or an admin of
    /// its space.
    package enum ConversationMenuItem: Hashable, Identifiable {
        case rename
        case leave
        case delete

        package var id: Self { self }
    }

    /// What the shown space's menu offers: inviting people to it, its bots, renaming it, and
    /// archiving it, while it's in use, each to whoever may; using it again, once it's archived.
    package enum SpaceMenuItem: Hashable, Identifiable {
        /// Its settings: everything else here, on a page of their own.
        case settings
        case invite
        case bots
        case integrations
        case rename
        case archive
        case unarchive

        package var id: Self { self }
    }

    /// Spaces in the Spaces list under one heading: those in use, or those archived.
    package struct SpaceSection: Equatable, Identifiable {
        package let status: SpaceSummary.Status
        package let choices: [SpaceChoice]

        package var id: SpaceSummary.Status { status }
        /// What its section is headed.
        package var title: String { status == .active ? "Active" : "Archived" }
    }

    /// Their spaces and conversations, read together.
    package struct Lists: Equatable {
        package var spaces: [SpaceSummary]
        package var conversations: IdentifiedArrayOf<Row>

        package init(spaces: [SpaceSummary], conversations: IdentifiedArrayOf<Row>) {
            self.spaces = spaces
            self.conversations = conversations
        }
    }

    @ObservableState
    package struct State: Equatable {
        /// Their spaces and conversations, as they're read.
        package var lists: LoadingState<Lists> = .loading
        package var selected: ConversationID?
        /// The space shown: the open conversation's, or the one picked; the first listed before
        /// either, and in place of one no longer listed. None only while none is.
        package var shownSpaceID: SpaceID?
        /// Why the last thing asked of it, such as starting a conversation or a new name, wasn't
        /// done, when it wasn't.
        package var problem: String?
        /// How many people each space has, by its id, as they were last told.
        package var peopleCounts: [SpaceID: Int] = [:]
        /// What's over the window, while something is.
        @Presents package var destination: Destination.State?
        /// Spaces' settings, each in a window of its own while it's open, where the app has windows.
        package var settingsWindows: IdentifiedArrayOf<SpaceSettings.State> = []
        /// The space shown last on this device, among the person's preferences.
        @Shared(.preferences) var preferences

        /// What the open conversation is called: nothing while none is.
        package var openTitle: String {
            selected.map { conversations[id: $0]?.shownTitle ?? "New conversation" } ?? ""
        }

        /// The space `id` is in, as it's listed.
        package func space(of id: ConversationID) -> SpaceSummary? {
            conversations[id: id].flatMap { row in spaces.first { $0.id == row.spaceID } }
        }

        /// The space shown, as it's listed.
        package var shownSpace: SpaceSummary? {
            shownSpaceID.flatMap { id in spaces.first { $0.id == id } }
        }

        /// Their spaces, as listed: none while they're read, or when they can't be.
        package var spaces: [SpaceSummary] { lists.loaded?.spaces ?? [] }
        /// Their conversations, as listed: none while they're read, or when they can't be.
        package var conversations: IdentifiedArrayOf<Row> { lists.loaded?.conversations ?? [] }

        /// What's listed changed by `change`: only once it's listed, as nothing changes what isn't.
        mutating func changing(_ change: (inout Lists) -> Void) {
            guard case .loaded(var listed) = lists else { return }
            change(&listed)
            lists = .loaded(listed)
        }

        /// The spaces listed as `spaces` lists them; the first shown in place of one no longer
        /// listed, or when none was shown yet.
        mutating func list(_ spaces: [SpaceSummary]) {
            changing { $0.spaces = spaces }
            if !spaces.contains(where: { $0.id == shownSpaceID }) { shownSpaceID = spaces.first?.id }
        }

        /// How many people are in the shown space, once they're counted, when there's more than one.
        package var shownSpacePeople: Int? { shownSpace.flatMap(people(in:)) }

        /// How many people are in `space`, when it's counted and more than one.
        package func people(in space: SpaceSummary) -> Int? {
            peopleCounts[space.id].flatMap { $0 > 1 ? $0 : nil }
        }

        /// Whether the shown space is archived.
        package var shownSpaceIsArchived: Bool { shownSpace?.status == .archived }

        /// The shown space's conversations, the one something was last said in first.
        package var entries: [Entry] {
            let space = shownSpace
            return conversations.filter { $0.spaceID == space?.id }.map { row in
                Entry(
                    id: row.id, title: row.shownTitle, detail: row.people > 1 ? "\(row.people) people" : nil,
                    standing: row.id == selected ? .open : row.news == .new ? .new : .seen,
                    menu: Self.menu(of: row, in: space))
            }
        }

        /// What `row`'s menu offers in `space`.
        private static func menu(of row: Row, in space: SpaceSummary?) -> [ConversationMenuItem] {
            (space?.status == .archived ? [] : [.rename]) + (row.people > 1 ? [.leave] : [])
                + (row.people <= 1 || space?.permissions.deleteConversations == true ? [.delete] : [])
        }

        /// What the panel is headed: the shown space's name, or Spaces before they're read.
        package var shownSpaceName: String { shownSpace?.name ?? "Spaces" }

        /// The shown space's color, as its tile on the rail has it.
        package var shownSpaceHue: SpaceHue { SpaceHue(name: shownSpace?.name ?? "") }

        /// The spaces in use, for the rail, the one something was last said in first.
        package var spaceChoices: [SpaceChoice] {
            choices(of: spacesByLatest.filter { $0.status == .active })
        }

        /// What's written to find a space in the Spaces list.
        package var search: String { destination?.choosingSpace?.search ?? "" }

        /// The spaces the Spaces list shows: those in use, then those archived, each the one
        /// something was last said in first, and only those whose names have what's written to find
        /// one.
        package var spaceSections: [SpaceSection] { spaceSections(matching: search) }

        /// The spaces those with `search` in their names, as the Spaces list shows them.
        package func spaceSections(matching search: String) -> [SpaceSection] {
            let search = search.trimmingCharacters(in: .whitespacesAndNewlines)
            let found = spacesByLatest.filter { search.isEmpty || $0.name.localizedStandardContains(search) }
            let listed = [SpaceSummary.Status.active, .archived]
                .map { status in (status, choices(of: found.filter { $0.status == status })) }
                .filter { !$0.1.isEmpty }
            return listed.map { SpaceSection(status: $0.0, choices: $0.1) }
        }

        /// The spaces, the one something was last said in first; those with nothing in them last,
        /// as they're listed.
        private var spacesByLatest: [SpaceSummary] {
            let latest = Dictionary(
                conversations.enumerated().map { ($1.spaceID, $0) }, uniquingKeysWith: min)
            return spaces.enumerated().sorted {
                (latest[$0.element.id] ?? .max, $0.offset) < (latest[$1.element.id] ?? .max, $1.offset)
            }.map(\.element)
        }

        /// `spaces` as tiles, marked when they're shown, or something's new in them.
        private func choices(of spaces: [SpaceSummary]) -> [SpaceChoice] {
            spaces.map { space in
                SpaceChoice(
                    space: space, showing: space.id == shownSpace?.id ? .shown : .other,
                    news: conversations.contains { $0.spaceID == space.id && $0.news == .new } ? .new : .seen)
            }
        }

        /// What the shown space's menu offers its person: inviting when they manage its people,
        /// and renaming and archiving when they may configure it.
        package var shownSpaceMenu: [SpaceMenuItem] { shownSpace.map(menu(of:)) ?? [] }


        /// What `space`'s menu offers, as its permissions and whether it's in use say.
        package func menu(of space: SpaceSummary) -> [SpaceMenuItem] {
            let invites: [SpaceMenuItem] = space.permissions.people == .manage ? [.invite] : []
            let bots: [SpaceMenuItem] = space.permissions.bots == .configure ? [.bots] : []
            let integrations: [SpaceMenuItem] = space.permissions.integrations ? [.integrations] : []
            let configures = space.permissions.configureSpace
            switch space.status {
            case .active: return invites + bots + integrations + (configures ? [.rename, .archive] : [])
            case .archived: return configures ? [.unarchive] : []
            }
        }

        /// Whether New conversation is offered: not while the shown space is archived.
        package var canStartConversation: Bool { !shownSpaceIsArchived }

    }

    package enum Action: ViewAction {
        /// Someone's signed in: their spaces and conversations are joined, then heard as they
        /// change, until they sign out.
        case signedIn
        /// They signed out: nothing of theirs is heard any more.
        case signedOut
        /// The conversation `id` opened, as the window asks.
        case open(ConversationID)
        /// The conversation something was last said in opened where the person is, not brought up over
        /// the spaces; or a new one where there's none.
        case openLatest
        /// What their spaces and conversations are, as their joins answer.
        case loaded([SpaceSummary], [Conversation])
        /// What their spaces are now, as the integration, made again, tells.
        case spacesRead([SpaceSummary])
        /// What their conversations are now, as the integration, made again, tells.
        case conversationsRead([Conversation])
        /// Something asked of it wasn't done, and why.
        case failed(String)
        /// Their spaces and conversations can't be read, and why.
        case listsFailed(Failure)
        /// `count` people are in the space `spaceID`.
        case peopleCounted(SpaceID, Int)
        /// A conversation started, and why: only one they asked for comes on top.
        case started(Conversation, Start)
        /// They're in `conversation` now.
        case conversationJoined(Conversation)
        /// Something was said in `conversation`.
        case conversationSaid(Conversation)
        /// `conversation` is called something else.
        case conversationTitled(Conversation)
        /// They're no longer in the conversation: they left it, or it was deleted.
        case conversationLeft(ConversationID)
        /// They're in `space` now.
        case spaceJoined(SpaceSummary)
        /// `space` lists itself differently for them now.
        case spaceListed(SpaceSummary)
        /// They're no longer in the space `id`.
        case spaceLeft(SpaceID)
        /// The space `id` is in use, or archived, now.
        case spaceStatusChanged(SpaceID, SpaceSummary.Status)
        case renamed(ConversationID, title: String)
        case spaceRenamed(SpaceSummary)
        case destination(PresentationAction<Destination.Action>)
        case settingsWindows(IdentifiedActionOf<SpaceSettings>)
        case delegate(Delegate)

        @CasePathable
        package enum Delegate: Equatable {
            /// The window should show `id`, a conversation of `space`.
            case open(ConversationID, in: SpaceSummary)
            /// The window should show no conversation, in `space`, which has none to show.
            case close(SpaceSummary)
            /// A space is as `space` says now.
            case spaceChanged(SpaceSummary)
            /// The space shown is the one with this id now: none while it shows none.
            case shownSpaceChanged(SpaceID?)
            /// Their spaces are these now.
            case spacesChanged([SpaceSummary])
            /// A conversation they asked for is open, one they picked, the latest, or one they
            /// started: it's what they look at now.
            case chosen
            /// They switched to another space: its side is what they look at now.
            case switchedSpace
        }
        /// A new conversation in the shown space: its pencil, or ＋ in the chat.
        case startConversation
        case view(View)

        @CasePathable
        package enum View {
            /// Cancel or ✕ on one of its sheets.
            case dialogClosed
            case selected(ConversationID)
            /// A space picked on the rail: its latest conversation opens, or a new one starts there.
            case spaceSwitched(SpaceID)
            /// Return in a search of every space, outside the sheet: the first found is shown.
            case spaceSearchSubmitted(String)
            /// A window of a space's settings opened, or closed.
            case settingsWindowOpened(SpaceID)
            case settingsWindowClosed(SpaceID)
            /// New conversation, in the shown space.
            case newConversationTapped
            /// Something picked from a conversation's menu.
            case conversationMenuPicked(ConversationID, ConversationMenuItem)
            /// Something picked from the shown space's menu.
            case spaceMenuPicked(SpaceMenuItem)
            /// + on the rail: a space to make or join.
            case addSpaceTapped
            /// Spaces on the rail, or ⌘K: every space, to pick one.
            case spacesTapped
            /// A space picked in the Spaces list: it's shown.
            case spacePicked(SpaceID)
            /// Return in the Spaces list: the first space found is shown.
            case spacesSubmitted
            /// Rename in the renaming dialog.
            case renameConfirmed
        }
    }

    private enum CancelID { case hearing, people }

    @Dependency(\.httpClient) package var httpClient
    @Dependency(\.webSocketClient) package var webSocketClient

    package var body: some ReducerOf<Self> {
        CombineReducers {
            Reduce(update)
                .ifLet(\.$destination, action: \.destination)
                .forEach(\.settingsWindows, action: \.settingsWindows) { SpaceSettings() }
        }
        // The space shown, told from the first it shows, on a switch, and when the shown one is
        // archived, and kept on this device to show again; none while it shows none. Its people
        // followed while it's shown.
        .onChange(of: \.shownSpaceID) { _, state in
            if let shown = state.shownSpaceID { state.$preferences.withLock { $0.lastSpace = shown } }
            return .merge(
                .send(.delegate(.shownSpaceChanged(state.shownSpaceID))), followPeople(of: state.shownSpaceID))
        }
        // Their spaces, as they are now: the window told.
        .onChange(of: \.spaces) { _, state in .send(.delegate(.spacesChanged(state.spaces))) }
    }

    /// What the integration says of their conversations and spaces, as it changes the sidebar.
    private func heard(_ action: Action, _ state: inout State) -> Effect<Action> {
        switch action {
        case .conversationJoined(let conversation):
            // A new one comes first, marked; one listed already is only called as it's called now.
            guard state.conversations[id: conversation.id] == nil else {
                state.changing { $0.conversations[id: conversation.id]?.title = conversation.title }
                return .none
            }
            state.changing { $0.conversations.insert(Row(conversation, news: .new), at: 0) }
            return .none

        case .conversationSaid(let conversation):
            // To the top, as the latest; marked when it isn't the one open.
            let news: News = conversation.id == state.selected ? .seen : .new
            state.changing {
                $0.conversations.remove(id: conversation.id)
                $0.conversations.insert(Row(conversation, news: news), at: 0)
            }
            return .none

        case .conversationTitled(let conversation):
            state.changing { $0.conversations[id: conversation.id]?.title = conversation.title }
            return .none

        case .spaceJoined(let space), .spaceListed(let space):
            // A new one comes last, as the latest joined; one listed already is as it lists itself now.
            var spaces = state.spaces
            if let index = spaces.firstIndex(where: { $0.id == space.id }) {
                spaces[index] = space
            } else {
                spaces.append(space)
            }
            state.list(spaces)
            return .none

        case .spaceLeft(let id):
            // The first is shown in its place.
            state.list(state.spaces.filter { $0.id != id })
            return .none

        case .conversationLeft(let id):
            guard let row = state.conversations[id: id] else { return .none }
            state.changing { $0.conversations.remove(id: id) }
            guard state.selected == id else { return .none }
            return openInsteadOf(row, &state)

        case .spaceStatusChanged(let id, let status):
            guard let index = state.spaces.firstIndex(where: { $0.id == id }) else { return .none }
            let space = state.spaces[index]
            let changed = SpaceSummary(
                id: id, name: space.name, permissions: space.permissions, status: status)
            state.changing { $0.spaces[index] = changed }
            // Archived while it's shown, it's off the rail: the rail's first is shown instead.
            guard status == .archived, id == state.shownSpace?.id, let next = state.spaceChoices.first else {
                return .send(.delegate(.spaceChanged(changed)))
            }
            return .merge(.send(.delegate(.spaceChanged(changed))), switchSpace(to: next.id, &state))
        default:
            return .none
        }
    }

    /// What `action` does to the sidebar, and what it asks for.
    private func update(_ state: inout State, _ action: Action) -> Effect<Action> {
        switch action {
        case .view(let action):
            return viewed(action, &state)

        case .signedIn:
            return hear().cancellable(id: CancelID.hearing, cancelInFlight: true)

        case .signedOut:
            // Nothing of theirs is shown or followed any more, and the window's told.
            state = State()
            return .cancel(id: CancelID.hearing)

        case .loaded(let spaces, let conversations):
            state.lists = .loaded(
                Lists(spaces: [], conversations: IdentifiedArray(uniqueElements: conversations.map { Row($0) })))
            state.list(spaces)
            state.problem = nil
            if let selected = state.selected, state.conversations[id: selected] != nil { return .none }
            // The space shown last on this device first, while it's still theirs: its latest
            // conversation, or a new one where it has none.
            if let last = state.preferences.lastSpace, let space = state.spaces.first(where: { $0.id == last }) {
                state.shownSpaceID = last
                if let latest = state.conversations.first(where: { $0.spaceID == last }) {
                    return select(latest.id, &state)
                }
                return openNothing(in: space, &state)
            }
            // Otherwise the latest is shown first; with none, a new one in the space shown, when
            // there's one.
            if let latest = state.conversations.first {
                return select(latest.id, &state)
            }
            guard let space = state.shownSpace else { return .none }
            return start(in: space.id, .forThem)

        case .spacesRead(let spaces):
            // Joined again as the integration came back, before they were read: its conversations
            // come next.
            if case .loading = state.lists { state.lists = .loaded(Lists(spaces: [], conversations: [])) }
            state.list(spaces)
            return .none

        case .conversationsRead(let conversations):
            // Joined again as the integration came back, before they were read: its spaces come too.
            if case .loading = state.lists { state.lists = .loaded(Lists(spaces: [], conversations: [])) }
            return read(conversations, &state)

        case .failed(let why):
            state.problem = why
            return .none

        case .listsFailed(.screen(let failure)):
            state.lists = .failed(failure)
            return .none

        case .listsFailed(.disconnected):
            // Joined again as the integration is back, which tells what they are then.
            return .none

        case .peopleCounted(let space, let count):
            state.peopleCounts[space] = count
            return .none

        case .startConversation:
            return startInShownSpace(&state, .asked)

        case .started(let conversation, let start):
            state.changing { $0.conversations.insert(Row(conversation), at: 0) }
            switch start {
            case .asked: return .merge(select(conversation.id, &state), .send(.delegate(.chosen)))
            case .forThem: return select(conversation.id, &state)
            }

        case .open(let id):
            return .merge(select(id, &state), .send(.delegate(.chosen)))

        case .openLatest:
            guard let latest = state.entries.first else { return startInShownSpace(&state, .forThem) }
            return select(latest.id, &state)

        // What the integration says of their conversations and spaces.
        case .conversationJoined, .conversationSaid, .conversationTitled, .conversationLeft, .spaceJoined, .spaceListed,
            .spaceLeft, .spaceStatusChanged:
            return heard(action, &state)

        case .destination(.presented(.settings(.delegate(.picked(let item))))):
            return spaceMenuPicked(item, &state)

        // Its new name, from its settings, which stay open.
        case .destination(.presented(.settings(.delegate(.renamed(let renaming))))),
            .settingsWindows(.element(_, .delegate(.renamed(let renaming)))):
            return rename(renaming)

        // Archiving it, from its settings' window: as from its menu.
        case .settingsWindows(.element(_, .delegate(.picked(let item)))):
            return spaceMenuPicked(item, &state)

        case .renamed(let id, let title):
            state.changing { $0.conversations[id: id]?.title = title }
            return .none

        case .spaceRenamed(let space):
            guard let index = state.spaces.firstIndex(where: { $0.id == space.id }) else { return .none }
            state.changing { $0.spaces[index] = space }
            state.destination?.modify(\.settings) { settings in
                if settings.space.id == space.id { settings.space = space }
            }
            state.settingsWindows[id: space.id]?.space = space
            return .none

        case .destination(.presented(.addSpace(.delegate(.added(let space))))):
            state.destination = nil
            if !state.spaces.contains(where: { $0.id == space.id }) { state.list(state.spaces + [space]) }
            return switchSpace(to: space.id, &state)

        case .destination(.presented(.alert(.archiveConfirmed(let id)))):
            return perform(
                .archiveSpace(id), then: .spaceStatusChanged(id, .archived), otherwise: "Couldn't archive it.")

        case .destination(.presented(.alert(.deleteConfirmed(let id)))):
            guard let row = state.conversations[id: id] else { return .none }
            return perform(
                .deleteConversation(id, of: row.spaceID), then: .conversationLeft(id), otherwise: "Couldn't delete it.")

        case .destination, .settingsWindows, .delegate:
            return .none
        }
    }

    /// What the person did in the sidebar, and what it asks for.
    private func viewed(_ action: Action.View, _ state: inout State) -> Effect<Action> {
        switch action {
        case .selected(let id):
            return select(id, &state)

        case .spaceSwitched(let id):
            return .merge(switchSpace(to: id, &state), .send(.delegate(.switchedSpace)))

        case .newConversationTapped:
            return startInShownSpace(&state, .asked)

        case .conversationMenuPicked(let id, let item):
            return conversationMenuPicked(id, item, &state)

        case .spaceMenuPicked(let item):
            return spaceMenuPicked(item, &state)

        case .dialogClosed:
            state.destination = nil
            return .none

        // Archiving it, from its settings: as from its menu.
        case .spaceSearchSubmitted(let search):
            guard let first = state.spaceSections(matching: search).first?.choices.first else { return .none }
            return switchSpace(to: first.id, &state)

        case .settingsWindowOpened(let id):
            guard state.settingsWindows[id: id] == nil, let space = state.spaces.first(where: { $0.id == id })
            else { return .none }
            state.settingsWindows.append(
                SpaceSettings.State(space: space, items: state.menu(of: space), people: state.people(in: space)))
            return .none

        case .settingsWindowClosed(let id):
            state.settingsWindows.remove(id: id)
            return .none

        case .addSpaceTapped:
            state.destination = .addSpace(AddSpace.State())
            return .none

        case .spacesTapped:
            state.destination = .choosingSpace(ChoosingSpace.State())
            return .none

        case .spacePicked(let id):
            state.destination = nil
            return switchSpace(to: id, &state)

        case .spacesSubmitted:
            guard let first = state.spaceSections.first?.choices.first else { return .none }
            state.destination = nil
            return switchSpace(to: first.id, &state)

        case .renameConfirmed:
            guard let renaming = state.destination?.renaming else { return .none }
            state.destination = nil
            return rename(renaming)
        }
    }

    /// A new conversation in the space shown, where one can be started.
    private func startInShownSpace(_ state: inout State, _ why: Start) -> Effect<Action> {
        guard state.canStartConversation, let space = state.shownSpace else { return .none }
        return start(in: space.id, why)
    }

    /// Their conversations as `conversations` lists them now, each still marked when it was; the
    /// open one, gone from them, as if it was left.
    private func read(_ conversations: [Conversation], _ state: inout State) -> Effect<Action> {
        let before = state.conversations
        var rows = IdentifiedArrayOf<Row>()
        for conversation in conversations {
            rows.append(Row(conversation, news: before[id: conversation.id]?.news ?? .seen))
        }
        state.changing { $0.conversations = rows }
        guard let open = state.selected, rows[id: open] == nil, let gone = before[id: open] else { return .none }
        return openInsteadOf(gone, &state)
    }

    /// The open conversation `row`, no longer theirs: the next in its space opens in its place.
    private func openInsteadOf(_ row: Row, _ state: inout State) -> Effect<Action> {
        state.selected = nil
        if let next = state.conversations.first(where: { $0.spaceID == row.spaceID }) {
            return select(next.id, &state)
        }
        guard let space = state.spaces.first(where: { $0.id == row.spaceID }) else { return .none }
        return openNothing(in: space, &state)
    }

    /// Their spaces and conversations joined, what they are as their joins answer, then what the
    /// integration says of them heard, until it's cancelled: then they're left.
    private func hear() -> Effect<Action> {
        .run { send in
            // Each list followed on its own; what each is, as it's first told, kept until both are,
            // and then they're loaded together.
            let first = LockIsolated(FirstLists())
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    do throws(ScreenFailure) {
                        try await webSocketClient.following(.spaces) { told in
                            for await event in told {
                                switch event.payload {
                                case .spaces(let spaces):
                                    switch first.withValue({ $0.told(spaces: spaces) }) {
                                    case .both(let spaces, let conversations): await send(.loaded(spaces, conversations))
                                    case .again: await send(.spacesRead(spaces))
                                    case .waiting: break
                                    }
                                case .spaceJoined(let space): await send(.spaceJoined(space))
                                case .spaceListed(let space): await send(.spaceListed(space))
                                case .spaceLeft(let id): await send(.spaceLeft(id))
                                default: break
                                }
                            }
                        }
                    } catch {
                        await send(.listsFailed(.screen(error)))
                    }
                }
                group.addTask {
                    do throws(ScreenFailure) {
                        try await webSocketClient.following(.conversations) { told in
                            for await event in told {
                                switch event.payload {
                                case .conversations(let conversations):
                                    switch first.withValue({ $0.told(conversations: conversations) }) {
                                    case .both(let spaces, let conversations): await send(.loaded(spaces, conversations))
                                    case .again: await send(.conversationsRead(conversations))
                                    case .waiting: break
                                    }
                                case .conversationJoined(let conversation): await send(.conversationJoined(conversation))
                                case .conversationSaid(let conversation): await send(.conversationSaid(conversation))
                                case .conversationTitled(let conversation): await send(.conversationTitled(conversation))
                                case .conversationLeft(let id), .conversationDeleted(let id):
                                    await send(.conversationLeft(id))
                                default: break
                                }
                            }
                        }
                    } catch {
                        await send(.listsFailed(.screen(error)))
                    }
                }
            }
        }
    }

    /// `id` open, its space shown, and what's new in it seen.
    private func select(_ id: ConversationID, _ state: inout State) -> Effect<Action> {
        state.selected = id
        state.shownSpaceID = state.conversations[id: id]?.spaceID ?? state.shownSpaceID
        state.changing { $0.conversations[id: id]?.news = .seen }
        state.problem = nil
        let opening = state.space(of: id).map { Effect<Action>.send(.delegate(.open(id, in: $0))) } ?? .none
        return opening
    }

    /// The space `id` shown: its latest conversation opens, or a new one starts there.
    private func switchSpace(to id: SpaceID, _ state: inout State) -> Effect<Action> {
        guard id != state.shownSpace?.id, let space = state.spaces.first(where: { $0.id == id }) else {
            return .none
        }
        state.shownSpaceID = id
        if let latest = state.conversations.first(where: { $0.spaceID == id }) {
            return select(latest.id, &state)
        }
        return openNothing(in: space, &state)
    }

    /// What `item` does to the conversation `id`.
    private func conversationMenuPicked(
        _ id: ConversationID, _ item: ConversationMenuItem, _ state: inout State
    ) -> Effect<Action> {
        switch item {
        case .rename:
            guard let row = state.conversations[id: id] else { return .none }
            state.destination = .renaming(
                Renaming.State(subject: .conversation(id, in: row.spaceID), name: row.title ?? ""))
            return .none

        case .leave:
            guard let row = state.conversations[id: id] else { return .none }
            return perform(
                .leaveConversation(id, of: row.spaceID), then: .conversationLeft(id), otherwise: "Couldn't leave it.")

        case .delete:
            guard let row = state.conversations[id: id] else { return .none }
            state.destination = .alert(.delete(row))
            return .none
        }
    }

    /// What `item` does to the shown space.
    private func spaceMenuPicked(_ item: SpaceMenuItem, _ state: inout State) -> Effect<Action> {
        guard let space = state.shownSpace else { return .none }
        switch item {
        case .settings:
            state.destination = .settings(
                SpaceSettings.State(space: space, items: state.shownSpaceMenu, people: state.shownSpacePeople))
            return .none

        case .invite:
            state.destination = .inviting(Inviting.State(space: space))
            return .send(.destination(.presented(.inviting(.shown))))

        case .bots:
            state.destination = .bots(SpaceBots.State(space: space))
            return .send(.destination(.presented(.bots(.shown))))

        case .integrations:
            state.destination = .integrations(SpaceIntegrations.State(space: space))
            return .send(.destination(.presented(.integrations(.shown))))

        case .rename:
            state.destination = .renaming(Renaming.State(subject: .space(space.id), name: space.name))
            return .none

        case .archive:
            state.destination = .alert(.archive(space))
            return .none

        case .unarchive:
            return perform(
                .unarchiveSpace(space.id), then: .spaceStatusChanged(space.id, .active),
                otherwise: "Couldn't unarchive it.")
        }
    }

    /// What's renamed to the name `renaming` has, unless it's none.
    private func rename(_ renaming: Renaming.State) -> Effect<Action> {
        let name = renaming.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .none }
        return .run { send in
            do {
                switch renaming.subject {
                case .conversation(let id, let space):
                    try await httpClient.titleConversation(space, id, name)
                    await send(.renamed(id, title: name))
                case .space(let id):
                    await send(.spaceRenamed(try await httpClient.renameSpace(id, name)))
                }
            } catch {
                await send(.failed("Couldn't save the name."))
            }
        }
    }

    /// `space`'s people followed while it's the one shown: how many they are now, then each time
    /// someone joins or leaves it.
    private func followPeople(of space: SpaceID?) -> Effect<Action> {
        guard let space else { return .cancel(id: CancelID.people) }
        return .run { send in
            do throws(ScreenFailure) {
                try await webSocketClient.following(.people(space: space)) { heard in
                    for await event in heard {
                        if case .people(space, let people) = event.payload {
                            await send(.peopleCounted(space, people.count))
                        }
                    }
                }
            } catch {
                // Unfollowed, its people go unsaid until it's shown again.
                log.info("A space's people not followed: \(String(describing: error), privacy: .public)")
            }
        }
        .cancellable(id: CancelID.people, cancelInFlight: true)
    }

    /// What `space`, with no conversation of theirs left in it, shows: a new one while it's in use;
    /// none once it's archived, where nothing new is said.
    private func openNothing(in space: SpaceSummary, _ state: inout State) -> Effect<Action> {
        switch space.status {
        case .active:
            return start(in: space.id, .forThem)
        case .archived:
            state.selected = nil
            return .send(.delegate(.close(space)))
        }
    }

    /// `ask` pushed on the integration, then `done`; what it was refused for, or `otherwise`, when it
    /// wasn't done.
    private func perform(_ ask: LiveRequest, then done: Action, otherwise: String) -> Effect<Action> {
        .run { send in
            do {
                try await webSocketClient.perform(ask)
                await send(done)
            } catch LiveSocketError.failed(let error) {
                await send(.failed(error.message))
            } catch {
                await send(.failed(otherwise))
            }
        }
    }

    /// A new conversation in `space`, started for whoever's signed in.
    private func start(in space: SpaceID, _ why: Start) -> Effect<Action> {
        .run { send in
            do {
                await send(.started(try await httpClient.startConversation(space), why))
            } catch {
                await send(.failed("Couldn't start a conversation."))
            }
        }
    }
}

/// The person's two lists as each is first told, on a connection that tells them apart: both told,
/// they're loaded together; told again after that, each is read on its own.
private struct FirstLists: Sendable {
    enum Told: Sendable {
        /// The other isn't told yet.
        case waiting
        /// Both are told now: loaded together.
        case both([SpaceSummary], [Conversation])
        /// They were loaded already: this one's read again.
        case again
    }

    private enum Progress: Sendable {
        case waiting(spaces: [SpaceSummary]?, conversations: [Conversation]?)
        case loaded
    }

    private var progress = Progress.waiting(spaces: nil, conversations: nil)

    mutating func told(spaces: [SpaceSummary]) -> Told {
        guard case .waiting(_, let conversations) = progress else { return .again }
        return both(spaces, conversations)
    }

    mutating func told(conversations: [Conversation]) -> Told {
        guard case .waiting(let spaces, _) = progress else { return .again }
        return both(spaces, conversations)
    }

    private mutating func both(_ spaces: [SpaceSummary]?, _ conversations: [Conversation]?) -> Told {
        guard let spaces, let conversations else {
            progress = .waiting(spaces: spaces, conversations: conversations)
            return .waiting
        }
        progress = .loaded
        return .both(spaces, conversations)
    }
}
