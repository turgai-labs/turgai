import ComposableArchitecture
import Foundation
import TurgaiModels

extension SidebarFeature {
    /// A connection as it's written: what it's called, whether it's on, the chats that reach it,
    /// and a token typed now.
    @Reducer
    package struct ConnectionForm {
        package init() {}

        @ObservableState
        package struct State: Equatable {
            /// The connection it changes, when it changes one.
            package let saved: SpaceConnection?
            package var label = ""
            package var enabled = false
            /// The chats that reach it, comma-separated: empty is every chat.
            package var chatIDs = ""
            /// A token typed now: empty keeps the saved one.
            package var token = ""

            package init(changing saved: SpaceConnection? = nil) {
                self.saved = saved
                guard let saved else { return }
                label = saved.label
                enabled = saved.enabled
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
            package var tokenPrompt: String { saved?.hasToken == true ? "Keep the saved token" : "Its bot's token" }

            /// The connection, as it's written.
            package var settings: ConnectionSettings {
                ConnectionSettings(
                    label: label.trimmingCharacters(in: .whitespaces), enabled: enabled,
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

    /// A space's connections, as whoever may configure them sees them: each running or not, and why
    /// it stopped; one added, one changed, one removed; the form open while one's written.
    @Reducer
    package struct SpaceConnections {
        package init() {}

        @ObservableState
        package struct State: Equatable {
            /// Who configures them.
            package let session: Session
            package let space: SpaceSummary
            package var connections: [SpaceConnection] = []
            /// The connection being written, while one is.
            @Presents package var editing: ConnectionForm.State?
            package var saving = false
            /// What went wrong, when something did.
            package var error: String?

            package var canSave: Bool { !saving && editing?.canSave == true }
            package var formTitle: String { editing?.saved == nil ? "New Telegram Connection" : "Change Connection" }
            /// What its sheet is called: the connection being written, or the space's connections.
            package var title: String { "Connections" }
        }

        package enum Action: ViewAction {
            case editing(PresentationAction<ConnectionForm.Action>)
            case shown
            case read([SpaceConnection])
            case saved
            /// Something failed, and why.
            case failed(String)
            case view(View)

            @CasePathable
            package enum View {
                case addTapped
                case changeTapped(SpaceConnection)
                case removeTapped(SpaceConnection)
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
                    state.saving = false
                    return read(state)

                case .read(let connections):
                    state.connections = connections
                    return .none

                case .view(.addTapped):
                    state.error = nil
                    state.editing = ConnectionForm.State()
                    return .none

                case .view(.changeTapped(let connection)):
                    state.error = nil
                    state.editing = ConnectionForm.State(changing: connection)
                    return .none

                case .view(.saveTapped):
                    guard state.canSave, let form = state.editing else { return .none }
                    state.saving = true
                    state.error = nil
                    let settings = form.settings
                    return run(state, otherwise: "Couldn't save the connection.") { session, space in
                        if let saved = form.saved {
                            try await server.changeConnection(session, space, saved.id, settings)
                        } else {
                            try await server.addConnection(session, space, settings)
                        }
                    }

                case .view(.removeTapped(let connection)):
                    state.error = nil
                    return run(state, otherwise: "Couldn't remove the connection.") { session, space in
                        try await server.removeConnection(session, space, connection.id)
                    }

                case .failed(let why):
                    state.error = why
                    state.saving = false
                    return .none
                }
            }
            .ifLet(\.$editing, action: \.editing) { ConnectionForm() }
        }

        /// Its connections read again.
        private func read(_ state: State) -> Effect<Action> {
            .run { [session = state.session, space = state.space.id] send in
                do {
                    await send(.read(try await server.connections(session, space)))
                } catch {
                    await send(.failed("Couldn't read the space's connections."))
                }
            }
        }

        /// `change` made, then its connections read again; why it failed when it did, the server's
        /// words when it says, `otherwise` when it doesn't.
        private func run(
            _ state: State, otherwise: String, _ change: @escaping @Sendable (Session, SpaceID) async throws -> Void
        ) -> Effect<Action> {
            .run { [session = state.session, space = state.space.id] send in
                do {
                    try await change(session, space)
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

extension SpaceConnection {
    /// Whether it runs, as its row says.
    package var status: String {
        if running { return "Telegram · running" }
        if let stopped { return "Telegram · stopped: \(stopped)" }
        if !enabled { return "Telegram · off" }
        return hasToken ? "Telegram · starting" : "Telegram · no token"
    }
}
