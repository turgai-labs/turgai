import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The spaces in use the person is in, the one something was last said in first: a tile each with
/// its initial, in its color, the shown one filled in, the others outlined, and dotted when
/// something's new in it. They scroll when there are many; under them, always there, + makes or
/// joins one, and Spaces lists every space, archived ones too.
///
/// It runs along `axis`: down a Mac's panel, across a phone's.
struct SpaceRail: View {
    struct Actions {
        let switchTo: (SpaceID) -> Void
        /// + : make or join one.
        let add: () -> Void
        /// Every space.
        let all: () -> Void
    }

    let choices: [SidebarFeature.SpaceChoice]
    let actions: Actions

    var body: some View {
        // The stamps, then what acts on the spaces right after them: one made or joined, and every
        // space.
        MarkRail {
            SpaceTiles(choices: choices, switchTo: actions.switchTo)
        } foot: {
            RailButtons(add: actions.add, all: actions.all)
        }
    }
}

/// The spaces' tiles, one after another along `axis`.
private struct SpaceTiles: View {
    let choices: [SidebarFeature.SpaceChoice]
    let switchTo: (SpaceID) -> Void

    var body: some View {
        ForEach(choices) { (choice: SidebarFeature.SpaceChoice) in
            SpaceTile(choice: choice) { switchTo(choice.id) }
        }
    }
}

/// What acts on the spaces: one made or joined, and every space.
private struct RailButtons: View {
    let add: () -> Void
    let all: () -> Void

    var body: some View {
        RailButton(symbol: "plus", label: "Add Space", help: "Make or join a space", action: add)
        RailButton(symbol: "square.grid.2x2", label: "All Spaces", help: "All spaces (⌘K)", action: all)
    }
}

/// A button under the rail's tiles: its symbol, quiet.
private struct RailButton: View {
    let symbol: String
    let label: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.panelGlyph)
                .foregroundStyle(.secondary)
                .mark()
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
    }
}

/// A space's tile on the rail: its stamp.
private struct SpaceTile: View {
    let choice: SidebarFeature.SpaceChoice
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            SpaceMark(initial: choice.initial, hue: choice.hue, lean: choice.lean, fill: choice.fill)
                .mark()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.space.name)
        .accessibilityAddTraits(choice.isShown ? .isSelected : [])
        .overlay(alignment: .topTrailing) {
            if choice.unread { UnreadBadge().accessibilityLabel("New messages") }
        }
        .help(choice.space.name)
    }
}

/// The shown space's conversations, the latest first, a dot marking one with something new, under
/// Conversations and New conversation while the space is in use; then its tasks. A conversation
/// renames, is left or is deleted from its menu; `open` opens one.
struct ConversationList<Above: View, Below: View>: View {
    typealias Presentation = ConversationListPresentation
    typealias Actions = ConversationListActions

    let presentation: Presentation
    let actions: Actions
    /// What scrolls with the conversations, above them, and below them.
    @ViewBuilder let above: Above
    @ViewBuilder let below: Below

    var body: some View {
        // Grouped by nearness: a section's rows close together and its label close to them, the
        // sections far apart.
        ScreenColumn {
            above
            if presentation.headsConversations {
                SectionTitle("Conversations") {
                    NewConversationButton(
                        space: presentation.spaceName, canStart: presentation.canStart, start: actions.start)
                }
                // Each a row of the column's own lazy stack: only those in view are built.
                RowList(presentation.entries, column: .atEdge, isOpen: \.isOpen) { (entry: SidebarFeature.Entry) in
                    ConversationLine(entry: entry, hue: presentation.hue) { actions.open(entry.id) }
                        .contextMenu {
                            ForEach(entry.menu) { (item: SidebarFeature.ConversationMenuItem) in
                                ConversationMenuButton(item: item) { actions.menuPicked(entry.id, item) }
                            }
                        }
                }
            }
            below
        }
        // A conversation coming, going or moving up fades and moves into its place.
        .animation(.smooth(duration: 0.25), value: presentation.entries.map(\.id))
    }
}

/// What the shown space's conversations show.
struct ConversationListPresentation: Equatable {
    /// Whether its conversations are listed under their heading: while the space is in use.
    let headsConversations: Bool
    /// The shown space's name, when one is shown.
    let spaceName: String?
    let canStart: Bool
    let entries: [SidebarFeature.Entry]
    let hue: SpaceHue
}

