import ComposableArchitecture
import Foundation
import TurgaiModels

/// What the agent did for a reply: its turn's steps, read as it's shown, or why they couldn't be.
/// Closed, it's dismissed, and its read with it.
@Reducer
package struct TurnDetails {
    package init() {}

    @ObservableState
    package struct State: Equatable {
        /// The conversation and reply it's of.
        package let space: SpaceID
        package let conversation: ConversationID
        package let reply: MessageID
        package var steps = Steps.reading

        package init(
            space: SpaceID, conversation: ConversationID, reply: MessageID, steps: Steps = .reading
        ) {
            self.space = space
            self.conversation = conversation
            self.reply = reply
            self.steps = steps
        }

        package enum Steps: Equatable {
            case reading
            case read(TurnRecord)
            /// They couldn't be read, and why.
            case failed(String)
        }
    }

    package enum Action: ViewAction {
        /// Shown: its steps are read.
        case load
        case read(Result<TurnRecord, any Error>)
        case view(View)

        package enum View {
            case closeTapped
        }
    }

    @Dependency(\.httpClient) var httpClient
    @Dependency(\.dismiss) var dismiss

    package var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .load:
                return .run { [state] send in
                    // A reply's id is its turn's.
                    await send(
                        .read(
                            Result {
                                try await httpClient.turn(
                                    state.space, state.conversation, TurnID(rawValue: state.reply.rawValue))
                            }))
                }
            case .read(.success(let turn)):
                state.steps = .read(turn)
                return .none
            case .read(.failure(let error)):
                let why =
                    switch Failure(error) {
                    case .disconnected: "The connection dropped. Open it again once it's back."
                    case .screen(let failure): failure.words
                    }
                state.steps = .failed(why)
                return .none
            case .view(.closeTapped):
                return .run { _ in await dismiss() }
            }
        }
    }
}
