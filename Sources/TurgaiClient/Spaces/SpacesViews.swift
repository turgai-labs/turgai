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

    let choices: [SpacesFeature.SpaceChoice]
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
    let choices: [SpacesFeature.SpaceChoice]
    let switchTo: (SpaceID) -> Void

    var body: some View {
        ForEach(choices) { (choice: SpacesFeature.SpaceChoice) in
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
    let choice: SpacesFeature.SpaceChoice
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            SpaceMark(initial: choice.initial, hue: choice.hue, lean: choice.lean, fill: choice.fill)
                .mark()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.space.name)
        .accessibilityAddTraits(choice.showing == .shown ? .isSelected : [])
        .overlay(alignment: .topTrailing) {
            if choice.news == .new { UnreadBadge().accessibilityLabel("New messages") }
        }
        .help(choice.space.name)
    }
}

/// The shown space's conversations, the latest first, a dot marking one with something new, under
/// Conversations and New conversation while the space is in use; then its tasks. A conversation
/// renames, is left or is deleted from its menu; `open` opens one.
struct ConversationRows: View {
    typealias Presentation = ConversationListPresentation
    typealias Actions = ConversationListActions

    let presentation: Presentation
    let actions: Actions

    var body: some View {
        // Each a row of the column's own lazy stack: only those in view are built.
        RowList(presentation.entries, column: .atEdge, isOpen: { $0.standing == .open }) { (entry: SpacesFeature.Entry) in
            ConversationLine(entry: entry, hue: presentation.hue) { actions.open(entry.id) }
                .contextMenu {
                    ForEach(entry.menu) { (item: SpacesFeature.ConversationMenuItem) in
                        ConversationMenuButton(item: item) { actions.menuPicked(entry.id, item) }
                    }
                }
        }
        // A conversation coming, going or moving up fades and moves into its place.
        .animation(.smooth(duration: 0.25), value: presentation.entries.map(\.id))
    }
}

/// What the shown space's conversations show.
struct ConversationListPresentation: Equatable {
    /// Whether the shown space is in use, or archived.
    let status: SpaceSummary.Status
    /// The shown space's name.
    let spaceName: String
    let entries: [SpacesFeature.Entry]
    let hue: SpaceHue
}

/// What the shown space's conversations can do.
struct ConversationListActions {
    let open: (ConversationID) -> Void
    let menuPicked: (ConversationID, SpacesFeature.ConversationMenuItem) -> Void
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
    /// The shown space's name.
    let space: String
    let start: () -> Void

    var body: some View {
        Button("New Conversation", systemImage: "square.and.pencil", action: start)
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .help("New conversation in \(space)")
    }
}

