import ComposableArchitecture
import SwiftUI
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
    let axis: Axis
    /// A tile's side, which the rail's breadth leaves room around.
    @ScaledMetric(relativeTo: .title3) private var mark = Size.mark

    var body: some View {
        switch axis {
        case .vertical:
            ScrollView {
                VStack(spacing: Spacing.medium) {
                    SpaceTiles(choices: choices, axis: axis, switchTo: actions.switchTo)
                    // What acts on the spaces, right after them: one made or joined, and every space.
                    VStack(spacing: Spacing.tight) { RailButtons(add: actions.add, all: actions.all) }
                }
                // The rail's breadth, so what's drawn just outside a tile isn't cut off.
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.medium)
            }
            .scrollIndicators(.never)
            .frame(width: mark + Spacing.section)
        case .horizontal:
            HStack(spacing: Spacing.small) {
                ScrollView(.horizontal) {
                    // As tall as the system's own floating tab bar: 62 points, its 30-point tiles in the
                    // middle, and what's drawn just outside one isn't cut off.
                    SpaceTiles(choices: choices, axis: axis, switchTo: actions.switchTo)
                        .padding(.horizontal, Spacing.medium).padding(.vertical, Spacing.large)
                }
                .scrollIndicators(.never)
                // What acts on the spaces stays in reach, however many there are.
                HStack(spacing: Spacing.tight) { RailButtons(add: actions.add, all: actions.all) }
            }
        }
    }
}

/// The spaces' tiles, one after another along `axis`.
private struct SpaceTiles: View {
    let choices: [SidebarFeature.SpaceChoice]
    let axis: Axis
    let switchTo: (SpaceID) -> Void

    var body: some View {
        let along =
            axis == .vertical
            ? AnyLayout(VStackLayout(spacing: Spacing.small)) : AnyLayout(HStackLayout(spacing: Spacing.small))
        along {
            ForEach(choices) { (choice: SidebarFeature.SpaceChoice) in
                SpaceTile(choice: choice) { switchTo(choice.id) }
            }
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
    @ScaledMetric(relativeTo: .title3) private var side = Size.mark
    let symbol: String
    let label: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.panelGlyph)
                .foregroundStyle(Color.turgaiMuted)
                .frame(width: side, height: side)
                .tapArea(around: side)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
    }
}

/// A space's tile on the rail: its stamp.
private struct SpaceTile: View {
    @ScaledMetric(relativeTo: .body) private var dot = Size.dot
    @ScaledMetric(relativeTo: .title3) private var side = Size.mark
    let choice: SidebarFeature.SpaceChoice
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            SpaceMark(initial: choice.initial, hue: choice.hue, lean: choice.lean, fill: choice.fill)
                .tapArea(around: side)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.space.name)
        .accessibilityAddTraits(choice.isShown ? .isSelected : [])
        .overlay(alignment: .topTrailing) {
            if choice.unread {
                Circle().fill(Color.turgaiAccent).frame(width: dot, height: dot)
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                    .offset(x: dot / 2, y: -dot / 2)
                    .accessibilityLabel("New messages")
            }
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
        ScrollView {
            // Grouped by nearness: a section's rows close together and its label close to them, the
            // sections far apart.
            LazyVStack(alignment: .leading, spacing: 0) {
                above
                if presentation.headsConversations {
                    ConversationsHeading(
                        space: presentation.spaceName, canStart: presentation.canStart, start: actions.start
                    )
                    .padding(.top, Spacing.large)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(presentation.entries) { (entry: SidebarFeature.Entry) in
                            ConversationLine(entry: entry, hue: presentation.hue) { actions.open(entry.id) }
                                .contextMenu {
                                    ForEach(entry.menu) { (item: SidebarFeature.ConversationMenuItem) in
                                        ConversationMenuButton(item: item) { actions.menuPicked(entry.id, item) }
                                    }
                                }
                                .transition(.opacity)
                        }
                    }
                }
                below
            }
            .padding(.horizontal, Spacing.small)
            .padding(.bottom, Spacing.large)
            // A conversation coming, going or moving up fades and moves into its place.
            .animation(.smooth(duration: 0.25), value: presentation.entries.map(\.id))
        }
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
            .font(.headline)
            .foregroundStyle(Color.turgaiMuted)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Conversations, labelling the shown space's conversations, with New conversation on its line, by
