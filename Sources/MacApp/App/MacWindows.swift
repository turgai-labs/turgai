import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiDesign
import TurgaiModels

/// Every space, in a window of its own: found by its name, picked to show it in the main window,
/// which this window then closes for.
struct SpacesWindow: View {
    let sidebar: StoreOf<SidebarFeature>
    /// What's written to find one: this window's own.
    @State private var choosing = Store(initialState: SidebarFeature.ChoosingSpace.State()) {
        SidebarFeature.ChoosingSpace()
    }
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        SpacesChooser(
            store: choosing, sections: sidebar.state.spaceSections(matching: choosing.search),
            pick: { picked($0) },
            submit: { submitted() },
            add: { sidebar.send(.view(.addSpaceTapped)) },
            // A window closes itself.
            closing: { ToolbarItemGroup { EmptyView() } })
    }

    private func picked(_ space: SpaceID) {
        sidebar.send(.view(.spaceSwitched(space)))
        dismissWindow(id: WindowID.spaces)
    }

    private func submitted() {
        sidebar.send(.view(.spaceSearchSubmitted(choosing.search)))
        dismissWindow(id: WindowID.spaces)
    }
}

/// A task's info, in a window of its own: what's picked there is done to it; gone, the window says
/// so.
struct TaskWindow: View {
    let tasks: StoreOf<TasksFeature>
    let id: TaskListing.ID

    var body: some View {
        if let task = tasks.rows[id: id]?.row {
            TaskInfoView(task: task) { tasks.send(.rows(.element(id: id, action: .view(.picked($0))))) }
                .navigationTitle(task.name)
        } else {
            ContentUnavailableView("This task is gone", systemImage: "checkmark.circle")
        }
    }
}

/// A space's settings, in a window of its own, kept by the sidebar while it's open.
struct SpaceSettingsWindow: View {
    let sidebar: StoreOf<SidebarFeature>
    let id: SpaceID

    var body: some View {
        Group {
            if let settings = sidebar.scope(\.settingsWindows[id: id], action: \.settingsWindows[id: id]) {
                // A window closes itself.
                SpaceSettingsView(store: settings) { ToolbarItemGroup { EmptyView() } }
            }
        }
        .onAppear { sidebar.send(.view(.settingsWindowOpened(id))) }
        .onDisappear { sidebar.send(.view(.settingsWindowClosed(id))) }
    }
}
