import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiModels

/// The shown space's bots: each to change, make its main one or remove; a new one added; the one
/// being written pushed over the list, saved or left with Back.
@ViewAction(for: SidebarFeature.SpaceBots.self)
package struct SpaceBotsSheet: View {
    @Bindable package var store: StoreOf<SidebarFeature.SpaceBots>
    package let done: () -> Void

    package var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(store.bots) { bot in
                        SpaceBotRow(
                            bot: bot,
                            actions: .init(
                                change: { send(.changeTapped(bot)) }, makeMain: { send(.mainTapped(bot)) },
                                remove: { send(.removeTapped(bot)) }))
                    }
                }
                Section {
                    Button("Add Bot…", systemImage: "plus") { send(.addTapped) }
                }
                if store.editing == nil, let error = store.error { ErrorMessage(error) }
            }
            .formStyle(.grouped)
            .navigationTitle(store.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close, action: done) }
            }
            .navigationDestination(item: $store.scope(\.editing, action: \.editing)) { _ in BotStep(store: store) }
            // Bots come and go smoothly.
            .animation(.smooth, value: store.bots.map(\.id))
        }
        .presentationSizing(.form)
    }
}

/// The bot being written: new or changed, and saving it; a page of its own, reading the list
/// it's saved to, so Save follows the bot as it's written.
@ViewAction(for: SidebarFeature.SpaceBots.self)
private struct BotStep: View {
    let store: StoreOf<SidebarFeature.SpaceBots>

    var body: some View {
        Form {
            if let form = store.scope(\.editing, action: \.editing.presented) { BotFields(store: form) }
            if let error = store.error { ErrorMessage(error) }
        }
        .formStyle(.grouped)
        .navigationTitle(store.formTitle)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { send(.saveTapped) }.disabled(!store.canSave)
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
