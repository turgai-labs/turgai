import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// A bot's fields: its name; its instructions; where its model runs and which, picked from what the
/// provider offers or typed; and, for a server of your own, how much the model reads.
package struct BotFields: View {
    @Bindable package var store: StoreOf<BotDraft>

    package var body: some View {
        Column(.items) {
            LabelledField("Name") { TextField("Name", text: $store.name, prompt: Text("Helper")) }
            LabelledField("Instructions") {
                TextField(
                    "Instructions", text: $store.instructions, prompt: Text("What it does, and how it answers"),
                    axis: .vertical
                )
                .lineLimit(4...10)
            }
            BotModelFields(
                form: store.state, provider: $store.provider, address: $store.address, apiKey: $store.apiKey,
                modelPick: $store.modelPick, model: $store.model)
            if store.asksWindow {
                LabelledField(
                    "Context Window",
                    note: "How much of the conversation the model reads, in tokens. Empty, the model's own."
                ) {
                    TextField("Context Window", text: $store.contextWindow, prompt: Text("Automatic")).typedVerbatim()
                }
            }
        }
    }
}

/// Where a bot's model runs and which: its provider, the address and key it needs, and the model,
/// picked from what the provider offers or typed; under them, what asking the provider says.
private struct BotModelFields: View {
    /// The form as it is: what the fields show.
    let form: BotDraft.State
    @Binding var provider: ModelProvider
    @Binding var address: String
    @Binding var apiKey: String
    @Binding var modelPick: BotDraft.State.ModelPick
    @Binding var model: String

    var body: some View {
        LabelledField("Provider") {
            Picker("Provider", selection: $provider) {
                ForEach(ModelProvider.allCases, id: \.self) { provider in Text(provider.title).tag(provider) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
        if form.asksAddress {
            LabelledField("Address") {
                TextField("Address", text: $address, prompt: Text(form.addressPrompt)).typedVerbatim()
            }
        }
        if form.asksKey {
            LabelledField("API Key") { SecureField("API Key", text: $apiKey, prompt: Text(form.keyPrompt)) }
        }
        if !form.suggestedModels.isEmpty {
            LabelledField("Model") {
                Picker("Model", selection: $modelPick) {
                    ForEach(form.suggestedModels, id: \.self) { model in
                        Text(model).tag(BotDraft.State.ModelPick.listed(model))
                    }
                    Divider()
                    Text("Other…").tag(BotDraft.State.ModelPick.other)
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }
        }
        if form.typesModelName {
            LabelledField(form.modelFieldLabel) {
                TextField(form.modelFieldLabel, text: $model, prompt: Text("Its name")).typedVerbatim()
            }
        }
        ModelsStatus(models: form.models, note: form.modelsNote)
    }
}

/// What asking the provider for its models says: a moment while it's asked, or why it couldn't be.
private struct ModelsStatus: View {
    /// The provider's models, as they're asked for.
    let models: BotDraft.Models
    let note: String?

    var body: some View {
        if let note {
            Inline(.labelled) {
                if case .asking = models { ProgressView().controlSize(.small) }
                Text(note).font(.support).foregroundStyle(.secondary)
            }
        }
    }
}

extension ModelProvider {
    /// What the bot form calls it.
    package var title: String {
        switch self {
        case .appleSystem: "Apple (On Device)"
        case .ollama: "Ollama"
        case .openAICompatible: "OpenAI-Compatible"
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic"
        case .gemini: "Gemini"
        }
    }
}

/// A form pushed to add or change something: `fields`, why saving didn't work when it didn't, and
/// the button that saves it, `confirm`, while it can.
package struct FormStep<Fields: View>: View {
    let title: String
    let error: String?
    let confirm: String
    /// Whether what's written can be saved.
    let readiness: Readiness
    let save: () -> Void
    @ViewBuilder let fields: Fields

    package init(
        title: String, error: String?, confirm: String, readiness: Readiness, save: @escaping () -> Void,
        @ViewBuilder fields: () -> Fields
    ) {
        self.title = title
        self.error = error
        self.confirm = confirm
        self.readiness = readiness
        self.save = save
        self.fields = fields()
    }

    package var body: some View {
        ScreenColumn {
            Column(.groups) {
                fields
                if let error { ProblemText(error) }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button(confirm, action: save).disabled(readiness == .notYet) }
        }
    }
}
