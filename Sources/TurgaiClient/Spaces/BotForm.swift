import ComposableArchitecture
import Foundation
import TurgaiModels

/// A space's bot written and saved: a new one added to it, or one of its bots changed. It saves
/// what's written itself, says why when that fails, and tells whoever opened it once it's saved.
@Reducer
package struct BotForm {
    package init() {}

    @ObservableState
    package struct State: Equatable {
        /// The space the bot is in.
        package let space: SpaceID
        /// The bot, as it's written.
        package var draft: BotDraft.State
        /// Whether it's written, or being saved.
        package var progress = SpacesFeature.Progress.editing
        /// Why saving failed, when it did.
        package var error: String?

        /// A new bot, added to `space`.
        package init(adding space: SpaceID) {
            self.space = space
            draft = BotDraft.State()
        }

        /// `bot`, one of `space`'s, changed.
        package init(changing bot: SpaceBot, in space: SpaceID) {
            self.space = space
            draft = BotDraft.State(changing: bot, in: space)
        }

        /// Whether what's written can be saved: once it's written, while nothing's being saved.
        package var readiness: Readiness { progress == .editing && draft.canSave ? .ready : .notYet }
        /// What it does, as its title says: a new bot, or the one it changes.
        package var title: String { draft.saved == nil ? "New Bot" : "Change Bot" }
    }

    package enum Action: ViewAction {
        case draft(BotDraft.Action)
        /// Shown: the provider is asked for its models.
        case shown
        /// Saving failed, and why.
        case failed(String)
        case delegate(Delegate)
        case view(View)

        package enum Delegate: Equatable {
            /// The bot is saved.
            case saved
        }

        @CasePathable
        package enum View {
            case saveTapped
        }
    }

    @Dependency(\.httpClient) package var httpClient

    package var body: some ReducerOf<Self> {
        Scope(\.draft, action: \.draft) { BotDraft() }
        Reduce { state, action in
            switch action {
            case .draft, .delegate:
                return .none

            case .shown:
                return .send(.draft(.shown))

            case .view(.saveTapped):
                guard state.readiness == .ready else { return .none }
                state.progress = .sending
                state.error = nil
                return .run { [space = state.space, saved = state.draft.saved, bot = state.draft.configuration] send in
                    do {
                        if let saved {
                            _ = try await httpClient.changeBot(space, saved.bot, bot)
                        } else {
                            _ = try await httpClient.addBot(space, bot)
                        }
                        await send(.delegate(.saved))
                    } catch let refusal as ServerRefusal {
                        await send(.failed(refusal.error.message))
                    } catch {
                        await send(.failed("Couldn't save the bot."))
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
