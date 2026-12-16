import ComposableArchitecture
import Foundation
import Testing
import TurgaiModels

@testable import MacApp
@testable import TurgaiClient

@MainActor
struct ProfileFeatureTests {
    let remembered = MemorySummary(
        nodes: [
            .init(
                name: "Food", said: nil,
                children: [.init(name: "Pasta", said: "carbonara · cacio e pepe", children: [])]),
            .init(name: "City", said: "Berlin", children: []),
        ],
        remembering: .on)

    /// What's asked on the app's connection: each push, in order, answered by `answer`.
    private func connection(
        asked: LockIsolated<[LiveRequest]>, answer: @escaping @Sendable (LiveRequest) throws -> LiveResponse
    ) -> @Sendable (LiveRequest) async throws -> LiveResponse {
        { ask in
            asked.withValue { $0.append(ask) }
            return try answer(ask)
        }
    }

    /// Who they are is whoever's signed in, as it's kept: its initial on the account button.
    @Test
    func theProfileIsWhoeverIsSignedIn() {
        @Shared(.currentUser) var currentUser
        var state = ProfileFeature.State()
        #expect(!state.isSignedIn)
        #expect(state.initial == "")
        $currentUser.withLock { $0 = Me(id: "account-jamie", name: "Jamie") }
        state = ProfileFeature.State()
        #expect(state.isSignedIn)
        #expect(state.initial == "J")
        #expect(state.name == "Jamie")
    }

    /// Shown, the profile joins their memory and reads it, a line for each name under the names
    /// it's under; Forget Everything… asks again, and only a yes forgets it.
    @Test
    func everythingRememberedIsForgottenOnceTheySaySoAgain() async {
        let asked = LockIsolated<[LiveRequest]>([])
        let remembered = remembered
        let store = TestStore(initialState: ProfileFeature.State()) {
            ProfileFeature()
        } withDependencies: {
            $0.webSocketClient.request = connection(asked: asked) { ask in
                ask == .join(.memory) ? .joined(LiveEvent(payload: .memory(remembered))) : .ok
            }
            $0.webSocketClient.events = { .never }
        }

        await store.send(.shown)
        await store.receive(\.memoryLoaded) { $0.memory = .read(remembered) }
        #expect(
            store.state.memoryShown
                == .lines([
                    .init(path: ["Food", "Pasta"], said: "carbonara · cacio e pepe"),
                    .init(path: ["City"], said: "Berlin"),
                ]))
        #expect(store.state.memoryShown.labels == ["Food · Pasta", "City"])
        #expect(store.state.canForget)

        await store.send(.view(.forgetTapped)) { $0.alert = .forgetEverything }
        await store.send(.alert(.dismiss)) { $0.alert = nil }
        await store.send(.view(.forgetTapped)) { $0.alert = .forgetEverything }
        await store.send(.alert(.presented(.forgetConfirmed))) { $0.alert = nil }
        await store.receive(\.forgotten) { $0.memory = .read(MemorySummary(nodes: [], remembering: .on)) }
        #expect(store.state.memoryShown == .note("Nothing is remembered about you yet."))
        #expect(!store.state.canForget)
        await store.send(.hidden)
        await store.finish()
        #expect(asked.value == [.join(.memory), .forgetMemory, .leave(.memory)])
    }

    /// Shown, it's what its join answers; while it's shown, each change comes with what's
    /// remembered then; closed, it leaves their memory and hears nothing more.
    @Test
    func whileShownItStaysCurrentAndClosedItLeaves() async {
        let asked = LockIsolated<[LiveRequest]>([])
        let remembered = remembered
        let forgotten = MemorySummary(nodes: [], remembering: .off)
        let (events, heard) = AsyncStream.makeStream(of: LiveEvent.self)
        let store = TestStore(initialState: ProfileFeature.State()) {
            ProfileFeature()
        } withDependencies: {
            $0.webSocketClient.request = connection(asked: asked) { ask in
                ask == .join(.memory) ? .joined(LiveEvent(payload: .memory(remembered))) : .ok
            }
            $0.webSocketClient.events = { events }
        }

        await store.send(.shown)
        await store.receive(\.memoryLoaded) { $0.memory = .read(remembered) }
        heard.yield(LiveEvent(payload: .memory(forgotten)))
        await store.receive(\.memoryLoaded) { $0.memory = .read(forgotten) }

        await store.send(.hidden)
        heard.yield(LiveEvent(payload: .memory(remembered)))
        await store.finish()
        #expect(asked.value == [.join(.memory), .leave(.memory)])
    }

    /// The switch turns remembering off and on; one the connection refuses goes back, saying so.
    @Test
    func rememberingIsTurnedOffAndOn() async {
        let asked = LockIsolated<[LiveRequest]>([])
        var state = ProfileFeature.State()
        state.memory = .read(remembered)
        let store = TestStore(initialState: state) {
            ProfileFeature()
        } withDependencies: {
            $0.webSocketClient.request = connection(asked: asked) { ask in
                ask == .setRemembering(.on) ? .failed(ChatError(code: "push_failed", message: "No")) : .ok
            }
        }
        #expect(store.state.remembers)

        await store.send(.view(.rememberingSwitched(.off))) {
            $0.memory = .read(MemorySummary(nodes: self.remembered.nodes, remembering: .off))
        }
        #expect(!store.state.remembers)
        await store.send(.view(.rememberingSwitched(.off)))
        await store.send(.view(.rememberingSwitched(.on))) { $0.memory = .read(self.remembered) }
        await store.receive(\.rememberingFailed) {
            $0.memory = .read(MemorySummary(nodes: self.remembered.nodes, remembering: .off))
            $0.problem = "It wasn't changed: No"
        }
        #expect(asked.value == [.setRemembering(.off), .setRemembering(.on)])
    }

    /// What's remembered that the server refuses to show says why, and there's nothing to forget.
    @Test
    func memoryThatCantBeReadSaysSo() async {
        let refusal = ChatError(code: "not_allowed", message: "Not yours to read.")
        let store = TestStore(initialState: ProfileFeature.State()) {
            ProfileFeature()
        } withDependencies: {
            $0.webSocketClient.request = { _ in .failed(refusal) }
            $0.webSocketClient.events = { .never }
        }

        await store.send(.shown)
        await store.receive(\.memoryFailed) { $0.memory = .failed(.refused(refusal)) }
        #expect(store.state.memoryShown == .note("Not yours to read."))
        #expect(!store.state.canForget)
        await store.send(.hidden)
    }

    /// What's remembered isn't failed by a connection that dropped: it's still being read, and
    /// joined again as the connection is back.
    @Test
    func aDroppedConnectionLeavesMemoryReading() async {
        let store = TestStore(initialState: ProfileFeature.State()) {
            ProfileFeature()
        } withDependencies: {
            $0.webSocketClient.request = { _ in throw LiveSocketError.closed }
            $0.webSocketClient.events = { .never }
        }

        await store.send(.shown)
        await store.receive(\.memoryFailed)
        #expect(store.state.memory == .reading)
        await store.send(.hidden)
    }
}

extension ProfileFeature.MemoryShown {
    /// Each line's label.
    fileprivate var labels: [String] {
        if case .lines(let lines) = self { lines.map(\.label) } else { [] }
    }
}
