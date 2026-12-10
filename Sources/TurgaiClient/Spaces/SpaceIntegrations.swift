import ComposableArchitecture
import Foundation
import TurgaiModels

extension SpacesFeature {
    /// An integration as it's written: what it's called, whether it's on, the chats that reach it,
    /// and a token typed now.
    @Reducer
    package struct IntegrationForm {
        package init() {}

        /// Whether an integration is to run.
        package enum Power: Equatable, Sendable {
            case on
            case off
        }

        @ObservableState
        package struct State: Equatable {
            /// The integration it changes, when it changes one.
            package let saved: SpaceIntegration?
            package var label = ""
            /// Whether it's to run: on, or off.
            package var power = Power.off
            /// The chats that reach it, comma-separated: empty is every chat.
            package var chatIDs = ""
            /// A token typed now: empty keeps the saved one.
            package var token = ""

            package init(changing saved: SpaceIntegration? = nil) {
                self.saved = saved
                guard let saved else { return }
                label = saved.label
                power = saved.enabled ? .on : .off
                switch saved.platform {
                case .telegram(let chats): chatIDs = chats.map(String.init).joined(separator: ", ")
                }
            }

            /// The chats written: none when one isn't a chat's id.
            package var chats: [Int64]? {
                let written = chatIDs.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                let chats = written.compactMap(Int64.init)
                return chats.count == written.count ? chats : nil
            }
            package var canSave: Bool { !label.trimmingCharacters(in: .whitespaces).isEmpty && chats != nil }
            /// What an empty token means.
            package var tokenPrompt: String { saved?.hasToken == true ? "Saved" : "Required" }

            /// The integration, as it's written.
            package var settings: IntegrationSettings {
                IntegrationSettings(
                    label: label.trimmingCharacters(in: .whitespaces), enabled: power == .on,
                    platform: .telegram(chatIDs: chats ?? []),
                    token: token.trimmingCharacters(in: .whitespaces).isEmpty ? nil : token)
            }
        }

        package enum Action: BindableAction {
            case binding(BindingAction<State>)
        }

        package var body: some ReducerOf<Self> {
            BindingReducer()
        }
    }

    /// A space's integrations, as whoever may configure them sees them: each running or not, and why
    /// it stopped; one added, one changed, one removed; the form open while one's written.
    @Reducer
    package struct SpaceIntegrations {
        package init() {}

        @ObservableState
        package struct State: Equatable {
            package let space: SpaceSummary
            package var integrations: [SpaceIntegration] = []
            /// The integration being written, while one is.
            @Presents package var editing: IntegrationForm.State?
            /// Whether an integration's written, or being saved.
            package var progress = Progress.editing
            /// What went wrong, when something did.
            package var error: String?

            /// Whether what's written can be saved: once it's written, while nothing's being saved.
            package var readiness: Readiness {
                progress == .editing && editing?.canSave == true ? .ready : .notYet
            }
            package var formTitle: String { editing?.saved == nil ? "New Telegram Integration" : "Change Integration" }
            /// What its sheet is called: the integration being written, or the space's integrations.
            package var title: String { "Integrations" }
        }

        package enum Action: ViewAction {
            case editing(PresentationAction<IntegrationForm.Action>)
            case shown
            case read([SpaceIntegration])
            case saved
            /// Something failed, and why.
            case failed(String)
            case view(View)

            @CasePathable
            package enum View {
                case addTapped
                case changeTapped(SpaceIntegration)
                case removeTapped(SpaceIntegration)
                case saveTapped
            }
        }

        @Dependency(\.server) package var server

        package var body: some ReducerOf<Self> {
            Reduce { state, action in
                switch action {
                case .editing(.dismiss):
                    state.error = nil
                    return .none
                case .editing:
                    return .none

                case .shown, .saved:
                    state.editing = nil
                    state.progress = .editing
                    return read(state)

                case .read(let integrations):
                    state.integrations = integrations
                    return .none

                case .view(.addTapped):
                    state.error = nil
                    state.editing = IntegrationForm.State()
                    return .none

                case .view(.changeTapped(let integration)):
                    state.error = nil
                    state.editing = IntegrationForm.State(changing: integration)
                    return .none

                case .view(.saveTapped):
                    guard state.readiness == .ready, let form = state.editing else { return .none }
                    state.progress = .sending
                    state.error = nil
                    let settings = form.settings
                    return run(state, otherwise: "Couldn't save the integration.") { space in
                        if let saved = form.saved {
                            try await server.changeIntegration(space, saved.id, settings)
                        } else {
                            try await server.addIntegration(space, settings)
                        }
                    }

                case .view(.removeTapped(let integration)):
                    state.error = nil
                    return run(state, otherwise: "Couldn't remove the integration.") { space in
                        try await server.removeIntegration(space, integration.id)
                    }

                case .failed(let why):
                    state.error = why
                    state.progress = .editing
                    return .none
                }
            }
            .ifLet(\.$editing, action: \.editing) { IntegrationForm() }
        }

        /// Its integrations read again.
        private func read(_ state: State) -> Effect<Action> {
            .run { [space = state.space.id] send in
                do {
                    await send(.read(try await server.integrations(space)))
                } catch {
                    await send(.failed("Couldn't read the space's integrations."))
                }
            }
        }

        /// `change` made, then its integrations read again; why it failed when it did, the server's
        /// words when it says, `otherwise` when it doesn't.
        private func run(
            _ state: State, otherwise: String, _ change: @escaping @Sendable (SpaceID) async throws -> Void
        ) -> Effect<Action> {
            .run { [space = state.space.id] send in
                do {
                    try await change(space)
                    await send(.saved)
                } catch let refusal as ServerRefusal {
                    await send(.failed(refusal.error.message))
                } catch {
                    await send(.failed(otherwise))
                }
            }
        }
    }
}

extension SpaceIntegration {
    /// Whether it runs, as its row says.
    package var status: String {
        if running { return "Telegram · running" }
        if let stopped { return "Telegram · stopped: \(stopped)" }
        if !enabled { return "Telegram · off" }
        return hasToken ? "Telegram · starting" : "Telegram · no token"
    }
}
