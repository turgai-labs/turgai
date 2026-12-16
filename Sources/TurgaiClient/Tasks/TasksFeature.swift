import ComposableArchitecture
import Foundation
import OSLog
import TurgaiModels

/// The shown space's tasks, under its conversations: what's due in it, followed as it changes while
/// it's shown, and what each one's menu does to it.
/// What the tasks list does that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "tasks")

@Reducer
package struct TasksFeature {
    package init() {}

    /// Whether a task runs as it's due, or is paused.
    package enum Run: Equatable, Sendable {
        case running
        case paused
    }

    /// Whether the tasks show under their heading, or are hidden under it, as a disclosure's
    /// content is.
    package enum Disclosure: Equatable, Sendable {
        case expanded
        case collapsed

        /// The other way: what tapping their heading makes it.
        var toggled: Disclosure {
            switch self {
            case .expanded: .collapsed
            case .collapsed: .expanded
            }
        }
    }

    /// A task, as the sidebar lists it: what it's for, when it's due, and whose it is.
    package struct Row: Equatable, Identifiable {
        package let id: TaskListing.ID
        package let title: String
        /// Its title as it's read: its handle's dashes spaces.
        package var name: String { title.replacingOccurrences(of: "-", with: " ") }
        /// When it's due, as its row says it: its date and time, or its schedule; and that it's paused.
        package var due: String {
            let when =
                switch self.when {
                case .once(let date):
                    date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
                case .repeating(let schedule): schedule
                }
            switch run {
            case .running: return when
            case .paused: return "Paused · \(when)"
            }
        }
        /// Where it's from, as its info says it.
        package var from: String {
            switch owner {
            case .schedule: "A chat's schedule"
            case .reminder: "A chat's reminder"
            case .object: "Its object's code"
            }
        }
        /// What it does when it's due, when it says.
        package let does: String?
        package let when: TaskListing.When
        /// Whether it runs as it's due, or is paused.
        package let run: Run
        package let owner: Owner

        /// What its menu offers: a schedule pauses or resumes, and cancels; a reminder cancels; an
        /// object's own changes only by its code.
        package var commands: [Command] {
            switch owner {
            case .schedule(let schedule):
                switch run {
                case .running: [.pause(schedule), .cancelSchedule(schedule)]
                case .paused: [.resume(schedule), .cancelSchedule(schedule)]
                }
            case .reminder(let reminder): [.cancelReminder(reminder)]
            case .object: []
            }
        }
    }

    /// Whose a task is: a chat's schedule or reminder, or an object's own.
    package enum Owner: Equatable {
        case schedule(Named)
        case reminder(Named)
        case object
    }

    /// A chat's schedule or reminder, by the name it's kept under there, in the space the chat is
    /// one of.
    package struct Named: Hashable {
        package let chat: TaskListing.Chat
        package let space: SpaceID
        package let name: String
    }

    /// What a task's menu does, to the schedule or reminder it names.
    package enum Command: Hashable, Identifiable {
        case pause(Named)
        case resume(Named)
        case cancelSchedule(Named)
        case cancelReminder(Named)

        package var id: Self { self }
    }

    @ObservableState
    package struct State: Equatable {
        /// The shown space's tasks.
        /// How far the shown space's tasks are loaded: empty with no space shown, or none in it.
        package var tasks: LoadingState<IdentifiedArrayOf<TaskItem.State>> = .empty
        /// The tasks, once they're loaded: none otherwise. Set, they're loaded, or empty with none.
        package var rows: IdentifiedArrayOf<TaskItem.State> {
            get { tasks.loaded ?? [] }
            set { tasks = newValue.isEmpty ? .empty : .loaded(newValue) }
        }
        /// The tasks folded away under their heading.
        /// Whether they show under their heading, or are hidden under it.
        package var disclosure = Disclosure.expanded
        /// The task whose info is pushed over the tasks, while one is.
        @Presents package var info: TaskInfo.State?
    }

    package enum Action: ViewAction {
        /// The tasks of the space `space` are listed, as they change; none while no space is shown.
        case follow(SpaceID?)
        case current([Row])
        /// The space's tasks couldn't be read, and why.
        case loadFailed(ScreenFailure)
        case kept(Row)
        case ended(TaskListing.ID)
        case rows(IdentifiedActionOf<TaskItem>)
        case info(PresentationAction<TaskInfo.Action>)
        case delegate(Delegate)

        package enum Delegate: Equatable {
            case failed(String)
        }
        case view(View)

        @CasePathable
        package enum View {
            case headingTapped
            /// A task's info opened, pushed over the tasks.
            case infoOpened(TaskListing.ID)
        }
    }

    private enum CancelID { case following }

    @Dependency(\.webSocketClient) package var webSocketClient

    package var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .follow(let space):
                guard let space else {
                    state.tasks = .empty
                    return .cancel(id: CancelID.following)
                }
                state.tasks = .loading
                return follow(space).cancellable(id: CancelID.following, cancelInFlight: true)
            case .view(.headingTapped):
                state.disclosure = state.disclosure.toggled
                return .none
            case .view(.infoOpened(let id)):
                guard let row = state.rows[id: id]?.row else { return .none }
                state.info = TaskInfo.State(row: row)
                return .none
            case .loadFailed(let why):
                state.tasks = .failed(why)
                return .none
            case .current(let rows):
                // Each row as it is now; one whose info is open keeps it open.
                state.rows = IdentifiedArray(
                    uniqueElements: rows.map { row in
                        var item = state.rows[id: row.id] ?? TaskItem.State(row: row)
                        item.row = row
                        return item
                    })
                // The info open says what its task is now, or closes, the task gone.
                if let open = state.info?.row.id {
                    state.info = rows.first { $0.id == open }.map(TaskInfo.State.init(row:))
                }
                return .none
            case .kept(let row):
                if state.rows[id: row.id] == nil {
                    state.rows.append(TaskItem.State(row: row))
                } else {
                    state.rows[id: row.id]?.row = row
                }
                if state.info?.row.id == row.id { state.info?.row = row }
                return .none
            case .ended(let id):
                state.rows.remove(id: id)
                if state.info?.row.id == id { state.info = nil }
                return .none
            case .rows(.element(_, .delegate(.picked(let command)))),
                .info(.presented(.delegate(.picked(let command)))):
                // What it changed comes as the task kept, or ended.
                return .run { send in
                    do {
                        try await webSocketClient.perform(command.ask)
                    } catch LiveSocketError.failed(let error) {
                        await send(.delegate(.failed(error.message)))
                    } catch {
                        await send(.delegate(.failed("Couldn't change the task.")))
                    }
                }
            case .rows, .info:
                return .none
            case .delegate:
                return .none
            }
        }
        .forEach(\.rows, action: \.rows) { TaskItem() }
        .ifLet(\.$info, action: \.info) { TaskInfo() }
    }

    /// `space`'s tasks: what they are, then each change, until it's cancelled; then they're left.
    private func follow(_ space: SpaceID) -> Effect<Action> {
        .run { send in
            do throws(ScreenFailure) {
                try await webSocketClient.following(.tasks(space: space)) { told in
                    for await event in told {
                        switch event.payload {
                        case .tasks(space, let tasks): await send(.current(tasks.map { Row($0, in: space) }))
                        case .taskKept(space, let task): await send(.kept(Row(task, in: space)))
                        case .taskEnded(space, let id): await send(.ended(id))
                        default: break
                        }
                    }
                }
            } catch {
                await send(.loadFailed(error))
            }
        }
    }
}

