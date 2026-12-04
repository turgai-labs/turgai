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
extension ScreenPictures {
    /// The app's screens, each the screen it shows signed in, from a state written here: drawn in the
    /// host's window at each window size, the system arranging it as it does for that size.
    @MainActor
    @Suite(.snapshots(record: .missing), .enabled(if: Picture.drawsInApp))
    struct SpaceScreenTests {
        /// The spaces and their latest conversation: beside each other where there's room; where the
        /// window is narrow, one over the other, the spaces on top, or the conversation.
        @Test
        func theSpaces() async throws {
            try await Picture.assertScreen(hue: Sample.hue) { SpacesScreen(store: try Sample.app()) }
            try await Picture.assertScreen(hue: Sample.hue, sizes: [.narrow], showing: "conversation") {
                SpacesScreen(store: try Sample.app { $0.compactColumn = .detail })
            }
        }

        // Before anyone's signed in: the card on its field, centred, as both apps show it.

        /// Choosing the server to talk to.
        @Test
        func choosingAServer() async throws {
            try await card(.address) { _ in }
        }

        /// Signing in.
        @Test
        func signingIn() async throws {
            try await card(.login) { $0.username = "jamie" }
        }

        /// Signing up: an account made, then signed in to.
        @Test
        func signingUp() async throws {
            try await card(.login) { $0.mode = .register }
        }

        /// The card showing `card`, its sign-in form as `change` writes it, at every window size.
        private func card(
            _ card: AppFeature.Card, testName: String = #function, _ change: (inout AppFeature.LoginForm) -> Void
        ) async throws {
            var login = AppFeature.LoginForm()
            change(&login)
            let written = login
            try await Picture.assertScreen(hue: Sample.hue, testName: testName) {
                ZStack {
                    ColorField()
                    ScreenCentre {
                        CardView(
                            address: .constant(""), login: .constant(written),
                            presentation: .init(card: card, addressNotice: nil, canConnect: false),
                            actions: .init(
                                connect: {}, openSetup: {}, changeServer: {}, submit: {}, switchMode: { _ in }))
                    }
                }
            }
        }

        // What opens over the spaces as a sheet: each sheet's view itself, drawn in a narrow window,
        // as a phone shows it, filling the screen.

        /// A task's info.
        @Test
        func aTask() async throws {
            try await sheet { ClosingSheet(close: {}) { TaskInfoView(task: Sample.plan) { _ in } } }
        }

        /// The account: who they are, and what's remembered about them.
        @Test
        func theProfile() async throws {
            try await sheet {
                let app = try Sample.app { $0.profile.memory = .read(Sample.memory) }
                return ClosingSheet(close: {}) { ProfileView(store: app.scope(\.profile, action: \.profile)) }
            }
        }

        /// Every space, to find one and show it.
        @Test
        func everySpace() async throws {
            try await sheet {
                ClosingSheet(close: {}) {
                    SpacesChooser(
                        store: Store(initialState: SidebarFeature.ChoosingSpace.State()) {
                            SidebarFeature.ChoosingSpace()
                        },
                        sections: Sample.sidebar().spaceSections(matching: ""), pick: { _ in }, submit: {},
                        add: {})
                }
            }
        }

