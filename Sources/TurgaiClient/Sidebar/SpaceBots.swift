import ComposableArchitecture
import Foundation
import TurgaiModels

extension SidebarFeature {
    /// A space's bots, as whoever may configure them sees them: one added, one changed, one removed,
    /// and which is the main one; the bot form open while one's written.
    @Reducer
    package struct SpaceBots {
        package init() {}

        @ObservableState
        package struct State: Equatable {
            /// Who configures them.
            package let session: Session
            package let space: SpaceSummary
            /// Its bots, the main first: none until they're read.
            package var bots: [SpaceBot] = []
            /// The bot being written, while one is: new, or one of its bots changed.
            @Presents package var editing: BotForm.State?
            /// While a bot is saved.
            package var saving = false
            /// What went wrong, when something did.
            package var error: String?

            package var canSave: Bool { !saving && editing?.canSave == true }
            /// What the form saves: a new bot, or the one it changes.
            package var formTitle: String { editing?.saved == nil ? "New Bot" : "Change Bot" }
            /// What its sheet is called: the bot being written, or the space's bots.
            package var title: String { "Bots" }
        }

        package enum Action: ViewAction {
            case shown
            case read([SpaceBot])
            case editing(PresentationAction<BotForm.Action>)
            case saved
            /// Something failed, and why.
            case failed(String)
            case view(View)

            @CasePathable
            package enum View {
                case addTapped
                case changeTapped(SpaceBot)
                case removeTapped(SpaceBot)
                case mainTapped(SpaceBot)
                case saveTapped
            }
        }

        @Dependency(\.server) package var server

        package var body: some ReducerOf<Self> {
            Reduce { state, action in
                switch action {
                case .shown, .saved:
                    state.editing = nil
                    state.saving = false
                    return read(state)

                case .read(let bots):
                    state.bots = bots
                    return .none

                case .view(.addTapped):
                    state.error = nil
                    state.editing = BotForm.State(session: state.session)
                    return .send(.editing(.presented(.shown)))

                case .view(.changeTapped(let bot)):
                    state.error = nil
                    state.editing = BotForm.State(session: state.session, changing: bot, in: state.space.id)
                    return .send(.editing(.presented(.shown)))

                case .editing(.dismiss):
                    state.error = nil
                    return .none

                case .editing:
                    return .none

                case .view(.saveTapped):
                    guard state.canSave, let form = state.editing else { return .none }
                    state.saving = true
                    state.error = nil
                    let bot = form.configuration
                    return run(state, otherwise: "Couldn't save the bot.") { session, space in
                        if let saved = form.saved {
                            _ = try await server.changeBot(session, space, saved.bot, bot)
                        } else {
                            _ = try await server.addBot(session, space, bot)
                        }
                    }

                case .view(.removeTapped(let bot)):
                    state.error = nil
                    return run(state, otherwise: "Couldn't remove the bot.") { session, space in
                        try await server.removeBot(session, space, bot.id)
                    }

                case .view(.mainTapped(let bot)):
                    state.error = nil
                    return run(state, otherwise: "Couldn't make it the main bot.") { session, space in
                        try await server.chooseMainBot(session, space, bot.id)
                    }

                case .failed(let why):
                    state.error = why
                    state.saving = false
                    return .none
                }
            }
            .ifLet(\.$editing, action: \.editing) { BotForm() }
        }

        /// Its bots read again.
        private func read(_ state: State) -> Effect<Action> {
            .run { [session = state.session, space = state.space.id] send in
                do {
                    await send(.read(try await server.bots(session, space)))
                } catch {
                    await send(.failed("Couldn't read the space's bots."))
                }
            }
        }

        /// `change` made, then its bots read again; why it failed when it did, the server's words
        /// when it says, `otherwise` when it doesn't.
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
