import ComposableArchitecture
import Foundation
import TurgaiModels

/// One object in the cluster, as the objects window shows it.
package struct ObjectRow: Equatable, Identifiable, Sendable {
    package let id: String
    package let title: String
    /// Its identity, when it's an object made here, which can be shared.
    package let made: MadeObjectID?
    package let summary: String?
    package let actions: [String]
    /// What it announces, such as `RefundRequested`.
    package let events: [String]
    /// The node the object lives on, such as `127.0.0.1:52034`.
    package let node: String
    /// Whether it can be reached now: not while the node it was on is gone, until it starts again.
    package var reach = Reach.available
}

/// Whether an object can be reached now.
package enum Reach: Equatable, Sendable {
    case available
    case unavailable
}

/// A space's objects the signed-in account may read, as the server lists them on its behalf.
@DependencyClient
package struct ObjectsClient: Sendable {
    /// Shares an object made in the space with everyone in it, as far as asked, or takes that back.
    package var share: @Sendable (SpaceID, MadeObjectID, ObjectSharing) async throws -> Void
    /// One of the space's objects' card, by its handle as listed: what it is, its YAML and its Swift.
    package var card: @Sendable (SpaceID, String) async throws -> ObjectCard
}

extension ObjectsClient: DependencyKey {
    package static let testValue = ObjectsClient()

    package static let liveValue: ObjectsClient = {
        @Dependency(\.auth) var auth
        return ObjectsClient(
            share: { space, made, sharing in
                guard let session = await auth.session() else { throw NotSignedIn() }
                var request = session.request("api/v1/spaces/\(space.rawValue)/objects/\(made.rawValue)/share")
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(ObjectSharingRequest(everyone: sharing))
                let (data, response) = try await URLSession.shared.data(for: request)
                try answered(data, response, with: 204)
            },
            card: { space, handle in
                guard let session = await auth.session() else { throw NotSignedIn() }
                var request = session.request("api/v1/spaces/\(space.rawValue)/objects")
                request.url = request.url?.appending(component: handle).appending(path: "card")
                let (data, response) = try await URLSession.shared.data(for: request)
                try answered(data, response, with: 200)
                return try JSONDecoder().decode(ObjectCard.self, from: data)
            })
    }()

    /// Refused unless the server answered with `status`: with its reason, when it says one.
    private static func answered(_ data: Data, _ response: URLResponse, with status: Int) throws {
        let answered = (response as? HTTPURLResponse)?.statusCode
        guard answered != status else { return }
        if let refused = try? JSONDecoder().decode(ChatError.self, from: data) { throw ServerRefusal(error: refused) }
        throw ServerAnswer.unreadable(status: answered)
    }
}

extension ObjectRow {
    fileprivate init(_ listing: ObjectListing) {
        self.init(
            id: listing.id, title: listing.title, made: listing.made, summary: listing.summary,
            actions: listing.actions, events: listing.events, node: listing.node,
            reach: listing.available ? .available : .unavailable)
    }
}

extension DependencyValues {
    package var objects: ObjectsClient {
        get { self[ObjectsClient.self] }
        set { self[ObjectsClient.self] = newValue }
    }
}

@Reducer
package struct ObjectsFeature {
    package init() {}

    @ObservableState
    package struct State: Equatable {
        /// The space shown, whose objects are listed: none until the sidebar shows one.
        package var space: SpaceID?
        package var listing: LoadingState<IdentifiedArrayOf<ObjectRow>> = .loading
        /// Why sharing an object was refused, while it's shown.
        @Presents package var alert: AlertState<Never>?

        /// Where `row`'s card is: the window that shows it, for the space shown.
        package func card(of row: ObjectRow) -> ObjectCardAddress? {
            space.map { ObjectCardAddress(space: $0, handle: row.title) }
        }
    }

    package enum Action: ViewAction {
        /// The sidebar shows another space: its objects are followed instead; none while it shows
        /// none.
        case spaceChanged(SpaceID?)
        case changed([ObjectRow])
        /// They can't be listed, and why.
        case failed(ScreenFailure)
        /// Sharing wasn't done, and why.
        case shareRefused(Failure)
        case alert(PresentationAction<Never>)
        case view(View)

        @CasePathable
        package enum View {
            /// Share an object made here with everyone, as far as asked, or take that back.
            case share(MadeObjectID, ObjectSharing)
        }
    }

    @Dependency(\.objects) package var objects
    @Dependency(\.webSocketClient) package var webSocketClient

    fileprivate enum CancelID { case live }

    package var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .spaceChanged(let space):
                guard state.space != space else { return .none }
                state.space = space
                state.listing = .loading
                return follow(space)

            case .changed(let rows):
                state.listing = .loaded(IdentifiedArray(uniqueElements: rows))
                return .none

            case .failed(let failure):
                state.listing = .failed(failure)
                return .none

            case .view(.share(let made, let sharing)):
                guard let space = state.space else { return .none }
                return .run { send in
                    do {
                        try await objects.share(space, made, sharing)
                    } catch {
                        await send(.shareRefused(Failure(error)))
                    }
                }

            case .shareRefused(.screen(let failure)):
                state.alert = .notShared(failure.words)
                return .none

            case .shareRefused(.disconnected):
                state.alert = .notShared("The connection dropped. Try again once it's back.")
                return .none

            case .alert:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }
}

extension ObjectsFeature {
    /// `space`'s objects followed: as the server tells them now, and again each time they change,
    /// until another space is shown.
    private func follow(_ space: SpaceID?) -> Effect<Action> {
        guard let space else { return .cancel(id: CancelID.live) }
        return .run { send in
            do throws(ScreenFailure) {
                try await webSocketClient.following(.objects(space: space)) { heard in
                    for await event in heard {
                        if case .objects(space, let listed) = event.payload {
                            await send(.changed(listed.map(ObjectRow.init)))
                        }
                    }
                }
            } catch {
                await send(.failed(error))
            }
        }
        .cancellable(id: CancelID.live, cancelInFlight: true)
    }
}

extension AlertState where Action == Never {
    /// Sharing an object wasn't done, and why.
    static func notShared(_ why: String) -> Self {
        AlertState {
            TextState("It Wasn't Shared")
        } message: {
            TextState(why)
        }
    }
}
