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
            /// Its bots, the main first, as they are now: none until they're told.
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
            /// Its bots as they are now: as it's shown, then each time they change.
            case told([SpaceBot])
            case editing(PresentationAction<BotForm.Action>)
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

        @Dependency(\.httpClient) package var httpClient
        @Dependency(\.webSocketClient) package var webSocketClient

        package var body: some ReducerOf<Self> {
            Reduce { state, action in
                switch action {
                case .shown:
                    return follow(state.space.id)

                case .told(let bots):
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
                    return .none

                case .editing:
                    return .none

                case .view(.removeTapped(let bot)):
                    state.error = nil
                    return run(state, otherwise: "Couldn't remove the bot.") { space in
                        try await httpClient.removeBot(space, bot.id)
                    }

                case .view(.mainTapped(let bot)):
                    state.error = nil
                    return run(state, otherwise: "Couldn't make it the main bot.") { space in
                        try await httpClient.chooseMainBot(space, bot.id)
                    }

                case .failed(let why):
                    state.error = why
                    return .none
                }
            }
            .ifLet(\.$editing, action: \.editing) { BotForm() }
        }

        /// `space`'s bots followed while it's shown: as they are now, then each time they change,
        /// whoever changes them.
        private func follow(_ space: SpaceID) -> Effect<Action> {
            .run { send in
                do throws(ScreenFailure) {
                    try await webSocketClient.following(.bots(space: space)) { heard in
                        for await event in heard {
                            if case .bots(space, let bots) = event.payload { await send(.told(bots)) }
                        }
                    }
                } catch {
                    await send(.failed("Couldn't read the space's bots."))
                }
            }
        }

        /// `change` made, which its bots then say; why it failed when it did, the server's words when
        /// it says, `otherwise` when it doesn't.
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
