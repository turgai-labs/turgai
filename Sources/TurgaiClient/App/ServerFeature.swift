import ComposableArchitecture
import Foundation
import TurgaiModels

/// The server the app talks to: chosen by its address, unless the app comes with its own; asked
/// whether it answers and is set up, as something happens that may change it, never on a timer.
@Reducer
package struct ServerFeature {
    package init() {}

    package enum Connection: Equatable, Sendable {
        case checking
        /// Nothing answers yet: the server is still starting, or it stopped.
        case unreachable
        /// The server runs, but onboarding hasn't finished.
        case setupPending
        case ready
        /// It answered something this app can't read, as a server newer than the app might.
        case failed(ScreenFailure)
    }

    /// The server the app talks to: one it runs itself, or one it's told the address of.
    package enum Server: Equatable, Sendable {
        case own(ServerAddress)
        case elsewhere(ServerAddress)

        package var address: ServerAddress {
            switch self {
            case .own(let address), .elsewhere(let address): address
            }
        }
    }

    /// Whether another server can be chosen: not while someone's signed in to this one.
    package enum Hold: Equatable, Sendable {
        case free
        case signedIn
    }

    /// Waiting for the server: whose it is, and how it answers so far.
    package struct Waiting: Equatable, Sendable {
        package let connection: Connection
        package let server: Server
        package let hold: Hold

        /// What the waiting card says first.
        package var title: String {
            switch (connection, server) {
            case (.checking, _): "Looking for Turgai"
            case (.unreachable, .own): "Turgai is starting"
            case (.unreachable, .elsewhere): "Turgai doesn't answer"
            case (.setupPending, _), (.ready, _): "Almost there"
            case (.failed, _): "Turgai answers something this app can't read"
            }
        }

        /// What the waiting card says next.
        package var message: String {
            switch (connection, server) {
            case (.checking, .own): "One moment."
            case (.checking, .elsewhere(let address)): "At \(address.shown)."
            case (.unreachable, .own):
                "I'll open the chat as soon as it answers. If it stopped, the menu bar says why."
            case (.unreachable, .elsewhere(let address)):
                "Nothing answers at \(address.shown) yet. I'll ask again when you're back here, or choose another server."
            case (.setupPending, .own), (.ready, .own):
                "Finish setting up in your browser: an account, a model, and storage. I'll open the chat when you're done."
            case (.setupPending, .elsewhere(let address)), (.ready, .elsewhere(let address)):
                "Finish setting up Turgai in a browser at \(address.shown): an account, a model, and storage. I'll open the chat when you're done."
            case (.failed(let failure), _):
                "\(failure.words) Updating this app, or the server, may help."
            }
        }

        /// Whether another server can be chosen instead: one only it was told the address of, while
        /// no one's signed in to it.
        package var canChangeServer: Bool {
            switch (server, hold) {
            case (.elsewhere, .free): true
            case (.own, _), (.elsewhere, .signedIn): false
            }
        }
    }

    /// What its card shows: the address to write, while none's chosen; or waiting for the server.
    package enum Card: Equatable {
        case address
        case waiting(Waiting)
    }

    @ObservableState
    package struct State: Equatable {
        /// The server it talks to: none until it's chosen, unless the app comes with its own.
        package var server: Server?
        /// The server's address as it's being written, before one is chosen.
        package var address = ""
        /// Why what was written isn't an address.
        package var addressNotice: String?
        package var connection = Connection.checking
        package var hold = Hold.free

        package init(server: Server?) {
            self.server = server
        }

        /// Whether something's written to connect to.
        package var addressReadiness: Readiness {
            address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .notYet : .ready
        }

        /// The server it talks to, once it answers and is set up: none until then.
        package var ready: ServerAddress? {
            guard connection == .ready else { return nil }
            return server?.address
        }

        /// What its card shows.
        package var card: Card {
            guard let server else { return .address }
            return .waiting(Waiting(connection: connection, server: server, hold: hold))
        }
    }

    package enum Action: BindableAction, ViewAction {
        case binding(BindingAction<State>)
        /// Asked again whether it answers: as the app's active again, or its own server listens now.
        case check
        case checked(Connection)
        /// The server a kept session is on, when none was chosen yet.
        case found(ServerAddress)
        /// Someone's signed in to it, or no one is.
        case held(Hold)
        case view(View)
        case delegate(Delegate)

        @CasePathable
        package enum View {
            /// The written address submitted, to talk to the server there.
            case addressSubmitted
            /// Another server to be chosen, in place of the one it was told the address of.
            case changeServerTapped
            case openSetupTapped
        }

        @CasePathable
        package enum Delegate {
            /// The server it talks to is the one at this address now: none while another's chosen.
            case chosen(ServerAddress?)
        }
    }

    private enum CancelID { case checking }

    @Dependency(\.server) var serverClient
    @Dependency(\.serverChoice) var serverChoice
    @Dependency(\.openURL) var openURL

    package var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .check:
                guard let server = state.server else { return .none }
                return check(server.address)

            case .checked(let connection):
                state.connection = connection
                return .none

            case .found(let address):
                guard state.server == nil else { return .none }
                state.server = .elsewhere(address)
                return .merge(check(address), .run { _ in serverChoice.save(address) }, .send(.delegate(.chosen(address))))

            case .held(let hold):
                state.hold = hold
                return .none

            case .view(.addressSubmitted):
                guard let address = ServerAddress(written: state.address) else {
                    state.addressNotice =
                        "That isn't an address. Write it as a server answers at, like turgai.local:3333."
                    return .none
                }
                state.server = .elsewhere(address)
                state.addressNotice = nil
                return .merge(.run { _ in serverChoice.save(address) }, check(address), .send(.delegate(.chosen(address))))

            case .view(.changeServerTapped):
                guard case .elsewhere(let address) = state.server, state.hold == .free else { return .none }
                state.server = nil
                state.address = address.shown
                state.connection = .checking
                return .merge(
                    .cancel(id: CancelID.checking), .run { _ in serverChoice.clear() }, .send(.delegate(.chosen(nil))))

            case .view(.openSetupTapped):
                guard let address = state.server?.address else { return .none }
                return .run { _ in await openURL(address.url) }

            case .binding, .delegate:
                return .none
            }
        }
    }

    /// `address`'s server asked, once, whether it answers and is set up.
    private func check(_ address: ServerAddress) -> Effect<Action> {
        .run { send in
            let connection: Connection
            do {
                connection =
                    switch try await serverClient.status(address).setup {
                    case .complete: .ready
                    case .pending: .setupPending
                    }
            } catch {
                connection =
                    switch Failure(error) {
                    case .disconnected: .unreachable
                    case .screen(let failure): .failed(failure)
                    }
            }
            await send(.checked(connection))
        }
        .cancellable(id: CancelID.checking, cancelInFlight: true)
    }
}