/// What the shown space's conversations can do.
struct ConversationListActions {
    let open: (ConversationID) -> Void
    let start: () -> Void
    let menuPicked: (ConversationID, SidebarFeature.ConversationMenuItem) -> Void
}

/// A section's label in the shown space's column: a signpost in small capitals, tracked and muted,
/// so it doesn't compete with what it labels, whose weight says what's open or new.
package struct SectionLabel: View {
    let title: String

    package init(title: String) {
        self.title = title
    }

    package var body: some View {
        Text(title)
            .asLabel()
            .accessibilityAddTraits(.isHeader)
    }
}

/// New conversation, at the end of the conversations' title, while the space is in use.
private struct NewConversationButton: View {
    /// The shown space's name, once there is one.
    let space: String?
    let canStart: Bool
    let start: () -> Void

    var body: some View {
        if canStart {
            Button("New Conversation", systemImage: "square.and.pencil", action: start)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .help(space.map { "New conversation in \($0)" } ?? "New conversation")
        }
    }
}

/// A conversation's menu item, as its menu words it.
private struct ConversationMenuButton: View {
    let item: SidebarFeature.ConversationMenuItem
    let pick: () -> Void

    var body: some View {
        switch item {
        case .rename: Button("Rename…", action: pick)
        case .leave: Button("Leave", action: pick)
        case .delete: Button("Delete…", role: .destructive, action: pick)
        }
    }
}