extension TasksFeature.Row {
    /// `listing`, one of `space`'s tasks, as the connection says it.
    package init(_ listing: TaskListing, in space: SpaceID) {
        let owner: TasksFeature.Owner =
            switch listing.kind {
            case .schedule(let chat, let name): .schedule(TasksFeature.Named(chat: chat, space: space, name: name))
            case .reminder(let chat, let name): .reminder(TasksFeature.Named(chat: chat, space: space, name: name))
            case .object: .object
            }
        self.init(
            id: listing.id, title: listing.title, does: listing.does, when: listing.when,
            run: listing.paused ? .paused : .running, owner: owner)
    }
}

extension TasksFeature.Command {
    /// What it asks the connection.
    package var ask: LiveRequest {
        switch self {
        case .pause(let schedule):
            .changeSchedule(in: schedule.chat, of: schedule.space, named: schedule.name, .pause)
        case .resume(let schedule):
            .changeSchedule(in: schedule.chat, of: schedule.space, named: schedule.name, .resume)
        case .cancelSchedule(let schedule):
            .changeSchedule(in: schedule.chat, of: schedule.space, named: schedule.name, .cancel)
        case .cancelReminder(let reminder): .cancelReminder(in: reminder.chat, of: reminder.space, named: reminder.name)
        }
    }
}

/// A task in the list: from its menu, or its info's window, it's paused, resumed or cancelled.
@Reducer
package struct TaskItem {
    package init() {}

    @ObservableState
    package struct State: Equatable, Identifiable {
        package var row: TasksFeature.Row

        package init(row: TasksFeature.Row) {
            self.row = row
        }

        package var id: TaskListing.ID { row.id }
    }

    package enum Action: ViewAction {
        case view(View)
        case delegate(Delegate)

        package enum View {
            case picked(TasksFeature.Command)
        }

        @CasePathable
        package enum Delegate: Equatable {
            /// Something to do to the task, picked from its menu or its info.
            case picked(TasksFeature.Command)
        }
    }

    package var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .view(.picked(let command)):
                return .send(.delegate(.picked(command)))
            case .delegate:
                return .none
            }
        }
    }
}

/// A task's info, pushed over the tasks: what's picked there is done to it, and the info closes.
@Reducer
package struct TaskInfo {
    package init() {}

    @ObservableState
    package struct State: Equatable {
        /// The task, as it is now.
        package var row: TasksFeature.Row

        package init(row: TasksFeature.Row) {
            self.row = row
        }
    }

    package enum Action: ViewAction {
        case view(View)
        case delegate(Delegate)

        package enum View {
            case picked(TasksFeature.Command)
        }

        @CasePathable
        package enum Delegate: Equatable {
            case picked(TasksFeature.Command)
        }
    }

    @Dependency(\.dismiss) var dismiss

    package var body: some ReducerOf<Self> {
        Reduce { _, action in
            switch action {
            case .view(.picked(let command)):
                return .run { send in
                    await send(.delegate(.picked(command)))
                    await dismiss()
                }
            case .delegate:
                return .none
            }
        }
    }
}
