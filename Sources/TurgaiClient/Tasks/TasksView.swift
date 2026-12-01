import ComposableArchitecture
import SwiftUI
import TurgaiModels

/// The shown space's tasks under its conversations, while it has some: their heading, which folds
/// them away, and each task, its info opening beside it as it's clicked, its menu changing it.
@ViewAction(for: TasksFeature.self)
package struct TasksSection: View {
    package let store: StoreOf<TasksFeature>

    package var body: some View {
        Group {
            if !store.rows.isEmpty {
                TasksHeading(collapsed: store.collapsed) {
                    withAnimation(.smooth(duration: 0.25)) { _ = send(.headingTapped) }
                }
                .padding(.top, Spacing.page)
                .transition(.opacity)
                if !store.collapsed {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(store.scope(\.rows, action: \.rows)) { item in
                            TaskItemView(store: item).transition(.opacity)
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
        // A task coming, going or moving up fades and moves into its place.
        .animation(.smooth(duration: 0.25), value: store.rows.ids)
    }
}

/// A task: pressed, its info opens beside it, pointing at it, a popover on a phone too; its menu
/// changes it.
@ViewAction(for: TaskItem.self)
private struct TaskItemView: View {
    @Bindable var store: StoreOf<TaskItem>

    var body: some View {
        TaskLine(task: store.row) { send(.tapped) }
            .popover(item: $store.scope(\.info, action: \.info), arrowEdge: .trailing) { info in
                TaskInfoView(store: info, task: store.row).presentationCompactAdaptation(.popover)
            }
            .contextMenu {
                ForEach(store.row.commands) { (command: TasksFeature.Command) in
                    TaskMenuButton(command: command) { send(.picked(command)) }
                }
            }
    }
}

/// What a task is, as its info shows it: its name over what it does; when it's due and where it's
/// from; and what can be done to it.
@ViewAction(for: TaskInfo.self)
private struct TaskInfoView: View {
    @ScaledMetric(relativeTo: .body) private var width = Size.note
    let store: StoreOf<TaskInfo>
    let task: TasksFeature.Row

    package var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(task.title.replacingOccurrences(of: "-", with: " ")).font(.headline)
                if let does = task.does {
                    Text(does).foregroundStyle(Color.turgaiMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    Text("Due").foregroundStyle(Color.turgaiMuted)
                    TaskDue(when: task.when, paused: task.paused)
                }
                GridRow {
                    Text("From").foregroundStyle(Color.turgaiMuted)
                    TaskOwner(owner: task.owner)
                }
            }
            .font(.callout)
            if !task.commands.isEmpty {
                HStack {
                    Spacer(minLength: 0)
                    ForEach(task.commands) { (command: TasksFeature.Command) in
                        TaskMenuButton(command: command) { send(.picked(command)) }
                    }
                }
            }
        }
        .padding(Spacing.large)
        .frame(width: width, alignment: .leading)
    }
}

/// When a task is due, in full: its date, with the day and time, or what its schedule says; and that
/// it's paused, when it is.
private struct TaskDue: View {
    package let when: TaskListing.When
    package let paused: Bool

    package var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            switch when {
            case .once(let date):
                Text(date, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
            case .repeating(let schedule):
                Text(schedule)
            }
            if paused {
                Text("Paused").foregroundStyle(Color.turgaiMuted)
            }
        }
    }
}

/// Where a task is from: a chat's schedule or reminder, or its object's code.
private struct TaskOwner: View {
    package let owner: TasksFeature.Owner

    package var body: some View {
        switch owner {
        case .schedule: Text("A chat's schedule")
        case .reminder: Text("A chat's reminder")
        case .object: Text("Its object's code")
        }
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
        case .cancelSchedule, .cancelReminder: Button("Cancel", role: .destructive, action: pick)
        }
    }
}

/// Tasks, labelling the shown space's tasks under its conversations, and folding them away: its
/// arrow, at the end, shows while it's pointed at, or while they're folded, as a Mac sidebar's does.
private struct TasksHeading: View {
    package let collapsed: Bool
    package let toggle: () -> Void

    package var body: some View {
        Button(action: toggle) {
            HStack(spacing: Spacing.tight) {
                SectionLabel(title: "Tasks")
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.turgaiMuted)
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
            }
            .padding(.horizontal, Spacing.small)
            .padding(.bottom, Spacing.small)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(collapsed ? "Show tasks" : "Hide tasks")
        .accessibilityLabel(collapsed ? "Show tasks" : "Hide tasks")
    }
}

/// A task, one item: what it's for, its handle as words, over when it's due; clicked, its info
/// opens.
private struct TaskLine: View {
    @Environment(\.rowInset) private var rowInset
    package let task: TasksFeature.Row
    let open: () -> Void

    package var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(task.title.replacingOccurrences(of: "-", with: " ")).font(.body).lineLimit(1)
                    .foregroundStyle(Color.turgaiInk)
                HStack(spacing: Spacing.tight) {
                    if task.paused { Text("Paused ·") }
                    TaskWhen(when: task.when)
                }
                .font(.subheadline.monospacedDigit())
                .lineLimit(1)
                .foregroundStyle(Color.turgaiMuted)
            }
            .padding(.horizontal, Spacing.small)
            .padding(.vertical, rowInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// When a task is due: its date, with the day and time, or what its schedule says.
private struct TaskWhen: View {
    package let when: TaskListing.When

    package var body: some View {
        switch when {
        case .once(let date):
            Text(date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
        case .repeating(let schedule):
            Text(schedule)
        }
    }
}