/// The shown space, heading its conversations: its name over what it is; for its admins, the name
/// is a menu that invites people to it, renames it, and archives it, or unarchives it.
package struct SpaceHeading: View {
    package struct Presentation: Equatable {
        let name: String
        let archived: Bool
        /// How many people are in it, when there's more than one.
        let people: Int?
        /// What its menu offers, when its person is one of its admins: nothing otherwise.
        let menu: [SidebarFeature.SpaceMenuItem]
    }

    let presentation: Presentation
    let pick: (SidebarFeature.SpaceMenuItem) -> Void

    private var name: String { presentation.name }
    private var menu: [SidebarFeature.SpaceMenuItem] { presentation.menu }

    package var body: some View {
        Column(.oneItem) {
            if !menu.isEmpty {
                Menu {
                    ForEach(menu) { (item: SidebarFeature.SpaceMenuItem) in
                        SpaceMenuButton(item: item, space: name) { pick(item) }
                    }
                } label: {
                    MenuHeadingTitle(name)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
            } else {
                HeadingTitle(name)
            }
            SpaceDetail(archived: presentation.archived, people: presentation.people)
        }
    }
}

/// What a space's heading says under its name, when it tells something: that it's archived, and how
/// many people are in it. Facts, small, under the name they're about.
package struct SpaceDetail: View {
    let archived: Bool
    let people: Int?

    package init(archived: Bool, people: Int?) {
        self.archived = archived
        self.people = people
    }

    package var body: some View {
        Group {
            switch (archived, people) {
            case (false, nil): EmptyView()
            case (true, nil): Text("Archived")
            case (false, let people?): Text("\(people) people")
            case (true, let people?): Text("Archived · \(people) people")
            }
        }
        .font(.meta)
        .foregroundStyle(.secondary)
    }
}

/// A space's menu item, as its menu words it, for the space called `space`.
package struct SpaceMenuButton: View {
    let item: SidebarFeature.SpaceMenuItem
    let space: String
    let pick: () -> Void

    package init(item: SidebarFeature.SpaceMenuItem, space: String, pick: @escaping () -> Void) {
        self.item = item
        self.space = space
        self.pick = pick
    }

    package var body: some View {
        switch item {
        case .settings: Button("Space Settings…", action: pick)
        case .invite: Button("Invite People…", action: pick)
        case .bots: Button("Bots…", action: pick)
        case .integrations: Button("Integrations…", action: pick)
        case .rename: Button("Rename “\(space)”…", action: pick)
        case .archive: Button("Archive “\(space)”…", action: pick)
        case .unarchive: Button("Unarchive", action: pick)
        }
    }
}

/// The spaces on a rail, and with them `railFoot`, ruled off from the shown space's column: the
/// left section. Down its left side where there's room, as on a Mac or an iPad; along its foot,
/// The Mac's panel: the spaces on a rail down its side, and beside them the shown space's column.
package struct SpacesPanel<List: View>: View {
    package struct Actions {
        let switchTo: (SpaceID) -> Void
        let add: () -> Void
        /// Every space, as the app opens it.
        let all: () -> Void
        /// What the space's menu picks, as the app does it.
        let pick: (SidebarFeature.SpaceMenuItem) -> Void

        package init(
            switchTo: @escaping (SpaceID) -> Void, add: @escaping () -> Void, all: @escaping () -> Void,
            pick: @escaping (SidebarFeature.SpaceMenuItem) -> Void
        ) {
            self.switchTo = switchTo
            self.add = add
            self.all = all
            self.pick = pick
        }
    }

    let choices: [SidebarFeature.SpaceChoice]
    let heading: SpaceHeading.Presentation
    let actions: Actions
    /// The shown space's column.
    @ViewBuilder let list: List

    package init(
        choices: [SidebarFeature.SpaceChoice], heading: SpaceHeading.Presentation, actions: Actions,
        @ViewBuilder list: () -> List
    ) {
        self.choices = choices
        self.heading = heading
        self.actions = actions
        self.list = list()
    }

    package var body: some View {
        HStack(spacing: 0) {
            SpaceRail(choices: choices, actions: .init(switchTo: actions.switchTo, add: actions.add, all: actions.all))
            ColumnRule()
            VStack(alignment: .leading, spacing: 0) {
                SpaceColumnHead(presentation: heading, pick: actions.pick)
                list
            }
        }
    }
}

/// How what's in a space's column opens, as its app opens it: a conversation beside it; a page and a
/// task's info over it, or each in a window of its own.
package struct SpaceOpening {
    package let conversation: (ConversationID) -> Void
    package let page: (PageAddress) -> Void
    package let task: (TaskListing.ID) -> Void

    package init(
        conversation: @escaping (ConversationID) -> Void, page: @escaping (PageAddress) -> Void,
        task: @escaping (TaskListing.ID) -> Void
    ) {
        self.conversation = conversation
        self.page = page
        self.task = task
    }
}

/// The shown space's column: its pages, conversations and tasks.
@ViewAction(for: SidebarFeature.self)
package struct SpaceList<Pages: View>: View {
    @Bindable package var store: StoreOf<SidebarFeature>
    let opening: SpaceOpening
    /// Where every space zooms out of, where the app zooms it: the space's heading.
    let zoom: Namespace.ID
    /// The space's pages.
    let pages: Pages

    package init(
        store: StoreOf<SidebarFeature>, opening: SpaceOpening, zoom: Namespace.ID, @ViewBuilder pages: () -> Pages
    ) {
        self.store = store
        self.opening = opening
        self.zoom = zoom
        self.pages = pages()
    }

    package var body: some View {
        // The column, then the dialogs opened from it, a step each, so each is type-checked on its
        // own.
        let listed = SpaceColumn(presentation: store.column, actions: columnActions) {
            pages
        } tasks: {
            TasksSection(store: tasks, openInfo: opening.task)
        }
        // A task's info, as a sheet of its own, where its app shows it here: from the column,
        // outside its lazy rows, so it's always there to open.
        .sheet(item: taskInfo) { (info: StoreOf<TaskInfo>) in
            ClosingSheet(close: closeTaskInfo) { TaskInfoView(task: info.row) { info.send(.view(.picked($0))) } }
        }
        // Asking before a space is archived or a conversation deleted; renaming one; adding a space.
        let asked =
            listed
            .alert(dialogs.asking)
            .sheet(item: dialogs.renaming) { (renaming: StoreOf<SidebarFeature.Renaming>) in
                RenameSheet(store: renaming, rename: told(.renameConfirmed), cancel: told(.dialogClosed))
            }
            .sheet(item: dialogs.addSpace) { (adding: StoreOf<SidebarFeature.AddSpace>) in
                AddSpaceSheet(store: adding, cancel: told(.dialogClosed))
            }
        // A space's invites, bots, integrations and settings.
        let configured =
            asked
            .sheet(item: dialogs.inviting) { (inviting: StoreOf<SidebarFeature.Inviting>) in
                ClosingSheet(close: told(.dialogClosed)) { InvitePage(store: inviting) }
            }
            .sheet(item: dialogs.bots) { (bots: StoreOf<SidebarFeature.SpaceBots>) in
                ClosingSheet(close: told(.dialogClosed)) { SpaceBotsPage(store: bots) }
            }
            .sheet(item: dialogs.integrations) { (integrations: StoreOf<SidebarFeature.SpaceIntegrations>) in
                ClosingSheet(close: told(.dialogClosed)) { SpaceIntegrationsPage(store: integrations) }
            }
            .sheet(item: dialogs.settings) { (settings: StoreOf<SidebarFeature.SpaceSettings>) in
                SpaceSettingsView(store: settings) {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close, action: told(.dialogClosed)) }
                }
            }
        // Every space, zooming out of the space's heading.
        configured.sheet(item: dialogs.choosingSpace) { (choosing: StoreOf<SidebarFeature.ChoosingSpace>) in
            ClosingSheet(close: told(.dialogClosed)) {
                SpacesChooser(
                    store: choosing, sections: store.spaceSections, pick: picked, submit: told(.spacesSubmitted),
                    add: told(.addSpaceTapped))
            }
            .presentationDetents([.medium, .large])
            .zooming(from: SpacesChooser.zoomSource, in: zoom)
        }
    }

    /// What the column's rows and menus do.
    private var columnActions: SpaceColumnActions {
        SpaceColumnActions(
            menuPicked: { send(.spaceMenuPicked($0)) },
            conversations: .init(
                open: opening.conversation, start: { send(.newConversationTapped) },
                menuPicked: { send(.conversationMenuPicked($0, $1)) }))
    }

    private var tasks: StoreOf<TasksFeature> { store.scope(\.tasks, action: \.tasks) }

    /// The task whose info is open over the column.
    private var taskInfo: Binding<StoreOf<TaskInfo>?> { $store.scope(\.tasks.info, action: \.tasks.info) }

    private var closeTaskInfo: () -> Void {
        let info = taskInfo
        return { info.wrappedValue = nil }
    }

    /// What the sidebar has open over the window.
    private var dialogs: Binding<StoreOf<SidebarFeature.Destination>?> {
        $store.scope(\.$destination, action: \.destination)
    }

    /// Tells the sidebar what the person did.
    private func told(_ action: SidebarFeature.Action.View) -> () -> Void {
        { send(action) }
    }

    /// A space picked from every space.
    private var picked: (SpaceID) -> Void { { send(.spacePicked($0)) } }
}

