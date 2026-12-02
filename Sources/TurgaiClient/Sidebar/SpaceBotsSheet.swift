import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The shown space's bots: each to change, make its main one or remove; a new one added; the one
/// being written pushed over the list, saved or left with Back.
@ViewAction(for: SidebarFeature.SpaceBots.self)
package struct SpaceBotsPage: View {
    @Bindable package var store: StoreOf<SidebarFeature.SpaceBots>

    package init(store: StoreOf<SidebarFeature.SpaceBots>) {
        self.store = store
    }

    package var body: some View {
        BotsForm(
            bots: store.bots, error: store.editing == nil ? store.error : nil,
            actions: .init(
                change: { send(.changeTapped($0)) }, makeMain: { send(.mainTapped($0)) },
                remove: { send(.removeTapped($0)) }, add: { send(.addTapped) })
        )
        .navigationTitle(store.title)
        .navigationDestination(item: $store.scope(\.editing, action: \.editing)) { form in
            FormStep(
                title: store.formTitle, error: store.error, confirm: "Save", canConfirm: store.canSave,
                save: { send(.saveTapped) }
            ) { BotFields(store: form) }
        }
        // Bots come and go smoothly.
        .animation(.smooth, value: store.bots.map(\.id))
    }
}

/// SpaceBots, as a sheet of its own: its page, with ✕.
package struct SpaceBotsSheet: View {
    package let store: StoreOf<SidebarFeature.SpaceBots>
    package let done: () -> Void

    package init(store: StoreOf<SidebarFeature.SpaceBots>, done: @escaping () -> Void) {
        self.store = store
        self.done = done
    }

    package var body: some View {
        NavigationStack {
            SpaceBotsPage(store: store)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close, action: done) }
                }
        }
        .presentationSizing(.form)
    }
}

/// The bots' form: each a row, one added under them, and what went wrong last, while no bot's being
/// written.
private struct BotsForm: View {
    struct Actions {
        let change: (SpaceBot) -> Void
        let makeMain: (SpaceBot) -> Void
        let remove: (SpaceBot) -> Void
        let add: () -> Void
    }

    let bots: [SpaceBot]
    let error: String?
    let actions: Actions

    var body: some View {
        Form {
            BotsSection(bots: bots, change: actions.change, makeMain: actions.makeMain, remove: actions.remove)
            Section {
                Button("Add Bot…", systemImage: "plus", action: actions.add)
            }
            if let error { ErrorMessage(error) }
        }
        .formStyle(.grouped)
    }
}

/// The space's bots, each a row: pressed, it's changed; its menu or a swipe makes it the main one,
/// or removes it.
private struct BotsSection: View {
    let bots: [SpaceBot]
    let change: (SpaceBot) -> Void
    let makeMain: (SpaceBot) -> Void
    let remove: (SpaceBot) -> Void

    var body: some View {
        Section {
            ForEach(bots) { bot in
                SpaceBotRow(
                    bot: bot,
                    actions: .init(change: { change(bot) }, makeMain: { makeMain(bot) }, remove: { remove(bot) }))
            }
        }
    }
}

/// A bot of the space: its name, where it runs and its model, and whether it's the main one; pressed,
/// it's changed; its menu, or a swipe, makes it the main one or removes it.
private struct SpaceBotRow: View {
    struct Actions {
        let change: () -> Void
        let makeMain: () -> Void
        let remove: () -> Void
    }

    let bot: SpaceBot
    let actions: Actions

    var body: some View {
        Button(action: actions.change) {
            LabeledContent {
                if bot.isMain { Text("Main") }
            } label: {
                Text(bot.name)
                Text("\(bot.provider.title) · \(bot.model)")
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Change it")
        .contextMenu {
            Button("Make Main", action: actions.makeMain).disabled(bot.isMain)
            Button("Remove", role: .destructive, action: actions.remove).disabled(bot.isMain)
        }
        .swipeActions {
            if !bot.isMain {
                Button("Remove", role: .destructive, action: actions.remove)
                Button("Make Main", action: actions.makeMain)
            }
        }
    }
}
