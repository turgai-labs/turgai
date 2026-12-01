import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiModels

/// A space's connections, each with whether it runs, or the form while one's written.
package struct SpaceConnectionsSheet: View {
    @Bindable package var store: StoreOf<SidebarFeature.SpaceConnections>
    package let done: () -> Void

    package var body: some View {
        let list = ListFormPresentation(
            addTitle: "Add Telegram…", editing: store.form != nil, canSave: store.canSave)
        let actions = ListFormActions(
            add: { store.send(.addTapped) }, cancel: { store.send(.formCancelled) }, save: { store.send(.saveTapped) })
        SheetFrame(store.title, width: 440, close: done) {
            if let form = Binding($store.form) {
                ConnectionFields(form: form)
            } else {
                if store.connections.isEmpty {
                    Text("None yet: a Telegram bot added here lets its chats talk to this space's main bot.")
                        .foregroundStyle(Color.turgaiMuted)
                }
                ForEach(store.connections) { connection in
                    ConnectionRow(
                        connection: connection,
                        actions: .init(
                            change: { store.send(.changeTapped(connection)) },
                            remove: { store.send(.removeTapped(connection)) })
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
        // Connections come and go, and the form takes the list's place, smoothly.
        .animation(.smooth, value: store.connections.map(\.id))
        .animation(.smooth, value: store.form == nil)
    }
}

/// A connection's fields: what it's called, whether it's on, who reaches it, and its token.
private struct ConnectionFields: View {
    @Binding var form: SidebarFeature.SpaceConnections.Form

    var body: some View {
        SheetFields {
            TextField("Label", text: $form.label).typedVerbatim()
            Toggle("On", isOn: $form.enabled)
            SecureField("Bot token", text: $form.token, prompt: Text(form.tokenPrompt))
            TextField("Chats", text: $form.chatIDs, prompt: Text("Every chat")).typedVerbatim()
        }
    }
}

/// One of a space's connections: what it's called, whether it runs, and its menu.
private struct ConnectionRow: View {
    struct Actions {
        let change: () -> Void
        let remove: () -> Void
    }

    let connection: SpaceConnection
    let actions: Actions

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(connection.label)
                Text(connection.status).font(.callout).foregroundStyle(Color.turgaiMuted)
            }
            Spacer()
            Menu("Actions") {
                Button("Change…", action: actions.change)
                Button("Remove", role: .destructive, action: actions.remove)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }
}