        /// A space's settings.
        @Test
        func aSpacesSettings() async throws {
            try await sheet {
                SpaceSettingsView(
                    store: Store(
                        initialState: SidebarFeature.SpaceSettings.State(
                            session: Sample.session, space: Sample.inkling,
                            items: [.rename, .invite, .bots, .connections, .archive], people: 3)
                    ) { SidebarFeature.SpaceSettings() }
                ) {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) {} }
                }
            }
        }

        /// Inviting people to a space, its link made.
        @Test
        func invitingPeople() async throws {
            try await sheet {
                ClosingSheet(close: {}) {
                    InvitePage(
                        store: Store(
                            initialState: SidebarFeature.Inviting.State(
                                session: Sample.session, space: Sample.inkling,
                                invite: .made(link: "https://turgai.example/join/7Hq2"))
                        ) { SidebarFeature.Inviting() })
                }
            }
        }

        /// A space's bots.
        @Test
        func aSpacesBots() async throws {
            try await sheet {
                ClosingSheet(close: {}) {
                    SpaceBotsPage(
                        store: Store(
                            initialState: SidebarFeature.SpaceBots.State(
                                session: Sample.session, space: Sample.inkling, bots: Sample.bots)
                        ) { SidebarFeature.SpaceBots() })
                }
            }
        }

        /// A space's connections, while it has none.
        @Test
        func aSpacesConnections() async throws {
            try await sheet {
                ClosingSheet(close: {}) {
                    SpaceConnectionsPage(
                        store: Store(
                            initialState: SidebarFeature.SpaceConnections.State(
                                session: Sample.session, space: Sample.inkling)
                        ) {
                            SidebarFeature.SpaceConnections()
                        })
                }
            }
        }

        /// Adding a space.
        @Test
        func addingASpace() async throws {
            try await sheet {
                AddSpaceSheet(
                    store: Store(initialState: SidebarFeature.AddSpace.State(session: Sample.session)) {
                        SidebarFeature.AddSpace()
                    },
                    cancel: {})
            }
        }

        /// Renaming a conversation.
        @Test
        func renaming() async throws {
            try await sheet {
                RenameSheet(
                    store: Store(
                        initialState: SidebarFeature.Renaming.State(
                            subject: .conversation(ConversationID(rawValue: "run"), in: Sample.inkling.id),
                            name: "Weekend run")
                    ) { SidebarFeature.Renaming() },
                    rename: {}, cancel: {})
            }
        }

        /// `make`'s sheet, in a narrow window.
        private func sheet(testName: String = #function, _ make: () throws -> some View) async throws {
            try await Picture.assertScreen(hue: Sample.hue, sizes: [.narrow], testName: testName, make)
        }
    }
}

/// What the screens are drawn from: a space someone uses, with what's in it.
enum Sample {
    /// The app signed in, showing the space with its pages and its latest conversation open, as
    /// `change` changes it. Its store runs the app's own reducer, which takes what the system sets as
    /// it lays the screen out, its column and what's pushed; its dependencies are the tests', so
    /// anything that reaches out is reported.
    @MainActor
    static func app(_ change: (inout AppFeature.State) -> Void = { _ in }) throws -> StoreOf<AppFeature> {
        var state = AppFeature.State(server: nil)
        state.sidebar = sidebar()
        state.chat = chat()
        state.pages = try pages()
        state.profile.me = .loaded(Me(id: "account-jamie", name: "Jamie"))
        change(&state)
        return Store(initialState: state) { AppFeature() }
    }

    /// The shown space's colour.
    static let hue = SpaceHue(name: inkling.name)

    /// Who's signed in, as the sheets that ask the server are given it.
    static let session = Session(
        server: .onThisMac, token: "token", expiresAt: Date(timeIntervalSince1970: 1_764_000_000))

    /// What's remembered about them: where they live, and their running, as a name over two.
    static let memory = MemorySummary(
        nodes: [
            .init(name: "home", said: "Munich", children: []),
            .init(
                name: "running", said: nil,
                children: [
                    .init(name: "pace", said: "about 6:00 a km", children: []),
                    .init(name: "days", said: "Saturdays and Wednesdays", children: []),
                ]),
        ], remembering: .on)

    /// The space's bots: its main one, and one for code.
    static let bots = [
        SpaceBot(
            id: BotID(rawValue: "main"), name: "Turgai", instructions: "", provider: .ollama, address: nil,
            hasKey: false, model: "gpt-oss:120b", contextWindow: nil, isMain: true),
        SpaceBot(
            id: BotID(rawValue: "code"), name: "Coder", instructions: "", provider: .openAI, address: nil,
            hasKey: true, model: "gpt-5", contextWindow: nil, isMain: false),
    ]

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