/// what it adds to, while the space is in use: in the label's voice, as Tasks' arrow is, so the
/// heading is as tall as its label; inked while it's pointed at.
private struct ConversationsHeading: View {
    /// The shown space's name, once there is one.
    let space: String?
    let canStart: Bool
    let start: () -> Void
    @ScaledMetric(relativeTo: .subheadline) private var glyph = Size.glyph

    var body: some View {
        HStack(spacing: Spacing.tight) {
            SectionLabel(title: "Conversations")
            Spacer(minLength: 0)
            if canStart {
                Button(action: start) {
                    Image(systemName: "square.and.pencil")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.turgaiMuted)
                        .frame(width: glyph, height: glyph)
                        // Easier to hit than it is to see, without making the heading taller.
                        .tapArea(around: glyph)
                }
                .buttonStyle(.plain)
                .help(space.map { "New conversation in \($0)" } ?? "New conversation")
                .accessibilityLabel("New Conversation")
            }
        }
        .padding(.horizontal, Spacing.small)
        .padding(.bottom, Spacing.small)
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
struct SpaceHeading: View {
    struct Presentation: Equatable {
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

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            if !menu.isEmpty {
                Menu {
                    ForEach(menu) { (item: SidebarFeature.SpaceMenuItem) in
                        SpaceMenuButton(item: item, space: name) { pick(item) }
                    }
                } label: {
                    HStack(spacing: Spacing.tight) {
                        SpaceName(name: name)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.turgaiMuted)
                    }
                    .contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
            } else {
                SpaceName(name: name)
            }
            SpaceDetail(archived: presentation.archived, people: presentation.people)
        }
    }
}

/// What a space's heading says under its name, when it tells something: that it's archived, and how
/// many people are in it.
private struct SpaceDetail: View {
    let archived: Bool
    let people: Int?

    var body: some View {
        switch (archived, people) {
        case (false, nil): EmptyView()
        case (true, nil): Text("Archived").font(.callout).foregroundStyle(Color.turgaiMuted)
        case (false, let people?): Text("\(people) people").font(.callout).foregroundStyle(Color.turgaiMuted)
        case (true, let people?):
            Text("Archived · \(people) people").font(.callout).foregroundStyle(Color.turgaiMuted)
        }
    }
}

/// A space's menu item, as its menu words it, for the space called `space`.
private struct SpaceMenuButton: View {
    let item: SidebarFeature.SpaceMenuItem
    let space: String
    let pick: () -> Void

    var body: some View {
        switch item {
        case .invite: Button("Invite People…", action: pick)
        case .bots: Button("Bots…", action: pick)
        case .connections: Button("Connections…", action: pick)
        case .rename: Button("Rename “\(space)”…", action: pick)
        case .archive: Button("Archive “\(space)”…", action: pick)
        case .unarchive: Button("Unarchive", action: pick)
        }
    }
}

/// A space's name, as its heading sets it.
private struct SpaceName: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.largeTitle.weight(.heavy).width(.condensed))
            .lineLimit(1)
            .foregroundStyle(Color.turgaiInk)
    }
}

extension Font {
    /// Every glyph the left panel draws as a button of its own, in one voice: the sidebar's, a space
    /// made or joined, and every space. A section's buttons speak in its label's.
    package static var panelGlyph: Font { .title3.weight(.regular) }
}

