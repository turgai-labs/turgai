import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiModels

/// A space's bots, each with what can be done to it, or the bot form while one's written.
package struct SpaceBotsSheet: View {
    package let store: StoreOf<SidebarFeature.SpaceBots>
    package let done: () -> Void

    package var body: some View {
        let list = ListFormPresentation(addTitle: "Add Bot…", editing: store.form != nil, canSave: store.canSave)
        let actions = ListFormActions(
            add: { store.send(.addTapped) }, cancel: { store.send(.formCancelled) }, save: { store.send(.saveTapped) })
        SheetFrame(store.title, width: 440, close: done) {
            if let form = store.scope(\.form, action: \.form) {
                BotFields(store: form)
            } else {
                ForEach(store.bots) { bot in
                    SpaceBotRow(
                        bot: bot,
                        actions: .init(
                            change: { store.send(.changeTapped(bot)) }, makeMain: { store.send(.mainTapped(bot)) },
                            remove: { store.send(.removeTapped(bot)) })
                    )
                    .transition(.opacity)
                }
            }
            if let problem = store.problem {
                Text(problem).font(.callout).foregroundStyle(Color.turgaiAccent)
            }
        } buttons: {
            ListFormButtons(presentation: list, actions: actions, done: done)
        } actions: {
            ListFormBarActions(presentation: list, actions: actions)
        }
        // Bots come and go, and the form takes the list's place, smoothly.
        .animation(.smooth, value: store.bots.map(\.id))
        .animation(.smooth, value: store.form == nil)
    }
}

/// One of a space's bots: what it's called and runs on, and its menu.
private struct SpaceBotRow: View {
    struct Actions {
        let change: () -> Void
        let makeMain: () -> Void
        let remove: () -> Void
    }

    let bot: SpaceBot
    let actions: Actions

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(bot.isMain ? "\(bot.name) · main" : bot.name)
                Text("\(bot.provider.title) · \(bot.model)").font(.callout).foregroundStyle(Color.turgaiMuted)
            }
            Spacer()
            Menu("Actions") {
                Button("Change…", action: actions.change)
                Button("Make Main", action: actions.makeMain).disabled(bot.isMain)
                Button("Remove", role: .destructive, action: actions.remove).disabled(bot.isMain)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }
}
