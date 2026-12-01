import DistributedCluster
import EventSourcing
import Testing
import TurgaiCalls
import TurgaiPeople

@testable import TurgaiObjects
@testable import TurgaiSpaces

/// A space knows where its objects are, as each joined it as it started: one whose node is gone is
/// unavailable until it starts again, and one that never started is asleep.
@Suite(.serialized)
struct ObjectPresenceTests {
    private let counter = ObjectIdentity(rawValue: "counter")
    private let first = Cluster.Node(systemName: "a", host: "127.0.0.1", port: 7001, nid: .init(1))
    private let second = Cluster.Node(systemName: "b", host: "127.0.0.1", port: 7002, nid: .init(2))

    /// Joined, it's on its node; that node gone, it's gone; joined again elsewhere, it's back. A join
    /// from where it is already, or a node gone it isn't on, changes nothing.
    @Test func anObjectIsWhereItLastJoined() throws {
        let family = SpaceID()
        var state = SpaceDecider.evolve(
            SpaceDecider.initial(family),
            try SpaceDecider.decide(
                .make(named: SpaceName("Family")!, by: .ann, bot: ollamaBot("Helper")), SpaceDecider.initial(family)))
        #expect(state.space?.objects[counter] == nil)

        state = SpaceDecider.evolve(state, try SpaceDecider.decide(.objectJoined(counter, on: first), state))
        #expect(state.space?.objects[counter] == .on(first))
        #expect(try SpaceDecider.decide(.objectJoined(counter, on: first), state).isEmpty)
        #expect(try SpaceDecider.decide(.nodesGone([second]), state).isEmpty)

        state = SpaceDecider.evolve(state, try SpaceDecider.decide(.nodesGone([first]), state))
        #expect(state.space?.objects[counter] == .gone)

        state = SpaceDecider.evolve(state, try SpaceDecider.decide(.objectJoined(counter, on: second), state))
        #expect(state.space?.objects[counter] == .on(second))
    }

    /// An object made in a space joins it as it starts, and is listed as available.
    @Test(.timeLimit(.minutes(1)))
    func aMadeObjectJoinsItsSpace() async throws {
        let family = SpaceID()
        let ann = CallScope.admin(UserID.ann, in: family)
        let store = MemoryEventStore()
        try await withClusterSystem("presence", store: store, hostsVirtualActors: true, people: [ann]) {
            node in
            let objects = try await DynamicObjects.of(family.address, on: node)
            let identity = try await CallChain.$current.withValue(.start(ann, in: nil)) {
                try await objects.create(
                    name: "Counter",
                    spec: .new(try Script(code: "actor Counter {\n    var count = 0\n}", type: "Counter")))
            }
            // The space journaled where it is.
            let events: EventStream<SpaceEvent> = try await store.eventStream(
                id: Space.persistenceID(for: family), fromSequenceNumber: 0)
            var journaled: [SpaceEvent] = []
            for try await envelope in events { journaled.append(envelope.event) }
            #expect(journaled.contains(.objectJoined(identity, on: node.cluster.node)))
            let space = try await Space.identified(by: family, on: node)
            let listed = try await space.objects(for: .ann).first {
                DynamicObject.identity(of: $0.entry.object.id) == identity
            }
            #expect(listed?.available == true)
        }
    }
}
