import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiModels

/// The shown space's connections: each to change or remove; a Telegram bot added; the one being
/// written pushed over the list, saved or left with Back.
@ViewAction(for: SidebarFeature.SpaceConnections.self)
package struct SpaceConnectionsSheet: View {
    @Bindable package var store: StoreOf<SidebarFeature.SpaceConnections>
    package let done: () -> Void

    package var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(store.connections) { connection in
                        ConnectionRow(
                            connection: connection,
                            actions: .init(
                                change: { send(.changeTapped(connection)) },
                                remove: { send(.removeTapped(connection)) }))
                    }
                } footer: {
                    Text("A Telegram bot added here lets its chats talk to this space's main bot.")
                }
                Section {
                    Button("Add Telegram…", systemImage: "plus") { send(.addTapped) }
                }
                if store.editing == nil, let error = store.error { ErrorMessage(error) }
            }
            .formStyle(.grouped)
            .navigationTitle(store.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close, action: done) }
            }
            .navigationDestination(item: $store.scope(\.editing, action: \.editing)) { _ in ConnectionStep(store: store)
            }
            // Connections come and go smoothly.
            .animation(.smooth, value: store.connections.map(\.id))
        }
        .presentationSizing(.form)
    }
}

/// The connection being written: new or changed, and saving it; a page of its own, reading the list
/// it's saved to, so Save follows the connection as it's written.
@ViewAction(for: SidebarFeature.SpaceConnections.self)
private struct ConnectionStep: View {
    let store: StoreOf<SidebarFeature.SpaceConnections>

    var body: some View {
        Form {
            if let form = store.scope(\.editing, action: \.editing.presented) { ConnectionFields(form: form) }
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

/// A connection's label, whether it's on, its bot's token and the chats it takes.
private struct ConnectionFields: View {
    @Bindable var form: StoreOf<SidebarFeature.ConnectionForm>

    var body: some View {
        Section {
            LabeledTextField("Label", text: $form.label, prompt: "Family chat")
            Toggle("Connected", isOn: $form.enabled)
        }
        Section {
            LabeledTextField("Bot Token", text: $form.token, prompt: form.tokenPrompt, isSecure: true)
            LabeledTextField("Chats", text: $form.chatIDs, prompt: "Every chat")
        } header: {
            Text("Telegram")
        } footer: {
            Text("The token BotFather gave its bot. Chats are their ids, comma-separated.")
        }
    }
}

/// A connection of the space: its label and how it is; pressed, it's changed; its menu, or a swipe,
/// removes it.
private struct ConnectionRow: View {
    struct Actions {
        let change: () -> Void
        let remove: () -> Void
    }

    let connection: SpaceConnection
    let actions: Actions

    var body: some View {
        Button(action: actions.change) {
            LabeledContent {
                EmptyView()
            } label: {
                Text(connection.label)
                Text(connection.status)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Change it")
        .contextMenu {
            Button("Remove", role: .destructive, action: actions.remove)
        }
        .swipeActions {
            Button("Remove", role: .destructive, action: actions.remove)
        }
    }
}
