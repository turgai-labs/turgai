import DistributedCluster
import Foundation
import RunningActors
import Testing
import TurgaiCalls
import TurgaiConversations
import TurgaiPeople
import TurgaiSpaces

@testable import TurgaiObjects

/// A space's objects are its own: made, named, listed and reached in it alone. The space runs while
/// it has objects, and a node starting wakes it.
@Suite(.serialized)
struct SpaceObjectsTests {
    private let family = SpaceID()
    private let work = SpaceID()
    private var ann: CallScope { CallScope.admin(UserID.ann, in: family) }
    private var bob: CallScope { CallScope.admin(UserID.bob, in: work) }
    private let counter =
        "actor Counter {\n    var count = 0\n\n    func add() -> Int {\n        count += 1\n        return count\n    }\n}"

    private func `as`<Value: Sendable>(_ scope: CallScope, _ body: () async throws -> Value) async throws -> Value {
        try await CallChain.asking(scope, in: nil) { try await body() }
    }

    /// Two spaces each make a Counter: neither's is the other's, and neither is listed in the other.
    @Test(.timeLimit(.minutes(1)))
    func eachSpaceNamesItsOwnObjects() async throws {
        try await withClusterSystem(
            "spaces", store: MemoryEventStore(), hostsVirtualActors: true, people: [ann, bob]
        ) { node in
            let families = try await DynamicObjects.of(family.address, on: node)
            let works = try await DynamicObjects.of(work.address, on: node)
            let annsID = try await self.as(ann) {
                try await families.create(name: "Counter", spec: .new(try Script(code: counter, type: "Counter")))
            }
            let bobsID = try await self.as(bob) {
                try await works.create(name: "Counter", spec: .new(try Script(code: counter, type: "Counter")))
            }
            #expect(annsID == bobsID)

            let anns = try await self.as(ann) { try await families.held(annsID) }
            let bobs = try await self.as(bob) { try await works.held(bobsID) }
            #expect(anns.id != bobs.id)
            #expect(try await self.as(ann) { try await anns.respond("add", arguments: [:]).reply } == .integer(1))
            #expect(try await self.as(bob) { try await bobs.respond("add", arguments: [:]).reply } == .integer(1))
            #expect(try await self.as(ann) { try await families.held().map(\.id.name) } == ["counter"])
            // Another space's objects aren't hers to list: the call is refused, not answered with none.
            await #expect(throws: NotAllowed(.read)) { _ = try await self.as(ann) { try await works.held() } }
        }
    }