/// The spaces on a rail, and with them `railFoot`, ruled off from the shown space's column: the
/// left section. Down its left side where there's room, as on a Mac or an iPad; along its foot,
/// in reach of a thumb, where there isn't, as on a phone.
@ViewAction(for: SidebarFeature.self)
package struct SpacesPanel<RailFoot: View>: View {
    package let store: StoreOf<SidebarFeature>
    /// Which way the rail runs: down the panel's side, or across its foot.
    let rail: Axis
    let pages: StoreOf<PagesFeature>
    let openConversation: (ConversationID) -> Void
    let openPage: (PageAddress) -> Void
    /// Opens a page in a window of its own, where the app has windows.
    let openPageInWindow: ((PageAddress) -> Void)?
    let railFoot: RailFoot

    package init(
        store: StoreOf<SidebarFeature>, pages: StoreOf<PagesFeature>, rail: Axis = .vertical,
        openConversation: @escaping (ConversationID) -> Void, openPage: @escaping (PageAddress) -> Void,
        openPageInWindow: ((PageAddress) -> Void)? = nil, @ViewBuilder railFoot: () -> RailFoot
    ) {
        self.store = store
        self.rail = rail
        self.pages = pages
        self.openConversation = openConversation
        self.openPage = openPage
        self.openPageInWindow = openPageInWindow
        self.railFoot = railFoot()
    }

    package var body: some View {
        let column = SpaceColumn(
            presentation: store.column,
            actions: .init(
                menuPicked: { send(.spaceMenuPicked($0)) },
                conversations: .init(
                    open: openConversation, start: { send(.newConversationTapped) },
                    menuPicked: { send(.conversationMenuPicked($0, $1)) })),
            pages: { PageTiles(store: pages, open: openPage, openInWindow: openPageInWindow) },
            tasks: { TasksSection(store: store.scope(\.tasks, action: \.tasks)) })
        let railActions = SpaceRail.Actions(
            switchTo: { send(.spaceSwitched($0)) }, add: { send(.addSpaceTapped) },
            all: { send(.spacesTapped) })
        switch rail {
        case .vertical:
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    SpaceRail(choices: store.spaceChoices, actions: railActions, axis: .vertical)
                    railFoot.padding(.bottom, Spacing.medium)
                }
                Rectangle().fill(Color.turgaiInk.opacity(0.15)).frame(width: 1).padding(.vertical, Spacing.small)
                column
            }
        case .horizontal:
            // What's listed scrolls under the rail, which floats over it on glass, as the system's
            // own tab bars do.
            column.safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: Spacing.small) {
                    SpaceRail(choices: store.spaceChoices, actions: railActions, axis: .horizontal)
                    railFoot.padding(.trailing, Spacing.medium)
                }
                .clipShape(.capsule)
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(.horizontal, Spacing.large)
                .padding(.bottom, Spacing.small)
            }
        }
    }
}

extension SpacesPanel where RailFoot == EmptyView {
    /// With nothing under the rail.
    package init(
        store: StoreOf<SidebarFeature>, pages: StoreOf<PagesFeature>,
        openConversation: @escaping (ConversationID) -> Void, openPage: @escaping (PageAddress) -> Void,
        openPageInWindow: ((PageAddress) -> Void)? = nil
    ) {
        self.init(
            store: store, pages: pages, openConversation: openConversation, openPage: openPage,
            openPageInWindow: openPageInWindow
        ) {
            EmptyView()
        }
    }
}

/// The shown space's column: its heading, whose menu acts on it; its pages, as small widgets; and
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
            SpaceHeading(presentation: presentation.heading, pick: actions.menuPicked)
                .frame(maxWidth: .infinity, alignment: .leading)
                // On the conversations' names' edge: the list's 8 and a line's 10.
                .padding(.leading, Spacing.large)
                .padding(.trailing, Spacing.small)
                .padding(.vertical, Spacing.medium)
            // The column's head, ruled as the rail is: what's listed scrolls under it here.
            Rectangle().fill(Color.turgaiInk.opacity(0.15)).frame(height: 1)
            if let failure = presentation.failure {
                ScreenFailureView(failure, what: "Your conversations can't be read")
            } else {
                ConversationList(
                    presentation: presentation.conversations, actions: actions.conversations,
                    above: { pages }, below: { tasks })
            }
            if let problem = presentation.problem {
                Text(problem).font(.callout).foregroundStyle(Color.turgaiAccent).padding(Spacing.medium)
            }
        }
    }
}

/// What the shown space's column shows.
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
    fileprivate var column: SpaceColumnPresentation {
        let failure: ScreenFailure? = if case .failed(let failure) = lists { failure } else { nil }
        return .init(
            heading: .init(
                name: shownSpaceName, archived: shownSpaceIsArchived, people: shownSpacePeople, menu: shownSpaceMenu),
            failure: failure,
            conversations: .init(
                headsConversations: headsConversations, spaceName: shownSpace?.name, canStart: canStartConversation,
                entries: Array(entries), hue: shownSpaceHue),
            problem: problem)
    }
}
