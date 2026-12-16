import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The shown space's integrations: each to change or remove; a Telegram bot added; the one being
/// written pushed over the list, saved or left with Back.
@ViewAction(for: SpacesFeature.SpaceIntegrations.self)
package struct SpaceIntegrationsPage: View {
    @Bindable package var store: StoreOf<SpacesFeature.SpaceIntegrations>

    package init(store: StoreOf<SpacesFeature.SpaceIntegrations>) {
        self.store = store
    }

    package var body: some View {
        ScreenColumn {
            Column(.groups) {
                Lede("A Telegram bot added here lets its chats talk to this space's main bot.")
                Column(.adjoining) {
                    RowList(store.integrations, column: .atEdge) { (integration: SpaceIntegration) in
                        IntegrationRow(integration: integration, actions: actions(for: integration))
                    }
                }
                if let error = store.error { ProblemText(error) }
                Inline(.items) {
                    Button("Add Telegram…", systemImage: "plus") { send(.addTapped) }.buttonStyle(.glass)
                }
            }
        }
        .navigationTitle(store.title)
        .navigationDestination(item: editing) { (form: StoreOf<SpacesFeature.IntegrationForm>) in
            IntegrationFormPage(store: form)
        }
        // Integrations come and go smoothly.
        .animation(.smooth, value: store.integrations.map(\.id))
    }

    /// What an integration's row does.
    private func actions(for integration: SpaceIntegration) -> IntegrationRow.Actions {
        IntegrationRow.Actions(
            change: { send(.changeTapped(integration)) }, remove: { send(.removeTapped(integration)) })
    }

    /// The integration being written, pushed over the list.
    private var editing: Binding<StoreOf<SpacesFeature.IntegrationForm>?> {
        $store.scope(\.editing, action: \.editing)
    }
}

/// A space's integration being written, pushed over its integrations: saved, while it can be, or left
/// with Back.
@ViewAction(for: SpacesFeature.IntegrationForm.self)
private struct IntegrationFormPage: View {
    let store: StoreOf<SpacesFeature.IntegrationForm>

    var body: some View {
        FormStep(
            title: store.title, error: store.error, confirm: "Save", readiness: store.readiness,
            save: { send(.saveTapped) }
        ) { IntegrationFields(form: store) }
    }
}

/// An integration's label, whether it's on, its bot's token and the chats it takes.
private struct IntegrationFields: View {
    @Bindable var form: StoreOf<SpacesFeature.IntegrationForm>

    /// Whether it's on, as a switch has it.
    private var power: Binding<Bool> {
        Binding { form.power == .on } set: { form.power = $0 ? .on : .off }
    }

    var body: some View {
        Column(.items) {
            LabelledField("Label") {
                TextField("Label", text: $form.label, prompt: Text("Family chat")).typedVerbatim()
            }
            Row("Connected") { Toggle("Connected", isOn: power).labelsHidden() }
            LabelledField("Bot Token", note: "The token BotFather gave its bot.") {
                SecureField("Bot Token", text: $form.token, prompt: Text(form.tokenPrompt))
            }
            LabelledField("Chats", note: "Their ids, comma-separated.") {
                TextField("Chats", text: $form.chatIDs, prompt: Text("Every chat")).typedVerbatim()
            }
        }
    }
}

/// An integration of the space: its label and how it is; pressed, it's changed; its menu removes it.
private struct IntegrationRow: View {
    struct Actions {
        let change: () -> Void
        let remove: () -> Void
    }

    let integration: SpaceIntegration
    let actions: Actions

    var body: some View {
        Button(action: actions.change) { Row(integration.label, detail: integration.status) }
            .buttonStyle(.plain)
            .accessibilityHint("Change it")
            .contextMenu {
                Button("Remove", role: .destructive, action: actions.remove)
            }
    }
}
