import ComposableArchitecture
import Foundation
import TurgaiModels

extension SpacesFeature {
    /// A space's integration written and saved: what it's called, whether it's on, the chats that
    /// reach it, and a token typed now. It saves what's written itself, says why when that fails,
    /// and tells whoever opened it once it's saved.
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
            /// The space it's in.
            package let space: SpaceID
            /// The integration it changes, when it changes one.
            package let saved: SpaceIntegration?
            package var label = ""
            /// Whether it's to run: on, or off.
            package var power = Power.off
            /// The chats that reach it, comma-separated: empty is every chat.
            package var chatIDs = ""
            /// A token typed now: empty keeps the saved one.
            package var token = ""
            /// Whether it's written, or being saved.
            package var progress = Progress.editing
            /// Why saving failed, when it did.
            package var error: String?

            /// A new integration in `space`, or `saved`, one of its integrations, changed.
            package init(in space: SpaceID, changing saved: SpaceIntegration? = nil) {
                self.space = space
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
            /// Whether what's written can be saved: once it's written, while nothing's being saved.
            package var readiness: Readiness { progress == .editing && canSave ? .ready : .notYet }
            /// What it does, as its title says: a new integration, or the one it changes.
            package var title: String { saved == nil ? "New Telegram Integration" : "Change Integration" }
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

        package enum Action: BindableAction, ViewAction {
            case binding(BindingAction<State>)
            /// Saving failed, and why.
            case failed(String)
            case delegate(Delegate)
            case view(View)

            package enum Delegate: Equatable {
                /// The integration is saved.
                case saved
            }

            @CasePathable
            package enum View {
                case saveTapped
            }
        }

        @Dependency(\.httpClient) package var httpClient

        package var body: some ReducerOf<Self> {
            BindingReducer()
            Reduce { state, action in
                switch action {
                case .binding, .delegate:
                    return .none

                case .view(.saveTapped):
                    guard state.readiness == .ready else { return .none }
                    state.progress = .sending
                    state.error = nil
                    return .run { [space = state.space, saved = state.saved, settings = state.settings] send in
                        do {
                            if let saved {
                                try await httpClient.changeIntegration(space, saved.id, settings)
                            } else {
                                try await httpClient.addIntegration(space, settings)
                            }
                            await send(.delegate(.saved))
                        } catch let refusal as ServerRefusal {
                            await send(.failed(refusal.error.message))
                        } catch {
                            await send(.failed("Couldn't save the integration."))
                        }
                    }

                case .failed(let why):
                    state.error = why
                    state.progress = .editing
                    return .none
                }
            }
        }
    }

    /// A space's integrations, as whoever may configure them sees them: each running or not, and why
    /// it stopped; one added or changed in the form it opens, which saves it; one removed.
    @Reducer
    package struct SpaceIntegrations {
        package init() {}

        @ObservableState
        package struct State: Equatable {
            package let space: SpaceSummary
            /// Its integrations, each with how it runs, as they are now: none until they're told.
            package var integrations: [SpaceIntegration] = []
            /// The integration being written, while one is.
            @Presents package var editing: IntegrationForm.State?
            /// What went wrong with its integrations, when something did.
            package var error: String?

            /// What its sheet is called.
            package var title: String { "Integrations" }
        }

        package enum Action: ViewAction {
            case editing(PresentationAction<IntegrationForm.Action>)
            case shown
            /// Its integrations as they are now: as it's shown, then each time they change.
            case told([SpaceIntegration])
            /// Something failed, and why.
            case failed(String)
            case view(View)

            @CasePathable
            package enum View {
                case addTapped
                case changeTapped(SpaceIntegration)
                case removeTapped(SpaceIntegration)
            }
        }

        @Dependency(\.httpClient) package var httpClient
        @Dependency(\.webSocketClient) package var webSocketClient

        package var body: some ReducerOf<Self> {
            Reduce { state, action in
                switch action {
                case .editing(.presented(.delegate(.saved))):
                    state.editing = nil
                    return .none
                case .editing:
                    return .none

                case .shown:
                    return follow(state.space.id)

                case .told(let integrations):
                    state.integrations = integrations
                    return .none

                case .view(.addTapped):
                    state.error = nil
                    state.editing = IntegrationForm.State(in: state.space.id)
                    return .none

                case .view(.changeTapped(let integration)):
                    state.error = nil
                    state.editing = IntegrationForm.State(in: state.space.id, changing: integration)
                    return .none

                case .view(.removeTapped(let integration)):
                    state.error = nil
                    return run(state, otherwise: "Couldn't remove the integration.") { space in
                        try await httpClient.removeIntegration(space, integration.id)
                    }

                case .failed(let why):
                    state.error = why
                    return .none
                }
            }
            .ifLet(\.$editing, action: \.editing) { IntegrationForm() }
        }

        /// `space`'s integrations followed while it's shown: as they are now, then each time they or
        /// how one runs changes.
        private func follow(_ space: SpaceID) -> Effect<Action> {
            .run { send in
                do throws(ScreenFailure) {
                    try await webSocketClient.following(.integrations(space: space)) { heard in
                        for await event in heard {
                            if case .integrations(space, let integrations) = event.payload {
                                await send(.told(integrations))
                            }
                        }
                    }
                } catch {
                    await send(.failed("Couldn't read the space's integrations."))
                }
            }
        }

        /// `change` made, which its integrations then say; why it failed when it did, the server's
        /// words when it says, `otherwise` when it doesn't.
        private func run(
            _ state: State, otherwise: String, _ change: @escaping @Sendable (SpaceID) async throws -> Void
        ) -> Effect<Action> {
            .run { [space = state.space.id] send in
                do {
                    try await change(space)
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
