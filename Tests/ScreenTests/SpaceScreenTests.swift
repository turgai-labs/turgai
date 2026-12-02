import ComposableArchitecture
import Mosaic
import SnapshotTesting
import SwiftUI
import Testing
import TurgaiDesign
import TurgaiModels

@testable import TurgaiClient

/// A space's screen as the apps draw it, from its features' state: its pages on their grid, its
/// conversations and its tasks. Each is checked against its recorded picture, plain and with its
/// measures shown, so a change to how it's arranged shows in the pictures before it ships.
@MainActor
@Suite(.snapshots(record: .missing))
struct SpaceScreenTests {
    /// A space's column, on a phone's screen: plain, measured, dark, and with large text.
    @Test
    func aSpacesColumn() throws {
        let sidebar = Store(initialState: Sample.sidebar()) { SidebarFeature() }
        let listed = try Sample.pages()
        let pages = Store(initialState: listed) { PagesFeature() }
        let column = SpaceList(
            store: sidebar, pages: pages, opening: SpaceOpening(conversation: { _ in }, page: { _ in }, task: { _ in }))
        Picture.assertScreen(column, hue: SpaceHue(name: Sample.inkling.name))
    }

    /// A task's page, pushed over the tasks: plain, measured, dark, and with large text.
    @Test
    func aTasksPage() {
        let page = NavigationStack { TaskInfoView(task: Sample.plan) { _ in } }
        Picture.assertScreen(page, hue: SpaceHue(name: Sample.inkling.name))
    }

    /// A conversation, on a phone: what was said, in runs, yours on the right; the field at its foot.
    @Test
    func aConversation() {
        let chat = Store(initialState: Sample.chat()) { ChatFeature() }
        let screen = NavigationStack { ChatView(title: "Weekend run", store: chat) }
        Picture.assertScreen(screen, hue: SpaceHue(name: Sample.inkling.name))
    }

    /// Every space, as its sheet lists them, on a phone's screen: plain, measured, dark, and with large text.
    @Test
    func everySpace() {
        let sidebar = Sample.sidebar()
        let choosing = Store(initialState: SidebarFeature.ChoosingSpace.State()) { SidebarFeature.ChoosingSpace() }
        let spaces = SpacesChooser(
            store: choosing, sections: sidebar.spaceSections(matching: ""), pick: { _ in }, submit: {}, add: {},
            closing: { ToolbarItem(placement: .cancellationAction) { Button(role: .close) {} } })
        Picture.assertScreen(spaces, hue: SpaceHue(name: Sample.inkling.name))
    }
}

/// What the screens are drawn from: a space someone uses, with what's in it.
enum Sample {
    static let inkling = SpaceSummary(
        id: SpaceID(rawValue: "inkling"), name: "Inkling",
        permissions: SpacePermissions(
            people: .manage, bots: .configure, requests: .runAny, tasks: .manage, connections: true,
            deleteConversations: true, configureSpace: true),
        status: .active)

    /// A conversation about a run: asked, answered in two messages, thanked.
    static func chat() -> ChatFeature.State {
        let start = Date(timeIntervalSince1970: 1_764_000_000)
        func id(_ number: UInt8) -> MessageID {
            MessageID(rawValue: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, number)))
        }
        var open = ChatFeature.OpenConversation(id: ConversationID(rawValue: "run"))
        open.history = .loaded(
            ChatFeature.History(
                messages: [
                    Message(id: id(1), role: .user, text: "Plan a 5k for Saturday morning?", at: start),
                    Message(
                        id: id(2), role: .assistant,
                        text: "Saturday at 8:00: an easy **5 km** loop by the river, warm up for ten minutes first.",
                        at: start + 30),
                    Message(id: id(3), role: .assistant, text: "It's on your workout page.", at: start + 40),
                    Message(id: id(4), role: .user, text: "Perfect, thanks!", at: start + 300),
                ], today: start))
        return ChatFeature.State(connection: .connected(botID: BotID(rawValue: "conversation")), open: open)
    }

    /// Their task: a weekly plan, from a chat's schedule.
    static let plan = TasksFeature.Row(
        TaskListing(
            id: TaskListing.ID(rawValue: "plan"), title: "weekly-workout-plan",
            does: "Generates next week's workout plan from how this week went, and posts it in the chat.",
            when: .repeating("every Sunday at 18:00 (Europe/Berlin)"), paused: false,
            kind: .schedule(in: TaskListing.Chat(rawValue: "tools"), named: "plan")),
        in: inkling.id)

    /// Their other spaces: one in use, one archived.
    static let others = [
        SpaceSummary(
            id: SpaceID(rawValue: "family"), name: "Family", permissions: inkling.permissions, status: .active),
        SpaceSummary(
            id: SpaceID(rawValue: "deepseek"), name: "Deepseek", permissions: inkling.permissions, status: .archived),
    ]

    /// The sidebar: the space shown, three conversations, one with something new, one open; a task;
    /// their other spaces.
    static func sidebar() -> SidebarFeature.State {
        var state = SidebarFeature.State()
        state.lists = .loaded(
            SidebarFeature.Lists(
                spaces: [inkling] + others,
                conversations: [
                    .init(
                        id: ConversationID(rawValue: "tools"), title: "Creating tools", spaceID: inkling.id, people: 3,
                        unread: true),
                    .init(id: ConversationID(rawValue: "run"), title: "Weekend run", spaceID: inkling.id, people: 1),
                    .init(id: ConversationID(rawValue: "dinner"), title: "Dinner plan", spaceID: inkling.id, people: 2),
                ]))
        state.shownSpaceID = inkling.id
        state.selected = ConversationID(rawValue: "run")
        state.tasks.rows = [TaskItem.State(row: plan)]
        return state
    }

    /// The space's pages: the weather, as a medium widget; a todo list and a workout plan, small.
    static func pages() throws -> PagesFeature.State {
        var state = PagesFeature.State(space: inkling.id)
        let weather = Mosaic.Widget.stack(
            try Stack(
                .vertical(alignment: .leading),
                [
                    .text(try Text("now", "1.8° · overcast", style: .title)),
                    .text(try Text("where", "Munich · wind 6.7 km/h", style: .caption, color: .secondary)),
                ]))
        let todo = Mosaic.Widget.stack(
            try Stack(
                .vertical(alignment: .leading),
                [
                    .text(try Text("open", "2 open", style: .title)),
                    .text(try Text("next", "Gym B · Sat run", style: .caption, color: .secondary)),
                ]))
        let workout = Mosaic.Widget.stack(
            try Stack(
                .vertical(alignment: .leading),
                [
                    .text(try Text("done", "2/4", style: .title)),
                    .text(try Text("today", "Run 1 done", style: .caption, color: .secondary)),
                ]))
        state.listing = .loaded([
            PageListing(
                id: MadeObjectID(rawValue: "weather"), title: "Weather", summary: nil, preview: .medium(weather)),
            PageListing(id: MadeObjectID(rawValue: "todo"), title: "Todo", summary: nil, preview: .small(todo)),
            PageListing(
                id: MadeObjectID(rawValue: "workout"), title: "Workout", summary: nil, preview: .small(workout)),
        ])
        return state
    }
}
