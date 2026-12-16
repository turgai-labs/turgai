import ComposableArchitecture
import Foundation
import TurgaiModels

extension SpacesFeature {
    /// A space's bots, as whoever may configure them sees them: one added or changed in the bot form
    /// it opens, which saves it; one removed, and which is the main one.
    @Reducer
    package struct SpaceBots {
        package init() {}

        @ObservableState
        package struct State: Equatable {
            package let space: SpaceSummary
            /// Its bots, the main first: none until they're read.
            package var bots: [SpaceBot] = []
            /// The bot being written, while one is: new, or one of its bots changed.
            @Presents package var editing: BotForm.State?
            /// What went wrong with its bots, when something did.
            package var error: String?

            /// What its sheet is called.
            package var title: String { "Bots" }
        }

        package enum Action: ViewAction {
            case shown
            case read([SpaceBot])
            case editing(PresentationAction<BotForm.Action>)
            /// Its bots changed: they're read again.
            case changed
            /// Something failed, and why.
            case failed(String)
            case view(View)

            @CasePathable
            package enum View {
                case addTapped
                case changeTapped(SpaceBot)
                case removeTapped(SpaceBot)
                case mainTapped(SpaceBot)
            }
        }

        @Dependency(\.server) package var server

        package var body: some ReducerOf<Self> {
            Reduce { state, action in
                switch action {
                case .shown, .changed:
                    return read(state)

                case .read(let bots):
                    state.bots = bots
                    return .none

                case .view(.addTapped):
                    state.error = nil
                    state.editing = BotForm.State(adding: state.space.id)
                    return .send(.editing(.presented(.shown)))

                case .view(.changeTapped(let bot)):
                    state.error = nil
                    state.editing = BotForm.State(changing: bot, in: state.space.id)
                    return .send(.editing(.presented(.shown)))

                case .editing(.presented(.delegate(.saved))):
                    state.editing = nil
                    return read(state)

                case .editing:
                    return .none

                case .view(.removeTapped(let bot)):
                    state.error = nil
                    return run(state, otherwise: "Couldn't remove the bot.") { space in
                        try await server.removeBot(space, bot.id)
                    }

                case .view(.mainTapped(let bot)):
                    state.error = nil
                    return run(state, otherwise: "Couldn't make it the main bot.") { space in
                        try await server.chooseMainBot(space, bot.id)
                    }

                case .failed(let why):
                    state.error = why
                    return .none
                }
            }
            .ifLet(\.$editing, action: \.editing) { BotForm() }
        }

        /// Its bots read again.
        private func read(_ state: State) -> Effect<Action> {
            .run { [space = state.space.id] send in
                do {
                    await send(.read(try await server.bots(space)))
                } catch {
                    await send(.failed("Couldn't read the space's bots."))
                }
            }
        }

        /// `change` made, then its bots read again; why it failed when it did, the server's words
        /// when it says, `otherwise` when it doesn't.
        private func run(
            _ state: State, otherwise: String, _ change: @escaping @Sendable (SpaceID) async throws -> Void
        ) -> Effect<Action> {
            .run { [space = state.space.id] send in
                do {
                    try await change(space)
                    await send(.changed)
                } catch let refusal as ServerRefusal {
                    await send(.failed(refusal.error.message))
                } catch {
                    await send(.failed(otherwise))
                }
            }
        }
    }
}
