import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The shown space's connections: each to change or remove; a Telegram bot added; the one being
/// written pushed over the list, saved or left with Back.
@ViewAction(for: SidebarFeature.SpaceConnections.self)
package struct SpaceConnectionsPage: View {
    @Bindable package var store: StoreOf<SidebarFeature.SpaceConnections>

    package init(store: StoreOf<SidebarFeature.SpaceConnections>) {
        self.store = store
    }

    package var body: some View {
        ScreenColumn {
            Column(.groups) {
                Lede("A Telegram bot added here lets its chats talk to this space's main bot.")
                Column(.adjoining) {
                    RowList(store.connections, column: .atEdge) { (connection: SpaceConnection) in
                        ConnectionRow(connection: connection, actions: actions(for: connection))
                    }
                }
                if store.editing == nil, let error = store.error { ProblemText(error) }
                Inline(.items) {
                    Button("Add Telegram…", systemImage: "plus") { send(.addTapped) }.buttonStyle(.glass)
                }
            }
        }
        .navigationTitle(store.title)
        .navigationDestination(item: editing) { (form: StoreOf<SidebarFeature.ConnectionForm>) in
            FormStep(
                title: store.formTitle, error: store.error, confirm: "Save", canConfirm: store.canSave,
                save: { send(.saveTapped) }
            ) { ConnectionFields(form: form) }
        }
        // Connections come and go smoothly.
        .animation(.smooth, value: store.connections.map(\.id))
    }

    /// What a connection's row does.
    private func actions(for connection: SpaceConnection) -> ConnectionRow.Actions {
        ConnectionRow.Actions(
            change: { send(.changeTapped(connection)) }, remove: { send(.removeTapped(connection)) })
    }

    /// The connection being written, pushed over the list.
    private var editing: Binding<StoreOf<SidebarFeature.ConnectionForm>?> {
        $store.scope(\.editing, action: \.editing)
    }
}

/// A connection's label, whether it's on, its bot's token and the chats it takes.
private struct ConnectionFields: View {
    @Bindable var form: StoreOf<SidebarFeature.ConnectionForm>

    var body: some View {
        Column(.items) {
            LabelledField("Label") {
                TextField("Label", text: $form.label, prompt: Text("Family chat")).typedVerbatim()
            }
            Row("Connected") { Toggle("Connected", isOn: $form.enabled).labelsHidden() }
            LabelledField("Bot Token", note: "The token BotFather gave its bot.") {
                SecureField("Bot Token", text: $form.token, prompt: Text(form.tokenPrompt))
            }
            LabelledField("Chats", note: "Their ids, comma-separated.") {
                TextField("Chats", text: $form.chatIDs, prompt: Text("Every chat")).typedVerbatim()
            }
        }
    }
}

/// A connection of the space: its label and how it is; pressed, it's changed; its menu removes it.
private struct ConnectionRow: View {
    struct Actions {
        let change: () -> Void
        let remove: () -> Void
    }

    let connection: SpaceConnection
    let actions: Actions

    var body: some View {
        Button(action: actions.change) { Row(connection.label, detail: connection.status) }
            .buttonStyle(.plain)
            .accessibilityHint("Change it")
            .contextMenu {
                Button("Remove", role: .destructive, action: actions.remove)
            }
    }
}
