import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// A bot's fields, as sections of the form they're in: its name; its instructions; where its model
/// runs and which, picked from what the provider offers or typed; and, for a server of your own,
/// how much the model reads.
package struct BotFields: View {
    @Bindable package var store: StoreOf<BotForm>

    package var body: some View {
        Section {
            LabeledContent("Name") {
                TextField("Name", text: $store.name, prompt: Text("Helper"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
            }
        }
        Section {
            TextField(
                "Instructions", text: $store.instructions, prompt: Text("What it does, and how it answers"),
                axis: .vertical
            )
            .labelsHidden()
            .lineLimit(4...10)
        } header: {
            Text("Instructions")
        }
        BotModelSection(
            form: store.state, provider: $store.provider, address: $store.address, apiKey: $store.apiKey,
            modelPick: $store.modelPick, model: $store.model)
        if store.asksWindow {
            Section {
                LabeledTextField("Context Window", text: $store.contextWindow, prompt: "Automatic")
            } header: {
                Text("Advanced")
            } footer: {
                Text("How much of the conversation the model reads, in tokens. Empty, the model's own.")
            }
        }
    }
}

/// Where a bot's model runs and which: its provider, the address and key it needs, and the model,
/// picked from what the provider offers or typed.
private struct BotModelSection: View {
    /// The form as it is: what the section shows.
    let form: BotForm.State
    @Binding var provider: ModelProvider
    @Binding var address: String
    @Binding var apiKey: String
    @Binding var modelPick: BotForm.State.ModelPick
    @Binding var model: String

    var body: some View {
        Section {
            Picker("Provider", selection: $provider) {
                ForEach(ModelProvider.allCases, id: \.self) { provider in Text(provider.title).tag(provider) }
            }
            .pickerStyle(.menu)
            if form.asksAddress {
                LabeledTextField("Address", text: $address, prompt: form.addressPrompt)
            }
            if form.asksKey {
                LabeledSecureField("API Key", text: $apiKey, prompt: form.keyPrompt)
            }
            if !form.suggestedModels.isEmpty {
                Picker("Model", selection: $modelPick) {
                    ForEach(form.suggestedModels, id: \.self) { model in
                        Text(model).tag(BotForm.State.ModelPick.listed(model))
                    }
                    Divider()
                    Text("Other…").tag(BotForm.State.ModelPick.other)
                }
                .pickerStyle(.menu)
            }
            if form.typesModelName {
                LabeledTextField(form.modelFieldLabel, text: $model, prompt: "Its name")
            }
        } header: {
            Text("Model")
        } footer: {
            ModelsStatus(asking: form.isAskingModels, note: form.modelsNote)
        }
    }
}

/// What asking the provider for its models says: a moment while it's asked, or why it couldn't be.
private struct ModelsStatus: View {
    let asking: Bool
    let note: String?

    var body: some View {
        if let note {
            Inline(.labelled) {
                if asking { ProgressView().controlSize(.small) }
                Text(note)
            }
        }
    }
}

/// A form's row: its label, and its value typed after it, as written, its prompt saying what an
/// empty one means.
package struct LabeledTextField: View {
    let label: String
    @Binding var text: String
    let prompt: String

    package init(_ label: String, text: Binding<String>, prompt: String) {
        self.label = label
        self._text = text
        self.prompt = prompt
    }

    package var body: some View {
        LabeledContent(label) {
            TextField(label, text: $text, prompt: Text(prompt))
                .typedVerbatim()
                .labelsHidden()
                .multilineTextAlignment(.trailing)
        }
    }
}

/// A form's row for a secret: its label, and its value hidden as it's typed after it, its prompt
/// saying what an empty one means.
package struct LabeledSecureField: View {
    let label: String
    @Binding var text: String
    let prompt: String

    package init(_ label: String, text: Binding<String>, prompt: String) {
        self.label = label
        self._text = text
        self.prompt = prompt
    }

    package var body: some View {
        LabeledContent(label) {
            SecureField(label, text: $text, prompt: Text(prompt))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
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
    let canConfirm: Bool
    let save: () -> Void
    @ViewBuilder let fields: Fields

    package init(
        title: String, error: String?, confirm: String, canConfirm: Bool, save: @escaping () -> Void,
        @ViewBuilder fields: () -> Fields
    ) {
        self.title = title
        self.error = error
        self.confirm = confirm
        self.canConfirm = canConfirm
        self.save = save
        self.fields = fields()
    }

    package var body: some View {
        Form {
            fields
            if let error { ErrorMessage(error) }
        }
        .formStyle(.grouped)
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button(confirm, action: save).disabled(!canConfirm) }
        }
    }
}