    /// A space lists its own objects for one of its people: those it has from the start, and those
    /// made in it. No one who isn't in the space is told it.
    @Test(.timeLimit(.minutes(1)))
    func aSpaceListsItsOwnObjects() async throws {
        try await withClusterSystem(
            "spaces", store: MemoryEventStore(), hostsVirtualActors: true, people: [ann]
        ) { node in
            let families = try await DynamicObjects.of(family.address, on: node)
            let counterID = try await self.as(ann) {
                try await families.create(name: "Counter", spec: .new(try Script(code: counter, type: "Counter")))
            }
            // Its card is its own: read from it, as any of what it publishes is.
            let card = try await self.as(ann) { try await families.held(counterID).card }
            guard case .markdown(let written) = card else { return }
            #expect(written.hasPrefix("# Counter"), "\(written)")
            #expect(written.contains("count: 0") && written.contains("actor Counter"), "\(written)")
            let space = try await Space.identified(by: family, on: node)
            let listed = try await space.objects(for: .ann).map(\.entry)
            #expect(
                Set(listed.map(\.type)).isSuperset(of: ["Scheduler", "Timers", "Counter"]), "\(listed.map(\.type))")
            // Its bots aren't among them: they're listed apart, for a turn to ask, each by what it's called.
            #expect(!listed.contains { $0.description == "Helper" }, "\(listed.map(\.description))")
            #expect(try await space.botObjects(for: .ann, besides: nil).map(\.description) == ["Helper"])
            // Every one of them is the space's own, as its id says.
            let ids = listed.map { entry -> String in
                if case .virtual(let id) = entry.id { id.rawValue } else { "\(entry.id)" }
            }
            #expect(ids.allSatisfy { $0.contains(family.rawValue.uuidString) }, "\(ids)")

            await #expect(throws: SpaceRefusal.notInIt) { _ = try await space.objects(for: .guest(UUID())) }
        }
    }

    /// An object shared with everyone is shared with everyone in its space: a call from another
    /// space is refused, whoever makes it.
    @Test(.timeLimit(.minutes(1)))
    func noCallFromAnotherSpaceReachesAnObject() async throws {
        try await withClusterSystem(
            "spaces", store: MemoryEventStore(), hostsVirtualActors: true, people: [ann, bob]
        ) { node in
            let families = try await DynamicObjects.of(family.address, on: node)
            let object = try await self.as(ann) {
                let id = try await families.create(
                    name: "Counter", spec: .new(try Script(code: counter, type: "Counter")))
                let object = try await families.held(id)
                try await object.share(with: .everyone, .write)
                return object
            }
            // Ann herself, coming in through another space, isn't let in either.
            let annAtWork = CallScope.admin(UserID.ann, in: work)
            for outsider in [bob, annAtWork] {
                await #expect(throws: NotAllowed(.read)) {
                    try await self.as(outsider) { _ = try await object.respond("add", arguments: [:]) }
                }
            }
            #expect(try await self.as(ann) { try await object.respond("add", arguments: [:]).reply } == .integer(1))
        }
    }

    /// An object's own work may use only what its space allows that object. One that follows
    /// another its maker made isn't let in by that: it asks its space, as it asks for a tool, and
    /// follows once whoever decides allows it.
    @Test(.timeLimit(.minutes(2)))
    func anObjectAsksToUseAnotherAndFollowsOnceAllowed() async throws {
        let counter =
            "actor CoffeeCounter {\n    var count = 0\n\n    /// A cup was added.\n    @Event\n    struct CupAdded {\n        var count: Int\n    }\n\n    func addCup() {\n        count += 1\n        announce(CupAdded(count: count))\n    }\n}"
        let logger =
            "actor CupLogger {\n    @Subscribed var counter = CoffeeCounter(id: \"coffee-counter\")\n    var lastCount = 0\n\n    func onCupAdded(_ cupAdded: CoffeeCounter.CupAdded) {\n        lastCount = cupAdded.count\n    }\n}"
        let family = family
        let ann = ann
        try await withClusterSystem(
            "asking", store: MemoryEventStore(), hostsVirtualActors: true, people: [ann]
        ) { node in
            let space = try await Space.identified(by: family, on: node)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await space.start(chat, with: nil, by: .tester)
            let (counterID, loggerID) = try await self.as(ann) {
                let objects = try await DynamicObjects.of(family.address, on: node)
                let counterID = try await objects.create(
                    name: "CoffeeCounter", spec: .new(try Script(code: counter, type: "CoffeeCounter")))
                let uses = Uses(
                    interface: Uses.interface(of: [
                        Uses.Object(description: try await objects.held(counterID).describe(), publishes: true)
                    ]),
                    objects: [:], lasting: ["CoffeeCounter"])
                let loggerID = try await objects.create(
                    name: "CupLogger", spec: .new(try Script(code: logger, type: "CupLogger", uses: uses)))
                return (counterID, loggerID)
            }
            let itself = try Party(DynamicObject.actorID(for: loggerID, in: family.address))
            let wanted = Action.use(
                try #require(DynamicObject.actorID(for: counterID, in: family.address).spaceActor))

            // Refused, it asks: one request, however often it tries again.
            var waiting: [Request.Asked] = []
            for _ in 0..<100 where waiting.isEmpty {
                waiting = try await space.waiting()
                if waiting.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
            }
            try await Task.sleep(for: .seconds(2))
            waiting = try await space.waiting()
            #expect(waiting.map(\.actions) == [[wanted]])
            #expect(waiting.map(\.by) == [itself])
            #expect(wanted.description == "use coffee-counter")
            // Meanwhile it says it waits to follow.
            let notFollowing = try await self.as(ann) {
                try await DynamicObjects.of(family.address, on: node).held(loggerID).notFollowing
            }
            #expect(notFollowing == [NotFollowing(field: "counter", why: .waiting)])

            // Allowed always, by someone who decides for the space: it follows, and hears a cup.
            try await space.answer(try #require(waiting.first).id, .always, by: .tester)
            #expect(try await space.waiting().isEmpty)
            try await self.as(ann) {
                let objects = try await DynamicObjects.of(family.address, on: node)
                let coffee = try await objects.held(counterID)
                let log = try await objects.held(loggerID)
                var heard = try await log.read(property: "lastCount")
                for _ in 0..<50 where heard == .integer(0) {
                    _ = try await coffee.respond("addCup", arguments: [:])
                    try await Task.sleep(for: .milliseconds(200))
                    heard = try await log.read(property: "lastCount")
                }
                #expect(heard != .integer(0))
            }
        }
    }

    /// Calls an object's own work makes to another it may not use wait on one request, asked once,
    /// for as long as it takes, and go on as it's answered: refused, each fails, and the next call
    /// asks again; allowed once, one of them goes, and the others ask again; allowed always, all
    /// go, and none after asks.
    @Test(.timeLimit(.minutes(2)))
    func anObjectsOwnCallsWaitOnWhatTheyAsked() async throws {
        let counter =
            "actor CoffeeCounter {\n    var count = 0\n\n    func addCup() {\n        count += 1\n    }\n\n    func cups() -> Int {\n        count\n    }\n}"
        let reader =
            "actor CupReader {\n    let counter = CoffeeCounter(id: \"coffee-counter\")\n    var results: [Int] = []\n\n    func start() {\n        Task {\n            do {\n                results.append(try await counter.cups())\n            } catch {\n                results.append(-1)\n            }\n        }\n    }\n}"
        let family = family
        let ann = ann
        try await withClusterSystem(
            "waiting", store: MemoryEventStore(), hostsVirtualActors: true, people: [ann]
        ) { node in
            let space = try await Space.identified(by: family, on: node)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await space.start(chat, with: nil, by: .tester)
            let (counterID, readerID) = try await self.as(ann) {
                let objects = try await DynamicObjects.of(family.address, on: node)
                let counterID = try await objects.create(
                    name: "CoffeeCounter", spec: .new(try Script(code: counter, type: "CoffeeCounter")))
                for _ in 0..<3 { _ = try await objects.held(counterID).respond("addCup", arguments: [:]) }
                let uses = Uses(
                    interface: Uses.interface(of: [
                        Uses.Object(description: try await objects.held(counterID).describe(), publishes: false)
                    ]),
                    objects: [ObjectIdentity(rawValue: "coffee-counter"): "CoffeeCounter"], lasting: ["CoffeeCounter"])
                let readerID = try await objects.create(
                    name: "CupReader", spec: .new(try Script(code: reader, type: "CupReader", uses: uses)))
                return (counterID, readerID)
            }
            let wanted = Action.use(
                try #require(DynamicObject.actorID(for: counterID, in: family.address).spaceActor))
            /// What the reader's calls came to, in the order they ended.
            func results() async throws -> [Int64] {
                try await self.as(ann) {
                    let read = try await DynamicObjects.of(family.address, on: node).held(readerID)
                        .read(property: "results")
                    return read.arrayValue?.compactMap { if case .integer(let value) = $0 { value } else { nil } } ?? []
                }
            }
            func comeTo(_ expected: [Int64]) async throws -> Bool {
                for _ in 0..<100 {
                    if try await results() == expected { return true }
                    try await Task.sleep(for: .milliseconds(100))
                }
                return false
            }
            func started(_ times: Int) async throws {
                try await self.as(ann) {
                    let held = try await DynamicObjects.of(family.address, on: node).held(readerID)
                    for _ in 0..<times { _ = try await held.respond("start", arguments: [:]) }
                }
            }
            /// What's asked for it now: once all its calls wait.
            func asked() async throws -> [Request.Asked] {
                try await Task.sleep(for: .seconds(1))
                return try await space.waiting().filter { $0.actions == [wanted] }
            }

            // Three calls, one request: refused, each fails, and nothing more is asked.
            try await started(3)
            let first = try await asked()
            #expect(first.count == 1)
            #expect(try await results().isEmpty)
            try await space.answer(try #require(first.first).id, .no, by: .tester)
            #expect(try await comeTo([-1, -1, -1]))
            #expect(try await asked().isEmpty)

            // Asked again, as a no doesn't stick; allowed once, one of the three that waited goes.
            try await started(3)
            let second = try await asked()
            #expect(second.count == 1)
            try await space.answer(try #require(second.first).id, .once, by: .tester)
            #expect(try await comeTo([-1, -1, -1, 3]))

            // Spent: the two others asked again, as one request; allowed always, they go, and the
            // next asks nothing.
            let third = try await asked()
            #expect(third.count == 1 && third.first?.id != second.first?.id)
            try await space.answer(try #require(third.first).id, .always, by: .tester)
            #expect(try await comeTo([-1, -1, -1, 3, 3, 3]))
            try await started(1)
            #expect(try await comeTo([-1, -1, -1, 3, 3, 3, 3]))
            #expect(try await asked().isEmpty)
        }
    }

    /// A call an object's own work makes to another on another node, which it may not use yet,
    /// waits on its request there too: the refusal comes back at once, saying what it waits on,
    /// nothing is held between the nodes while it's asked, and once it's allowed the call goes on.
    @Test(
        .timeLimit(.minutes(2)),
        .disabled(
            "every object of the two test nodes lands on one node: the virtual actors' router seems to know only one of them"
        ))
    func anObjectsOwnCallWaitsOnItsRequestAcrossNodes() async throws {
        let counter =
            "actor CoffeeCounter {\n    var count = 0\n\n    func addCup() {\n        count += 1\n    }\n\n    func cups() -> Int {\n        count\n    }\n}"
        func reader(_ name: String) -> String {
            "actor \(name) {\n    let counter = CoffeeCounter(id: \"coffee-counter\")\n    var results: [Int] = []\n\n    func start() {\n        Task {\n            do {\n                results.append(try await counter.cups())\n            } catch {\n                results.append(-1)\n            }\n        }\n    }\n}"
        }
        let family = family
        let ann = ann
        let store = MemoryEventStore()
        try await withClusterSystem("first", store: store, hostsVirtualActors: true, people: [ann]) { first in
            try await withClusterSystem(
                "second", store: store, joining: first, hostsVirtualActors: true, people: [ann]
            ) { second in
                let space = try await Space.identified(by: family, on: first)
                // A reader on the other node from the counter: made until one is.
                let (counterID, readerID) = try await self.as(ann) {
                    let objects = try await DynamicObjects.of(family.address, on: first)
                    let counterID = try await objects.create(
                        name: "CoffeeCounter", spec: .new(try Script(code: counter, type: "CoffeeCounter")))
                    let coffee = try await objects.held(counterID)
                    for _ in 0..<3 { _ = try await coffee.respond("addCup", arguments: [:]) }
                    let uses = Uses(
                        interface: Uses.interface(of: [
                            Uses.Object(description: try await coffee.describe(), publishes: false)
                        ]),
                        objects: [ObjectIdentity(rawValue: "coffee-counter"): "CoffeeCounter"],
                        lasting: ["CoffeeCounter"])
                    // The router learns of the second node as the cluster's receptionist tells it.
                    for attempt in 1...40 {
                        let name = "CupReader\(attempt)"
                        let readerID = try await objects.create(
                            name: name, spec: .new(try Script(code: reader(name), type: name, uses: uses)))
                        if try await objects.held(readerID).id.node != coffee.id.node { return (counterID, readerID) }
                        try await Task.sleep(for: .milliseconds(500))
                    }
                    throw CodeProblem("no reader landed on the other node")
                }
                let wanted = Action.use(
                    try #require(DynamicObject.actorID(for: counterID, in: family.address).spaceActor))
                func results() async throws -> [Int64] {
                    try await self.as(ann) {
                        let read = try await DynamicObjects.of(family.address, on: second).held(readerID)
                            .read(property: "results")
                        return read.arrayValue?.compactMap { if case .integer(let value) = $0 { value } else { nil } }
                            ?? []
                    }
                }

                _ = try await self.as(ann) {
                    try await DynamicObjects.of(family.address, on: second).held(readerID).respond(
                        "start", arguments: [:])
                }
                var asked: [Request.Asked] = []
                for _ in 0..<100 where asked.isEmpty {
                    asked = try await space.waiting().filter { $0.actions == [wanted] }
                    if asked.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
                }
                #expect(asked.count == 1)
                // It waits: longer than a call between nodes may take, with nothing failed.
                try await Task.sleep(for: .seconds(6))
                #expect(try await results().isEmpty)

                try await space.answer(try #require(asked.first).id, .always, by: .tester)
                var got: [Int64] = []
                for _ in 0..<100 where got.isEmpty {
                    got = try await results()
                    if got.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
                }
                #expect(got == [3])
            }
        }
    }

    /// A follow refused says it may not follow, and asks nothing more; once the object is shared
    /// with it, it follows.
    @Test(.timeLimit(.minutes(2)))
    func aRefusedFollowSaysItMayNot() async throws {
        let counter =
            "actor CoffeeCounter {\n    var count = 0\n\n    @Event\n    struct CupAdded {\n        var count: Int\n    }\n\n    func addCup() {\n        count += 1\n        announce(CupAdded(count: count))\n    }\n}"
        let logger =
            "actor CupLogger {\n    @Subscribed var counter = CoffeeCounter(id: \"coffee-counter\")\n    var lastCount = 0\n\n    func onCupAdded(_ cupAdded: CoffeeCounter.CupAdded) {\n        lastCount = cupAdded.count\n    }\n}"
        let family = family
        let ann = ann
        try await withClusterSystem(
            "refused", store: MemoryEventStore(), hostsVirtualActors: true, people: [ann]
        ) { node in
            let space = try await Space.identified(by: family, on: node)
            let (counterID, loggerID) = try await self.as(ann) {
                let objects = try await DynamicObjects.of(family.address, on: node)
                let counterID = try await objects.create(
                    name: "CoffeeCounter", spec: .new(try Script(code: counter, type: "CoffeeCounter")))
                let uses = Uses(
                    interface: Uses.interface(of: [
                        Uses.Object(description: try await objects.held(counterID).describe(), publishes: true)
                    ]),
                    objects: [:], lasting: ["CoffeeCounter"])
                let loggerID = try await objects.create(
                    name: "CupLogger", spec: .new(try Script(code: logger, type: "CupLogger", uses: uses)))
                return (counterID, loggerID)
            }
            func notFollowing() async throws -> [NotFollowing] {
                try await self.as(ann) {
                    try await DynamicObjects.of(family.address, on: node).held(loggerID).notFollowing
                }
            }
            var asked: [Request.Asked] = []
            for _ in 0..<100 where asked.isEmpty {
                asked = try await space.waiting()
                if asked.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
            }
            try await space.answer(try #require(asked.first).id, .no, by: .tester)
            var said: [NotFollowing] = []
            for _ in 0..<100 where said != [NotFollowing(field: "counter", why: .notAllowed)] {
                said = try await notFollowing()
                try await Task.sleep(for: .milliseconds(100))
            }
            #expect(said == [NotFollowing(field: "counter", why: .notAllowed)])
            try await Task.sleep(for: .seconds(1))
            #expect(try await space.waiting().isEmpty)

            try await self.as(ann) {
                let objects = try await DynamicObjects.of(family.address, on: node)
                let coffee = try await objects.held(counterID)
                try await coffee.share(
                    with: Audience(try Party(DynamicObject.actorID(for: loggerID, in: family.address))), .read)
                let log = try await objects.held(loggerID)
                var heard = try await log.read(property: "lastCount")
                for _ in 0..<50 where heard == .integer(0) {
                    _ = try await coffee.respond("addCup", arguments: [:])
                    try await Task.sleep(for: .milliseconds(200))
                    heard = try await log.read(property: "lastCount")
                }
                #expect(heard != .integer(0))
            }
            #expect(try await notFollowing().isEmpty)
        }
    }

    /// An object that follows another keeps that work running, so it's on its node's running list
    /// and comes back as a node starts: as its own work, with what its space says it may do then.
    /// Nothing about what it may do was kept: what's shared with it is read anew.
    @Test(.timeLimit(.minutes(2)))
    func anObjectsOwnWorkComesBackAfterARestart() async throws {
        let store = MemoryEventStore()
        let running: @Sendable () -> RunningActors = {
            RunningActors(recovering: [DynamicObject.recovery, SpaceRequests.recovery])
        }
        let counter =
            "actor CoffeeCounter {\n    var count = 0\n\n    /// A cup was added.\n    @Event\n    struct CupAdded {\n        var count: Int\n    }\n\n    func addCup() {\n        count += 1\n        announce(CupAdded(count: count))\n    }\n}"
        let logger =
            "actor CupLogger {\n    @Subscribed var counter = CoffeeCounter(id: \"coffee-counter\")\n    var lastCount = 0\n\n    func onCupAdded(_ cupAdded: CoffeeCounter.CupAdded) {\n        lastCount = cupAdded.count\n    }\n}"
        let family = family
        let ann = ann

        let (counterID, loggerID, heardBefore) = try await withClusterSystem(
            "before", store: store, hostsVirtualActors: true, people: [ann],
            installing: { $0.plugins.install(plugin: running()) }
        ) { node in
            try await self.as(ann) {
                let objects = try await DynamicObjects.of(family.address, on: node)
                let counterID = try await objects.create(
                    name: "CoffeeCounter", spec: .new(try Script(code: counter, type: "CoffeeCounter")))
                let coffee = try await objects.held(counterID)
                let uses = Uses(
                    interface: Uses.interface(of: [
                        Uses.Object(description: try await coffee.describe(), publishes: true)
                    ]),
                    objects: [:], lasting: ["CoffeeCounter"])
                let loggerID = try await objects.create(
                    name: "CupLogger", spec: .new(try Script(code: logger, type: "CupLogger", uses: uses)))
                // The counter is shared with the logger itself, whose own work following is.
                try await coffee.share(
                    with: Audience(try Party(DynamicObject.actorID(for: loggerID, in: family.address))), .read)
                // It follows: a cup added reaches it.
                let log = try await objects.held(loggerID)
                for _ in 0..<100 {
                    _ = try await coffee.respond("addCup", arguments: [:])
                    if try await log.read(property: "lastCount") != .integer(0) { break }
                    try await Task.sleep(for: .milliseconds(200))
                }
                let heard = try await log.read(property: "lastCount")
                #expect(heard != .integer(0))
                return (counterID, loggerID, heard)
            }
        }

        // The node is gone, and another starts from the same journal: nothing calls the logger.
        try await withClusterSystem(
            "after", store: store, hostsVirtualActors: true, people: [ann],
            installing: { $0.plugins.install(plugin: running()) }
        ) { node in
            await node.runningActors.recover()
            // It follows again, as itself, with no one having called it: a cup added now reaches
            // it. Only then is it read, which would start it too late to hear that cup.
            try await Task.sleep(for: .seconds(2))
            try await self.as(ann) {
                let objects = try await DynamicObjects.of(family.address, on: node)
                _ = try await objects.held(counterID).respond("addCup", arguments: [:])
                try await Task.sleep(for: .seconds(1))
                #expect(try await objects.held(loggerID).read(property: "lastCount") != heardBefore)
            }
        }
    }
}