/// its conversations. Each opens beside it.
private struct SpaceColumn<Pages: View, Tasks: View>: View {
    typealias Presentation = SpaceColumnPresentation
    typealias Actions = SpaceColumnActions

    let presentation: Presentation
    let actions: Actions
    @ViewBuilder let pages: Pages
    @ViewBuilder let tasks: Tasks

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let failure = presentation.failure {
                ErrorScreen("Your conversations can't be read", why: failure.words)
            } else {
                ConversationList(
                    presentation: presentation.conversations, actions: actions.conversations,
                    above: { pages }, below: { tasks })
            }
            if let problem = presentation.problem { ProblemLine(problem) }
        }
    }
}

/// What the shown space's column shows.
/// A space column's head: its name and menu, ruled off from what scrolls under it.
private struct SpaceColumnHead: View {
    let presentation: SpaceHeading.Presentation
    let pick: (SidebarFeature.SpaceMenuItem) -> Void

    var body: some View {
        // On the edge the list under it starts on, ruled as the rail is: what's listed scrolls under it.
        ColumnHead { SpaceHeading(presentation: presentation, pick: pick) }
    }
}

private struct SpaceColumnPresentation: Equatable {
    let heading: SpaceHeading.Presentation
    /// Why its conversations can't be read, when they can't.
    let failure: ScreenFailure?
    let conversations: ConversationListPresentation
    /// Why what was asked of it last didn't work, when it didn't.
    let problem: String?
}

/// What the shown space's column can do.
private struct SpaceColumnActions {
    let menuPicked: (SidebarFeature.SpaceMenuItem) -> Void
    let conversations: ConversationListActions
}

// What the shown space's column shows, as the sidebar's state has it.
extension SidebarFeature.State {
    /// The shown space's heading, at the head of a panel's column.
    package var heading: SpaceHeading.Presentation { column.heading }

    fileprivate var column: SpaceColumnPresentation {
        let failure: ScreenFailure? = if case .failed(let failure) = lists { failure } else { nil }
        return .init(
            heading: .init(
                name: shownSpaceName, archived: shownSpaceIsArchived, people: shownSpacePeople,
                menu: shownSpaceMenu.isEmpty ? [] : [.settings] + shownSpaceMenu),
            failure: failure,
            conversations: .init(
                headsConversations: headsConversations, spaceName: shownSpace?.name, canStart: canStartConversation,
                entries: Array(entries), hue: shownSpaceHue),
            problem: problem)
    }
}
