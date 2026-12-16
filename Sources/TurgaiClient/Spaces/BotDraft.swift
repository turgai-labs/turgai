import ComposableArchitecture
import Foundation
import TurgaiModels

/// A bot as it's written: what it's called and told, and what thinks for it, the models of the
/// provider chosen asked for as it's chosen. A new space's first bot, a bot added to a space, or one
/// of its bots changed.
@Reducer
package struct BotDraft {
    package init() {}

    /// What the chosen provider offers, asked as the bot's model is chosen.
    package enum Models: Equatable {
        case notAsked
        case asking
        case found([String])
        case unavailable(String)
    }

    /// A saved bot being changed: where its key is kept, which is asked with when none is typed.
    package struct Saved: Equatable {
        package let space: SpaceID
        package let bot: BotID
        /// Its key: kept, and kept again when none is typed; or none.
        package let key: Key
    }

    /// A saved bot's key: kept, or none.
    package enum Key: Equatable, Sendable {
        case kept
        case none
    }

    /// How the model's given: picked from the provider's, or its name typed (Other…).
    package enum ModelEntry: Equatable, Sendable {
        case picked
        case typed
    }

    @ObservableState
    package struct State: Equatable {
        /// The bot it changes, when it changes one.
        package var saved: Saved?
        package var name = ""
        package var instructions = ""
        package var provider = ModelProvider.ollama
        package var address = ""
        package var apiKey = ""
        package var model = ""
        /// The window typed: empty is the model's own.
        package var contextWindow = ""
        package var models = Models.notAsked
        /// How the model's given: picked from the provider's, or typed, as Other… is picked.
        package var modelEntry = ModelEntry.picked

        /// What the model's menu picks: one the provider offers, or Other…, to type one.
        package enum ModelPick: Hashable {
            case listed(String)
            case other
        }

        /// A new bot.
        package init(name: String = "") {
            self.name = name
        }

        /// `bot`, one of `space`'s, as it's saved: to change.
        package init(changing bot: SpaceBot, in space: SpaceID) {
            saved = Saved(space: space, bot: bot.id, key: bot.hasKey ? .kept : .none)
            name = bot.name
            instructions = bot.instructions
            provider = bot.provider
            address = bot.address ?? ""
            model = bot.model
            contextWindow = bot.contextWindow.map(String.init) ?? ""
        }

        package var canSave: Bool {
            !trimmed(name).isEmpty && !trimmed(model).isEmpty
                && (contextWindow.isEmpty || Int(contextWindow).map { $0 > 0 } == true)
        }
        /// A server's address, for a provider whose models run on one.
        package var asksAddress: Bool { provider.kind == .server }
        /// What an empty address means.
        package var addressPrompt: String { provider == .ollama ? "localhost:11434" : "https://…" }
        /// A key, for a provider that may ask for one.
        package var asksKey: Bool { provider.kind != .local }
        /// What an empty key means.
        package var keyPrompt: String {
            if saved?.key == .kept { "Saved" } else if provider == .ollama { "Optional" } else { "Required" }
        }
        /// A window, which is yours to choose on a server of your own.
        package var asksWindow: Bool { provider.kind == .server }
        /// The models the provider was found to offer, to pick from.
        package var suggestedModels: [String] { if case .found(let models) = models { models } else { [] } }
        /// The model as its menu picks it: one the provider offers, or Other…, when it's typed.
        package var modelPick: ModelPick {
            get { modelEntry == .picked && suggestedModels.contains(model) ? .listed(model) : .other }
            set {
                switch newValue {
                case .listed(let picked):
                    model = picked
                    modelEntry = .picked
                case .other:
                    modelEntry = .typed
                }
            }
        }
        /// The model's name is typed: the provider offers none to pick, or Other… is picked.
        package var typesModelName: Bool { suggestedModels.isEmpty || modelPick == .other }
        /// What the typed model's field is called: its name, beside the provider's list, or the model.
        package var modelFieldLabel: String { suggestedModels.isEmpty ? "Model" : "Model Name" }
        /// What asking the provider says, while it's asked or when it couldn't be.
        package var modelsNote: String? {
            switch models {
            case .asking: "Asking \(provider.title) for its models…"
            case .unavailable(let why): why
            case .notAsked, .found: nil
            }
        }

        /// The provider asked for its models with what's chosen so far: with the saved bot's key
        /// when none is typed.
        package var modelsRequest: ModelsRequest {
            ModelsRequest(
                provider: provider, address: written(address), apiKey: written(apiKey), botID: saved?.bot,
                spaceID: saved?.space)
        }

        /// The bot, as it's written: its saved key kept when none is typed.
        package var configuration: BotConfiguration {
            BotConfiguration(
                name: trimmed(name), instructions: trimmed(instructions),
                model: ModelChoice(
                    provider: provider, address: asksAddress ? written(address) : nil,
                    apiKey: asksKey ? written(apiKey) : nil, model: trimmed(model),
                    contextWindow: asksWindow ? Int(contextWindow) : nil))
        }

        private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        private func written(_ text: String) -> String? { trimmed(text).isEmpty ? nil : trimmed(text) }
    }

    package enum Action: BindableAction {
        case binding(BindingAction<State>)
        /// Shown: the provider is asked for its models, unless it was.
        case shown
        case modelsAnswered(ModelsAnswer)
    }

    private enum CancelID { case models }

    @Dependency(\.httpClient) package var httpClient
    @Dependency(\.continuousClock) package var clock

    package var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding(\.provider), .binding(\.address), .binding(\.apiKey):
                return askModels(&state, after: .milliseconds(400))

            case .binding:
                return .none

            case .shown:
                return state.models == .notAsked ? askModels(&state, after: .zero) : .none

            case .modelsAnswered(let answer):
                switch answer {
                case .found(let models):
                    state.models = .found(models)
                    // None picked yet: the provider's first.
                    if state.model.isEmpty, let first = models.first { state.model = first }
                case .unavailable(let why): state.models = .unavailable(why)
                }
                return .none
            }
        }
    }

    /// The provider asked for its models, once what's chosen has settled for `wait`: an ask still
    /// waiting gives way to this one.
    private func askModels(_ state: inout State, after wait: Duration) -> Effect<Action> {
        state.models = .asking
        return .run { [asked = state.modelsRequest] send in
            try await clock.sleep(for: wait)
            do {
                await send(.modelsAnswered(try await httpClient.models(asked)))
            } catch {
                await send(.modelsAnswered(.unavailable("Couldn't ask the provider for its models.")))
            }
        }
        .cancellable(id: CancelID.models, cancelInFlight: true)
    }
}
