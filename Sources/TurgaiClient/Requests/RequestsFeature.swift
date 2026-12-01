import ComposableArchitecture
import Foundation
import OSLog
import TurgaiModels

/// What the requests do that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "requests")

/// What waits for the person's answer in their spaces: each space's requests they may answer,
/// followed while they're in it, so they're asked wherever they are in the app; and their answers,
/// sent to the space.
@Reducer
package struct RequestsFeature {
    package init() {}

    /// A request, with the space it waits in.
    package struct Waiting: Equatable, Identifiable {
        package let space: SpaceSummary
        package let request: AccessRequest

        package var id: UUID { request.id }
    }

    @ObservableState
    package struct State: Equatable {
        /// The spaces followed: the person's.
        package var spaces: [SpaceSummary] = []
        /// What waits in each, as it said last, oldest first.
        package var waiting: [SpaceID: [AccessRequest]] = [:]
        /// Why the last answer wasn't taken, when it wasn't: it's asked again.
        package var problem: String?

        package init() {}

        /// What the person is asked first: the oldest request of the first space with one.
        package var asked: Waiting? {
            for space in spaces {
                if let request = waiting[space.id]?.first { return Waiting(space: space, request: request) }
            }
            return nil
        }
    }

    package enum Action {
        /// The person's spaces are these now: each is followed, and one they've left is no longer.
        case spacesChanged([SpaceSummary])
        /// What waits in the space now.
        case told(SpaceID, [AccessRequest])
        case answered(Waiting, AccessAnswer)
        /// The answer wasn't taken, and why.
        case answerFailed(Waiting, Failure)
    }

    @Dependency(\.chat) package var chat

    private struct Following: Hashable {
        let space: SpaceID
    }

    package var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .spacesChanged(let spaces):
                let before = Set(state.spaces.map(\.id))
                let now = Set(spaces.map(\.id))
                state.spaces = spaces
                for left in before.subtracting(now) { state.waiting[left] = nil }
                let leaving = before.subtracting(now).map { Effect<Action>.cancel(id: Following(space: $0)) }
                let joining = now.subtracting(before).map(follow)
                return .merge(leaving + joining)

            case .told(let space, let requests):
                state.waiting[space] = requests
                return .none

            case .answered(let waiting, let answer):
                state.problem = nil
                // Asked no more here; the space says what waits then.
                state.waiting[waiting.space.id]?.removeAll { $0.id == waiting.request.id }
                return .run { send in
                    do {
                        try await chat.perform(
                            .answerRequest(space: waiting.space.id, id: waiting.request.id, answer: answer))
                    } catch {
                        await send(.answerFailed(waiting, Failure(error)))
                    }
                }

            case .answerFailed(let waiting, let failure):
                if state.waiting[waiting.space.id]?.contains(where: { $0.id == waiting.request.id }) == false {
                    state.waiting[waiting.space.id, default: []].insert(waiting.request, at: 0)
                }
                state.problem =
                    switch failure {
                    case .disconnected: "It wasn't answered: the connection dropped. Answer again once it's back."
                    case .screen(let failure): "It wasn't answered: \(failure.words)"
                    }
                return .none
            }
        }
    }

    /// What waits in `space`, followed: what it is as it's joined, then each change.
    private func follow(_ space: SpaceID) -> Effect<Action> {
        .run { send in
            do throws(ScreenFailure) {
                try await chat.following(.requests(space: space)) { heard in
                    for await event in heard {
                        if case .requests(space, let requests) = event.payload { await send(.told(space, requests)) }
                    }
                }
            } catch {
                log.error("What waits in a space can't be followed: \(error.words, privacy: .public)")
            }
        }
        .cancellable(id: Following(space: space), cancelInFlight: true)
    }
}
