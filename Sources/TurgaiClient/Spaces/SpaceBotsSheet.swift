import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The shown space's bots: each to change, make its main one or remove; a new one added; the one
/// being written pushed over the list, saved or left with Back.
@ViewAction(for: SpacesFeature.SpaceBots.self)
package struct SpaceBotsPage: View {
    @Bindable package var store: StoreOf<SpacesFeature.SpaceBots>

    package init(store: StoreOf<SpacesFeature.SpaceBots>) {
        self.store = store
    }

    package var body: some View {
        BotsForm(bots: store.bots, error: store.error, actions: formActions)
            .navigationTitle(store.title)
            .navigationDestination(item: editing) { (form: StoreOf<BotForm>) in BotFormPage(store: form) }
            // Bots come and go smoothly.
            .animation(.smooth, value: store.bots.map(\.id))
    }

    /// What the bots' rows and their ＋ do.
    private var formActions: BotsForm.Actions {
        BotsForm.Actions(
            change: { send(.changeTapped($0)) }, makeMain: { send(.mainTapped($0)) },
            remove: { send(.removeTapped($0)) }, add: { send(.addTapped) })
    }

    /// The bot being written, pushed over the list.
    private var editing: Binding<StoreOf<BotForm>?> { $store.scope(\.editing, action: \.editing) }
}

/// A space's bot being written, pushed over its bots: saved, while it can be, or left with Back.
@ViewAction(for: BotForm.self)
package struct BotFormPage: View {
    package let store: StoreOf<BotForm>

    package init(store: StoreOf<BotForm>) {
        self.store = store
    }

    package var body: some View {
        FormStep(
            title: store.title, error: store.error, confirm: "Save", readiness: store.readiness,
            save: { send(.saveTapped) }
        ) { BotFields(store: store.scope(\.draft, action: \.draft)) }
    }
}

/// The bots' form: each a row, one added under them, and what went wrong last.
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
        ScreenColumn {
            Column(.groups) {
                Column(.adjoining) {
                    RowList(bots, column: .atEdge) { (bot: SpaceBot) in
                        SpaceBotRow(
                            bot: bot,
                            actions: .init(
                                change: { actions.change(bot) }, makeMain: { actions.makeMain(bot) },
                                remove: { actions.remove(bot) }))
                    }
                }
                if let error { ProblemText(error) }
                Inline(.items) { Button("Add Bot…", systemImage: "plus", action: actions.add).buttonStyle(.glass) }
            }
        }
    }
}

/// A bot of the space: its name, where it runs and its model, and whether it's the main one; pressed,
/// it's changed; its menu makes it the main one or removes it.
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
            Row(bot.name, detail: "\(bot.provider.title) · \(bot.model)") {
                if bot.isMain { Text("Main").font(.support) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Change it")
        .contextMenu {
            Button("Make Main", action: actions.makeMain).disabled(bot.isMain)
            Button("Remove", role: .destructive, action: actions.remove).disabled(bot.isMain)
        }
    }
}
