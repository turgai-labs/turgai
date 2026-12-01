import ComposableArchitecture
import Foundation
import SwiftUI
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
        Section {
            Picker("Provider", selection: $store.provider) {
                ForEach(ModelProvider.allCases, id: \.self) { provider in Text(provider.title).tag(provider) }
            }
            .pickerStyle(.menu)
            if store.asksAddress {
                LabeledTextField("Address", text: $store.address, prompt: store.addressPrompt)
            }
            if store.asksKey {
                LabeledTextField("API Key", text: $store.apiKey, prompt: store.keyPrompt, isSecure: true)
            }
            if !store.suggestedModels.isEmpty {
                Picker("Model", selection: $store.modelPick) {
                    ForEach(store.suggestedModels, id: \.self) { model in
                        Text(model).tag(BotForm.State.ModelPick.listed(model))
                    }
                    Divider()
                    Text("Other…").tag(BotForm.State.ModelPick.other)
                }
                .pickerStyle(.menu)
            }
            if store.typesModelName {
                LabeledTextField(
                    store.suggestedModels.isEmpty ? "Model" : "Model Name", text: $store.model, prompt: "Its name")
            }
        } header: {
            Text("Model")
        } footer: {
            ModelsStatus(asking: store.isAskingModels, note: store.modelsNote)
        }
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

/// What asking the provider for its models says: a moment while it's asked, or why it couldn't be.
private struct ModelsStatus: View {
    let asking: Bool
    let note: String?

    var body: some View {
        if let note {
            HStack(spacing: Spacing.small) {
                if asking { ProgressView().controlSize(.small) }
                Text(note)
            }
        }
    }
}

/// A form's row: its label, and its value typed after it, as written, its prompt saying what an
/// empty one means; hidden as it's typed, for a secret.
package struct LabeledTextField: View {
    let label: String
    @Binding var text: String
    let prompt: String
    var isSecure = false

    package init(_ label: String, text: Binding<String>, prompt: String, isSecure: Bool = false) {
        self.label = label
        self._text = text
        self.prompt = prompt
        self.isSecure = isSecure
    }

    package var body: some View {
        LabeledContent(label) {
            Group {
                if isSecure {
                    SecureField(label, text: $text, prompt: Text(prompt))
                } else {
                    TextField(label, text: $text, prompt: Text(prompt)).typedVerbatim()
                }
            }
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
