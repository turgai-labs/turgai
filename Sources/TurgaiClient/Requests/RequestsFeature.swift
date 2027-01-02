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
        /// What's asked now: the oldest request waiting, its answers its buttons.
        @Presents package var dialog: ConfirmationDialogState<Dialog>?
        /// The request the dialog asks about, so a new one brings the app forward once.
        package var showing: UUID?

        package init() {}

        /// What the person is asked first: the oldest request of the first space with one.
        package var asked: Waiting? {
            for space in spaces {
                if let request = waiting[space.id]?.first { return Waiting(space: space, request: request) }
            }
            return nil
        }
    }

    /// An answer, picked in the dialog about the request it's to.
    package enum Dialog: Equatable {
        case answer(Waiting, AccessAnswer)
    }

    package enum Action {
        /// The person's spaces are these now: each is followed, and one they've left is no longer.
        case spacesChanged([SpaceSummary])
        /// What waits in the space now.
        case told(SpaceID, [AccessRequest])
        /// The answer wasn't taken, and why.
        case answerFailed(Waiting, Failure)
        case dialog(PresentationAction<Dialog>)
        /// The dialog asks what's waiting now.
        case ask
    }

    @Dependency(\.webSocketClient) package var webSocketClient
    @Dependency(\.appActivation) var appActivation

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
                return .merge(leaving + joining + [ask(&state)])

            case .told(let space, let requests):
                state.waiting[space] = requests
                return ask(&state)

            case .ask:
                return ask(&state)

            case .dialog(.dismiss):
                return .none

            case .dialog(.presented(.answer(let waiting, let answer))):
                state.problem = nil
                // Asked no more here; the space says what waits then.
                state.waiting[waiting.space.id]?.removeAll { $0.id == waiting.request.id }
                state.showing = nil
                return .merge(
                    .run { send in
                        do {
                            try await webSocketClient.perform(
                                .answerRequest(space: waiting.space.id, id: waiting.request.id, answer: answer))
                        } catch {
                            await send(.answerFailed(waiting, Failure(error)))
                        }
                    },
                    // Once this dialog is gone: what waits next.
                    .send(.ask))

            case .answerFailed(let waiting, let failure):
                if state.waiting[waiting.space.id]?.contains(where: { $0.id == waiting.request.id }) == false {
                    state.waiting[waiting.space.id, default: []].insert(waiting.request, at: 0)
                }
                state.problem =
                    switch failure {
                    case .disconnected: "It wasn't answered: the connection dropped. Answer again once it's back."
                    case .screen(let failure): "It wasn't answered: \(failure.words)"
                    }
                state.showing = nil
                return ask(&state)
            }
        }
        .ifLet(\.$dialog, action: \.dialog)
    }

    /// The dialog asks about what waits now, with why the last answer wasn't taken; a request newly
    /// asked brings the app forward.
    private func ask(_ state: inout State) -> Effect<Action> {
        let asked = state.asked
        state.dialog = asked.map { ConfirmationDialogState.request($0, problem: state.problem) }
        let isNew = asked != nil && asked?.id != state.showing
        state.showing = asked?.id
        return isNew ? .run { _ in await appActivation.bringForward() } : .none
    }

    /// What waits in `space`, followed: what it is as it's joined, then each change.
    private func follow(_ space: SpaceID) -> Effect<Action> {
        .run { send in
            do throws(ScreenFailure) {
                try await webSocketClient.following(.requests(space: space)) { heard in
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

extension ConfirmationDialogState where Action == RequestsFeature.Dialog {
    /// Asking about `waiting`: Once, Always, Everyone, or No; with why the last answer wasn't
    /// taken, when it wasn't.
    static func request(_ waiting: RequestsFeature.Waiting, problem: String?) -> Self {
        ConfirmationDialogState(titleVisibility: .visible) {
            TextState("Allow this in \(waiting.space.name)?")
        } actions: {
            ButtonState(action: .answer(waiting, .once)) { TextState("Once") }
            ButtonState(action: .answer(waiting, .always)) { TextState("Always") }
            ButtonState(action: .answer(waiting, .everyone)) { TextState("Everyone") }
            // Not its cancel: put away unanswered, it goes on waiting.
            ButtonState(role: .destructive, action: .answer(waiting, .no)) { TextState("No") }
            ButtonState(role: .destructive, action: .answer(waiting, .never)) { TextState("Never") }
        } message: {
            TextState(
                ([problem].compactMap { $0 } + [
                    (["\(waiting.request.asker) asks to:"] + waiting.request.requests.map { "• \($0)" })
                        .joined(separator: "\n"),
                    "Always and Everyone allow: \(waiting.request.lasting.joined(separator: "; ")).",
                ]).joined(separator: "\n\n"))
        }
    }
}