/// A conversation's menu item, as its menu words it.
private struct ConversationMenuButton: View {
    let item: SpacesFeature.ConversationMenuItem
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
        let status: SpaceSummary.Status?
        /// How many people are in it, when there's more than one.
        let people: Int?
        /// What its menu offers, when its person is one of its admins: nothing otherwise.
        let menu: [SpacesFeature.SpaceMenuItem]
    }

    let presentation: Presentation
    let pick: (SpacesFeature.SpaceMenuItem) -> Void

    private var name: String { presentation.name }
    private var menu: [SpacesFeature.SpaceMenuItem] { presentation.menu }

    package var body: some View {
        Column(.oneItem) {
            if !menu.isEmpty {
                Menu {
                    ForEach(menu) { (item: SpacesFeature.SpaceMenuItem) in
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
            SpaceDetail(status: presentation.status, people: presentation.people)
        }
    }
}

/// What a space's heading says under its name, when it tells something: that it's archived, and how
/// many people are in it. Facts, small, under the name they're about.
package struct SpaceDetail: View {
    /// Whether it's in use, or archived: none before one's shown.
    let status: SpaceSummary.Status?
    let people: Int?

    package init(status: SpaceSummary.Status?, people: Int?) {
        self.status = status
        self.people = people
    }

    package var body: some View {
        Group {
            switch (status, people) {
            case (.active, nil), (nil, nil): EmptyView()
            case (.archived, nil): Text("Archived")
            case (.active, let people?), (nil, let people?): Text("\(people) people")
            case (.archived, let people?): Text("Archived · \(people) people")
            }
        }
        .font(.meta)
        .foregroundStyle(.secondary)
    }
}

/// A space's menu item, as its menu words it, for the space called `space`.
package struct SpaceMenuButton: View {
    let item: SpacesFeature.SpaceMenuItem
    let space: String
    let pick: () -> Void

    package init(item: SpacesFeature.SpaceMenuItem, space: String, pick: @escaping () -> Void) {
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
        let pick: (SpacesFeature.SpaceMenuItem) -> Void

        package init(
            switchTo: @escaping (SpaceID) -> Void, add: @escaping () -> Void, all: @escaping () -> Void,
            pick: @escaping (SpacesFeature.SpaceMenuItem) -> Void
        ) {
            self.switchTo = switchTo
            self.add = add
            self.all = all
            self.pick = pick
        }
    }

    let choices: [SpacesFeature.SpaceChoice]
    let heading: SpaceHeading.Presentation
    let actions: Actions
    /// The shown space's column.
    @ViewBuilder let list: List

    package init(
        choices: [SpacesFeature.SpaceChoice], heading: SpaceHeading.Presentation, actions: Actions,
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

/// `content`, with what the spaces open over it: asking before a space is archived or a conversation
/// deleted, renaming one, adding a space, a space's invites, bots, integrations and settings, and
/// every space to pick one, zooming out of the space's heading in `zoom`.
@ViewAction(for: SpacesFeature.self)
package struct SpacesSheets<Content: View>: View {
    @Bindable package var store: StoreOf<SpacesFeature>
    let zoom: Namespace.ID
    let content: Content

    package init(store: StoreOf<SpacesFeature>, zoom: Namespace.ID, @ViewBuilder content: () -> Content) {
        self.store = store
        self.zoom = zoom
        self.content = content()
    }

    package var body: some View {
        // A step each, so each is type-checked on its own. Asking before a space is archived or a
        // conversation deleted; renaming one; adding a space.
        let asked =
            content
            .alert(dialogs.asking)
            .sheet(item: dialogs.renaming) { (renaming: StoreOf<SpacesFeature.Renaming>) in
                SheetAskingRequests {
                    RenameSheet(store: renaming, rename: told(.renameConfirmed), cancel: told(.dialogClosed))
                }
            }
            .sheet(item: dialogs.addSpace) { (adding: StoreOf<SpacesFeature.AddSpace>) in
                SheetAskingRequests { AddSpaceSheet(store: adding, cancel: told(.dialogClosed)) }
            }
        // A space's invites, bots, integrations and settings.
        let configured =
            asked
            .sheet(item: dialogs.inviting) { (inviting: StoreOf<SpacesFeature.Inviting>) in
                SheetAskingRequests {
                    ClosingSheet(close: told(.dialogClosed)) { InvitePage(store: inviting) }
                }
            }
            .sheet(item: dialogs.bots) { (bots: StoreOf<SpacesFeature.SpaceBots>) in
                SheetAskingRequests {
                    ClosingSheet(close: told(.dialogClosed)) { SpaceBotsPage(store: bots) }
                }
            }
            .sheet(item: dialogs.integrations) { (integrations: StoreOf<SpacesFeature.SpaceIntegrations>) in
                SheetAskingRequests {
                    ClosingSheet(close: told(.dialogClosed)) { SpaceIntegrationsPage(store: integrations) }
                }
            }
            .sheet(item: dialogs.settings) { (settings: StoreOf<SpacesFeature.SpaceSettings>) in
                SheetAskingRequests {
                    SpaceSettingsView(store: settings) {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .close, action: told(.dialogClosed))
                        }
                    }
                }
            }
        // Every space, zooming out of the space's heading.
        configured.sheet(item: dialogs.choosingSpace) { (choosing: StoreOf<SpacesFeature.ChoosingSpace>) in
            SheetAskingRequests {
                ClosingSheet(close: told(.dialogClosed)) {
                    SpacesChooser(
                        store: choosing, sections: store.spaceSections, pick: { send(.spacePicked($0)) },
                        submit: told(.spacesSubmitted), add: told(.addSpaceTapped))
                }
            }
            .presentationDetents([.medium, .large])
            .zooming(from: SpacesChooser.zoomSource, in: zoom)
        }
    }

    /// What the spaces have open.
    private var dialogs: Binding<StoreOf<SpacesFeature.Destination>?> {
        $store.scope(\.$destination, action: \.destination)
    }

    /// Tells the spaces what the person did.
    private func told(_ action: SpacesFeature.Action.View) -> () -> Void {
        { send(action) }
    }
}

/// The sidebar, where the spaces and the conversation take turns or share a screen: the shown space's
/// name heading `column`, and in its toolbar the space, which opens every space, its settings, and
/// the person's account.
@ViewAction(for: SpacesFeature.self)
package struct Sidebar<Column: View>: View {
    package let store: StoreOf<SpacesFeature>
    /// Where every space zooms out of: the space's heading.
    let zoom: Namespace.ID
    let account: AccountEntry
    let column: Column

    package init(
        store: StoreOf<SpacesFeature>, zoom: Namespace.ID, account: AccountEntry, @ViewBuilder column: () -> Column
    ) {
        self.store = store
        self.zoom = zoom
        self.account = account
        self.column = column()
    }

    package var body: some View {
        SpacesSide(
            title: store.shownSpaceName,
            bar: SpacesBar(
                header: store.header, choices: store.spaceChoices, settings: store.shownSpaceMenu,
                initial: account.initial),
            actions: SpacesBar.Actions(
                openSpaces: { send(.spacesTapped) }, switchTo: { send(.spaceSwitched($0)) },
                addSpace: { send(.addSpaceTapped) }, openSettings: { send(.spaceMenuPicked(.settings)) },
                openAccount: account.open),
            spaces: zoom
        ) {
            SpacesSheets(store: store, zoom: zoom) { column }
        }
    }
}

/// The shown space's conversations, as a part of its column, as far as they're read: each case its
/// own view. `open` opens one, as the app opens it.
@ViewAction(for: SpacesFeature.self)
package struct ConversationList: View {
    package let store: StoreOf<SpacesFeature>
    let open: (ConversationID) -> Void

    package init(store: StoreOf<SpacesFeature>, open: @escaping (ConversationID) -> Void) {
        self.store = store
        self.open = open
    }

    package var body: some View {
        switch store.conversationList {
        case .loading:
            ConversationsLoading()
        case .failed(let failure):
            ConversationsFailed(why: failure.words)
        case .empty:
            // Nothing to list: no space to list them of; or none in the shown space, in use or archived.
            switch store.shownSpace?.status {
            case nil: NoSpaceYet()
            case .active: ConversationsEmpty()
            case .archived: ConversationsEmptyArchived()
            }
        case .loaded(let listed):
            ConversationRows(presentation: listed, actions: rowActions)
        }
        if let problem = store.problem { ProblemLine(problem) }
    }

    /// What a conversation's row does.
    private var rowActions: ConversationListActions {
        ConversationListActions(open: open, menuPicked: { send(.conversationMenuPicked($0, $1)) })
    }
}

/// The conversations' header, in the space's column: their title, and New Conversation while the
/// shown space is in use; nothing with no space to show.
@ViewAction(for: SpacesFeature.self)
package struct ConversationListHeader: View {
    package let store: StoreOf<SpacesFeature>

    package init(store: StoreOf<SpacesFeature>) {
        self.store = store
    }

    package var body: some View {
        switch (store.conversationList, store.shownSpace) {
        // No space to list them of: nothing to head.
        case (.empty, nil):
            EmptyView()
        // New Conversation, while they're loaded and the shown space is in use.
        case (.empty, let space?), (.loaded, let space?):
            switch space.status {
            case .active:
                SectionTitle("Conversations") {
                    NewConversationButton(space: space.name) { send(.newConversationTapped) }
                }
            case .archived:
                SectionTitle("Conversations")
            }
        case (.loading, _), (.failed, _), (.loaded, nil):
            SectionTitle("Conversations")
        }
    }
}

/// The conversations while they're read.
private struct ConversationsLoading: View {
    /// Rows standing in for the conversations to come: drawn as grey shapes, as the system redacts
    /// a placeholder.
    private static let placeholders = ["Planning the weekend", "Dinner on Friday", "The trip in June"].map {
        SpacesFeature.Entry(id: ConversationID(rawValue: $0), title: $0, detail: nil, standing: .seen, menu: [])
    }

    var body: some View {
        RowList(Self.placeholders, column: .atEdge) { (entry: SpacesFeature.Entry) in
            ConversationLine(entry: entry, hue: SpaceHue(name: "")) {}
        }
        .redacted(reason: .placeholder)
        .disabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading conversations")
    }
}

/// The conversations that can't be read, and why.
private struct ConversationsFailed: View {
    let why: String

    var body: some View {
        ProblemLine("Your conversations can't be read: \(why)")
    }
}

/// No space to show conversations of: they're in none.
private struct NoSpaceYet: View {
    var body: some View {
        EmptyScreen("No space yet", note: "Make one, or join one by an invite.")
    }
}

/// A space in use with no conversation of theirs yet: one can be started.
private struct ConversationsEmpty: View {
    var body: some View {
        EmptyScreen("No conversations yet", note: "Start one with the pencil above.")
    }
}

/// An archived space with no conversation of theirs: nothing new is said in it.
private struct ConversationsEmptyArchived: View {
    var body: some View {
        EmptyScreen("No conversations", note: "This space is archived: nothing new is said in it.")
    }
}


/// What the shown space's column shows.
/// A space column's head: its name and menu, ruled off from what scrolls under it.
private struct SpaceColumnHead: View {
    let presentation: SpaceHeading.Presentation
    let pick: (SpacesFeature.SpaceMenuItem) -> Void

    var body: some View {
        // On the edge the list under it starts on, ruled as the rail is: what's listed scrolls under it.
        ColumnHead { SpaceHeading(presentation: presentation, pick: pick) }
    }
}

/// What the shown space's column can do.

// What the shown space's column shows, as the sidebar's state has it.
extension SpacesFeature.State {
    /// The shown space's heading, at the head of a panel's column.
    package var heading: SpaceHeading.Presentation {
        SpaceHeading.Presentation(
            name: shownSpaceName, status: shownSpace?.status, people: shownSpacePeople,
            menu: shownSpaceMenu.isEmpty ? [] : [.settings] + shownSpaceMenu)
    }

    /// How far the shown space's conversations are loaded, as their list: empty with no space shown,
    /// or none in it.
    var conversationList: LoadingState<ConversationListPresentation> {
        switch lists {
        case .loading:
            return .loading
        case .failed(let failure):
            return .failed(failure)
        case .empty:
            return .empty
        case .loaded:
            guard let space = shownSpace else { return .empty }
            let entries = Array(entries)
            guard !entries.isEmpty else { return .empty }
            return .loaded(
                ConversationListPresentation(
                    status: space.status, spaceName: space.name, entries: entries, hue: shownSpaceHue))
        }
    }
}
