import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// Where a task's info opens, as its app has it: over the tasks, as theirs; or elsewhere, as the app
/// opens it, in a window of its own.
package enum TaskOpening {
    case overTheTasks
    case elsewhere((TaskListing.ID) -> Void)
}

/// The shown space's tasks under its conversations, while it has some: their heading, which folds
/// them away, and each task, its info opening as it's tapped, its menu changing it.
@ViewAction(for: TasksFeature.self)
package struct TasksSection: View {
    package let store: StoreOf<TasksFeature>
    /// Where a task's info opens.
    let opening: TaskOpening

    package init(store: StoreOf<TasksFeature>, opening: TaskOpening) {
        self.store = store
        self.opening = opening
    }

    package var body: some View {
        Group {
            if !store.rows.isEmpty {
                SectionTitle("Tasks") {
                    FoldButton(collapsed: store.collapsed) {
                        withAnimation(.smooth(duration: 0.25)) { _ = send(.headingTapped) }
                    }
                }
                .transition(.opacity)
                if !store.collapsed {
                    // Each a row of the column's own lazy stack: only those in view are built.
                    RowList(store.scope(\.rows, action: \.rows), column: .atEdge) { item in
                        TaskItemView(store: item) { open(item.id) }
                    }
                }
            }
        }
        // A task coming, going or moving up fades and moves into its place.
        .animation(.smooth(duration: 0.25), value: store.rows.ids)
    }

    /// The task `id`'s info opened, where it opens.
    private func open(_ id: TaskListing.ID) {
        switch opening {
        case .overTheTasks: send(.infoOpened(id))
        case .elsewhere(let open): open(id)
        }
    }
}

/// `content`, with a task's info opening over it, as a sheet of its own where its app shows it so:
/// around the lazy rows it's opened from, so it's always there to open.
package struct TaskInfoSheet<Content: View>: View {
    @Bindable package var store: StoreOf<TasksFeature>
    let content: Content

    package init(store: StoreOf<TasksFeature>, @ViewBuilder content: () -> Content) {
        self.store = store
        self.content = content()
    }

    package var body: some View {
        content.sheet(item: $store.scope(\.info, action: \.info)) { (info: StoreOf<TaskInfo>) in
            ClosingSheet(close: { store.send(.info(.dismiss)) }) { TaskInfoPage(store: info) }
        }
    }
}

/// A task's info, opened over the tasks: what's picked there is done to it.
@ViewAction(for: TaskInfo.self)
package struct TaskInfoPage: View {
    package let store: StoreOf<TaskInfo>

    package init(store: StoreOf<TaskInfo>) {
        self.store = store
    }

    package var body: some View {
        TaskInfoView(task: store.row) { send(.picked($0)) }
    }
}

/// A task's info, in a window of its own: what's picked there is done to it.
@ViewAction(for: TaskItem.self)
package struct TaskWindowPage: View {
    package let store: StoreOf<TaskItem>

    package init(store: StoreOf<TaskItem>) {
        self.store = store
    }

    package var body: some View {
        TaskInfoView(task: store.row) { send(.picked($0)) }.navigationTitle(store.row.name)
    }
}

/// A task: pressed, its info opens beside it, pointing at it, a popover on a phone too; its menu
/// changes it.
@ViewAction(for: TaskItem.self)
private struct TaskItemView: View {
    let store: StoreOf<TaskItem>
    /// Its info opened, as its app opens it.
    let open: () -> Void

    var body: some View {
        TaskLine(task: store.row, open: open)
            .contextMenu {
                ForEach(store.row.commands) { (command: TasksFeature.Command) in
                    TaskMenuButton(command: command) { send(.picked(command)) }
                }
            }
    }
}

/// What a task is, as its page shows it: its name heading it, over what it does; when it's due and
/// where it's from; and, under that, what can be done to it.
package struct TaskInfoView: View {
    let task: TasksFeature.Row
    let pick: (TasksFeature.Command) -> Void

    package init(task: TasksFeature.Row, pick: @escaping (TasksFeature.Command) -> Void) {
        self.task = task
        self.pick = pick
    }

    package var body: some View {
        // Read, not changed: its name heading it; what it does; when it's due and where it's from;
        // what can be done to it, under that.
        ScreenColumn {
            if let does = task.does { Lede(does) }
            Column(.groups) {
                FactList([Fact("Due", task.due), Fact("From", task.from)])
                // What can be done to it, with it: under what it is.
                if !task.commands.isEmpty { TaskActions(commands: task.commands, pick: pick) }
            }
        }
        .navigationTitle(task.name)
        .largeTitle()
    }
}

/// What can be done to a task, on its page: each a glass button, side by side.
private struct TaskActions: View {
    let commands: [TasksFeature.Command]
    let pick: (TasksFeature.Command) -> Void

    var body: some View {
        Inline(.items) {
            ForEach(commands) { (command: TasksFeature.Command) in
                TaskMenuButton(command: command) { pick(command) }
            }
        }
        .buttonStyle(.glass)
        .controlSize(.large)
    }
}

/// A task's menu item, as its menu words it.
private struct TaskMenuButton: View {
    package let command: TasksFeature.Command
    package let pick: () -> Void

    package var body: some View {
        switch command {
        case .pause: Button("Pause", action: pick)
        case .resume: Button("Resume", action: pick)
        case .cancelSchedule, .cancelReminder: Button("Cancel", role: .destructive, action: pick).foregroundStyle(.red)
        }
    }
}

/// The tasks' fold, at the end of their title: its arrow down while they show, to the side while
/// they're folded away.
private struct FoldButton: View {
    let collapsed: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: "chevron.right").rotationEffect(.degrees(collapsed ? 0 : 90))
        }
        .buttonStyle(.plain)
        .help(collapsed ? "Show tasks" : "Hide tasks")
        .accessibilityLabel(collapsed ? "Show tasks" : "Hide tasks")
    }
}

/// A task, one item: what it's for, its handle as words, over when it's due; clicked, its info
/// opens.
private struct TaskLine: View {
    package let task: TasksFeature.Row
    let open: () -> Void

    package var body: some View {
        Button(action: open) { Row(task.name, detail: task.due) }
            .buttonStyle(.plain)
    }
}
