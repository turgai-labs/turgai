import Foundation
import struct Hail.NonEmpty
import Testing
import TurgaiAgents
import TurgaiCalls
import TurgaiPeople
import TurgaiSpaces

@testable import TurgaiObjects

/// What's asked of a space: its requests ask whoever decides once for each need, keep what's
/// allowed once until it's spent, close what's no longer needed, and agree to what the space's
/// policy agrees to without asking. Its space says who may answer, and shares what an answer shares.
struct SpaceRequestsTests {
    private let family = SpaceID()
    private let ann = UserID.ann
    private let bob = UserID.bob
    private let cat = UserID.cat
    private let forecast = ExactRequest.http(method: "GET", url: "https://example.com/forecast", body: Data())
    private let helper = Bot(
        name: BotName("Helper")!, instructions: "",
        models: NonEmpty(BotModel(
            location: .server(
                ModelServer(software: .ollama, address: .localOllama, key: nil, context: .chosen(.standard))),
            name: ModelName("llama3")!, abilities: [.text])))

    // MARK: The space

    private func run(_ commands: [SpaceCommand], from state: SpaceState) throws -> SpaceState {
        try commands.reduce(state) { state, command in
            SpaceDecider.evolve(state, try SpaceDecider.decide(command, state))
        }
    }

    /// The family space, made by Ann, with Bob and Cat members.
    private func family(_ more: [SpaceCommand] = []) throws -> SpaceState.Space {
        let made = try run(
            [
                .make(named: SpaceName("Family")!, by: ann, bot: helper), .admit(bob, into: NonEmptySet(.members)),
                .admit(cat, into: NonEmptySet(.members)),
            ] + more,
            from: SpaceDecider.initial(family))
        return try #require(made.space)
    }

    /// `space` once it shares what answering `open` as `answer` shares.
    private func answered(_ open: AccessRequest, _ answer: AccessAnswer, in space: SpaceState.Space) throws
        -> SpaceState.Space
    {
        guard let sharing = space.sharing(for: open, answer) else { return space }
        let state = SpaceDecider.evolve(.active(space), try SpaceDecider.decide(.share(sharing), .active(space)))
        return try #require(state.space)
    }

    // MARK: Its requests

    private func run(_ commands: [RequestsCommand], from state: RequestsState) -> RequestsState {
        commands.reduce(state) { state, command in
            RequestsDecider.evolve(state, RequestsDecider.decide(command, state))
        }
    }

    private var none: RequestsState { RequestsDecider.initial(family) }

    /// `asker` needing the forecast, as the request `id`.
    private func needing(_ id: AccessRequestID, by asker: Party? = nil, _ request: ExactRequest? = nil)
        -> RequestsCommand
    {
        .decide(request ?? forecast, by: asker ?? .person(bob.actor), id: id, in: nil)
    }

    private func waiting(_ id: AccessRequestID, by asker: Party? = nil) -> AccessRequest {
        AccessRequest(id: id, request: forecast, by: asker ?? .person(bob.actor), place: nil, standing: .waiting)
    }

    // MARK: Asking

    @Test func anAdminsOwnRequestRunsAndAMembersIsAsked() throws {
        let space = try family()
        #expect(try space.allows(forecast, for: .person(ann.actor)))
        #expect(try !space.allows(forecast, for: .person(bob.actor)))
        let id = AccessRequestID(UUID())
        #expect(RequestsDecider.decide(needing(id), none) == [.asked(waiting(id))])
    }

    /// What waits is asked oldest first, whatever its id; answered, the rest keep their order.
    @Test func whatWaitsIsAskedOldestFirst() throws {
        let later = AccessRequestID(try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001")))
        let first = AccessRequestID(try #require(UUID(uuidString: "F0000000-0000-0000-0000-000000000000")))
        let last = AccessRequestID(try #require(UUID(uuidString: "80000000-0000-0000-0000-000000000000")))
        let lookup = ExactRequest.http(method: "GET", url: "https://example.com/a", body: Data())
        let other = ExactRequest.http(method: "GET", url: "https://example.com/b", body: Data())
        let asked = run([needing(first), needing(later, by: nil, lookup), needing(last, by: nil, other)], from: none)
        #expect(asked.waiting.map(\.id) == [first, later, last])
        #expect(run([.answer(later, .no, sharing: nil)], from: asked).waiting.map(\.id) == [first, last])
    }

    /// Asked in a conversation, an HTTP request says what answering Always allows: its endpoint, not
    /// only the one query asked now.
    @Test func aRequestSaysWhatAlwaysAllows() {
        let lookup = AccessRequest(
            id: AccessRequestID(UUID()),
            request: .http(method: "GET", url: "https://example.com/search?name=Munich", body: Data()),
            by: .person(bob.actor), place: nil, standing: .waiting)
        #expect(
            lookup.words == """
                May I: GET https://example.com/search?name=Munich?
                Always allows GET https://example.com/search, with any query.
                """)
        let read = AccessRequest(
            id: AccessRequestID(UUID()), request: .readFile(path: "/a"), by: .person(bob.actor), place: nil,
            standing: .waiting)
        #expect(read.words == "May I: read /a?")
    }

    @Test func aRequestStillWaitingIsTheSameOne() {
        let id = AccessRequestID(UUID())
        let asked = run([needing(id)], from: none)
        #expect(RequestsDecider.decide(needing(AccessRequestID(UUID())), asked).isEmpty)
        #expect(asked.request(for: forecast, by: .person(bob.actor))?.id == id)
    }

    @Test func refusedItCanBeAskedAgain() {
        let id = AccessRequestID(UUID())
        let refused = run([needing(id), .answer(id, .no, sharing: nil)], from: none)
        let again = AccessRequestID(UUID())
        #expect(RequestsDecider.decide(needing(again), refused) == [.asked(waiting(again))])
    }

    // MARK: Answering

    @Test func onlyWhoeverDecidesMayAnswer() throws {
        let space = try family()
        #expect(!space.mayAnswer(forecast, bob))
        #expect(!space.mayAnswer(forecast, .dad))
        #expect(space.mayAnswer(forecast, ann))
    }

    @Test func aGroupThatMayAnswerDecides() throws {
        let parents = GroupID("parents")!
        let space = try family([
            .makeGroup(parents, Permissions(requests: .answer), by: ann),
            .place(cat, inGroups: NonEmptySet(.members, [parents]), by: ann),
        ])
        #expect(space.mayAnswer(forecast, cat))
    }

    @Test func alwaysSharesItWithWhoeverAsked() throws {
        let id = AccessRequestID(UUID())
        let space = try answered(waiting(id), .always, in: try family())
        #expect(try space.scope(of: bob).allows(forecast))
        // Only with Bob, and nothing waits.
        #expect(try !space.scope(of: cat).allows(forecast))
        let requests = run(
            [needing(id), .answer(id, .always, sharing: try family().sharing(for: waiting(id), .always))], from: none)
        #expect(requests.requests.isEmpty)
    }

    @Test func everyoneSharesItWithTheGroupsOfWhoeverAsked() throws {
        let space = try answered(waiting(AccessRequestID(UUID())), .everyone, in: try family())
        #expect(try space.scope(of: bob).allows(forecast))
        #expect(try space.scope(of: cat).allows(forecast))
    }

    /// A guest doesn't have what's shared with the members' groups: they're in a group of their own.
    @Test func whatsSharedWithEveryoneIsntAGuests() throws {
        let guest = UserID.guest(UUID())
        let withGuest = try family([
            .setPermissions(.guests, Permissions(bots: .use), by: ann), .admit(guest, into: NonEmptySet(.guests)),
        ])
        let space = try answered(waiting(AccessRequestID(UUID())), .everyone, in: withGuest)
        #expect(try space.scope(of: bob).allows(forecast))
        #expect(try !space.scope(of: guest).allows(forecast))
    }

    /// Allowed from now on, an HTTP request allows its endpoint, whatever the query asks: not
    /// another path, nor another method. Allowed once, it's exactly the request that was asked.
    @Test func alwaysAllowsTheEndpointAndOnceTheRequest() throws {
        func get(_ url: String, method: String = "GET") -> ExactRequest {
            .http(method: method, url: url, body: Data())
        }
        let munich = get("https://example.com/forecast?city=Munich")
        let open = AccessRequest(
            id: AccessRequestID(UUID()), request: munich, by: .person(bob.actor), place: nil, standing: .waiting)
        let bobs = try answered(open, .always, in: try family()).scope(of: bob)
        #expect(bobs.allows(get("https://example.com/forecast?city=Berlin")))
        #expect(bobs.allows(get("https://example.com/forecast")))
        #expect(!bobs.allows(get("https://example.com/search?city=Berlin")))
        #expect(!bobs.allows(get("https://example.com/forecast?city=Berlin", method: "POST")))

        let once = AccessRequestID(UUID())
        let allowedOnce = run([needing(once, munich), .answer(once, .once, sharing: nil)], from: none)
        let next = try family().scope(of: bob).allowingOnce(
            Set(allowedOnce.requests.values.filter { $0.standing == .allowedOnce }.map(\.request)))
        #expect(next.allows(munich))
        #expect(!next.allows(get("https://example.com/forecast?city=Berlin")))
    }

    // MARK: Once

    @Test func onceGoesToExactlyTheOneThatAsked() throws {
        let id = AccessRequestID(UUID())
        let clock = try Party(DynamicObject.actorID(for: ObjectIdentity(rawValue: "clock"), in: family.address))
        let once = run([needing(id, by: clock), .answer(id, .once, sharing: nil)], from: none)
        #expect(RequestsDecider.decide(.spendOnce(for: .person(bob.actor)), once).isEmpty)
        #expect(RequestsDecider.decide(.spendOnce(for: clock), once) == [.spent(id)])
    }

    @Test func onceIsSpentByTheNextWorkAndNoneAfter() {
        let id = AccessRequestID(UUID())
        let once = run([needing(id), .answer(id, .once, sharing: nil)], from: none)
        #expect(RequestsDecider.decide(.spendOnce(for: .person(bob.actor)), once) == [.spent(id)])
        let after = run([.spendOnce(for: .person(bob.actor))], from: once)
        #expect(RequestsDecider.decide(.spendOnce(for: .person(bob.actor)), after).isEmpty)
        // A call needing it again, while it's there, spends it instead of asking.
        #expect(RequestsDecider.decide(needing(AccessRequestID(UUID())), once) == [.spent(id)])
    }

    // MARK: Ending without an answer

    /// A request to use one of its objects ends with no answer once nothing waits for one: as
    /// satisfied, when the object is shared with whoever asked; as withdrawn, when they no longer
    /// need it, or the object is gone. Whoever asked, one of its own actors, is told.
    @Test func aRequestToUseAnObjectEndsWithoutAnAnswer() throws {
        let log = try Party(DynamicObject.actorID(for: ObjectIdentity(rawValue: "coffee-log"), in: family.address))
        let counter = try #require(
            DynamicObject.actorID(for: ObjectIdentity(rawValue: "coffee-counter"), in: family.address).spaceActor)
        let use = ExactRequest.use(counter)
        let id = AccessRequestID(UUID())
        let asked = run([needing(id, by: log, use)], from: none)
        #expect(asked.requests[id]?.standing == .waiting)

        #expect(RequestsDecider.decide(.close([AccessRequestID(UUID())], .satisfied), asked).isEmpty)
        #expect(RequestsDecider.decide(.close([id], .satisfied), asked) == [.closed(id, .satisfied)])
        #expect(RequestsDecider.decide(.withdraw(use, by: log), asked) == [.closed(id, .withdrawn)])
        #expect(RequestsDecider.decide(.withdraw(use, by: .person(bob.actor)), asked).isEmpty)
        #expect(RequestsDecider.decide(.usedRemoved(counter), asked) == [.closed(id, .withdrawn)])

        let satisfied = run([.close([id], .satisfied)], from: asked)
        #expect(satisfied.requests[id] == nil)
        #expect(satisfied.untold[id] == Untold(asker: log, ended: .decideAgain))
        #expect(run([.usedRemoved(counter)], from: asked).untold[id] == Untold(asker: log, ended: .refused))
    }

    // MARK: Telling

    /// An answer to one of its own actors is kept to be told, as how it ended, and what it shares
    /// to be shared, until each is done: a person's turn learns it its own way.
    @Test func whatAnAnswerChangesIsKeptUntilItsDone() throws {
        let clock = try Party(DynamicObject.actorID(for: ObjectIdentity(rawValue: "clock"), in: family.address))
        let sharing = Sharing(Grant(covering: forecast), with: [Audience(clock)])
        for (answer, ended) in [(AccessAnswer.always, RequestEnd.decideAgain), (.once, .granted), (.no, .refused)] {
            let id = AccessRequestID(UUID())
            let state = run(
                [needing(id, by: clock), .answer(id, answer, sharing: answer == .always ? sharing : nil)], from: none)
            #expect(state.untold[id] == Untold(asker: clock, ended: ended))
            #expect(state.toShare[id] == (answer == .always ? sharing : nil))
            #expect(state.hasNotices)
        }
        let id = AccessRequestID(UUID())
        let bobs = run([needing(id), .answer(id, .always, sharing: nil)], from: none)
        #expect(bobs.untold.isEmpty)

        // Allowed once and told, it's spent by the calls that waited; with none, it stays.
        let once = run([needing(id, by: clock), .answer(id, .once, sharing: nil)], from: none)
        #expect(RequestsDecider.decide(.told(id, spent: true), once) == [.told(id), .spent(id)])
        #expect(RequestsDecider.decide(.told(id, spent: false), once) == [.told(id)])
        #expect(!run([.told(id, spent: false)], from: once).hasNotices)
        #expect(RequestsDecider.decide(.told(id, spent: false), run([.told(id, spent: false)], from: once)).isEmpty)
    }

    // MARK: The policy

    /// What its policy agrees to is allowed without asking: always agreeing, every request;
    /// otherwise, those of the kinds it agrees to.
    @Test func whatThePolicyAgreesToIsntAsked() {
        let http = run([.setPolicy(RequestPolicy(alwaysAgrees: false, agreed: [.http]))], from: none)
        #expect(RequestsDecider.decide(needing(AccessRequestID(UUID())), http).isEmpty)
        let write = ExactRequest.writeFile(path: "/notes", content: "hi")
        let id = AccessRequestID(UUID())
        #expect(
            RequestsDecider.decide(needing(id, write), http) == [
                .asked(
                    AccessRequest(id: id, request: write, by: .person(bob.actor), place: nil, standing: .waiting))
            ])

        let always = run([.setPolicy(RequestPolicy(alwaysAgrees: true, agreed: [.http]))], from: http)
        #expect(RequestsDecider.decide(needing(AccessRequestID(UUID()), write), always).isEmpty)
        // Off again, the kinds it agrees to are as they were.
        let off = run([.setPolicy(RequestPolicy(alwaysAgrees: false, agreed: [.http]))], from: always)
        #expect(RequestsDecider.decide(needing(AccessRequestID(UUID())), off).isEmpty)
        #expect(!RequestsDecider.decide(needing(AccessRequestID(UUID()), write), off).isEmpty)
    }

    /// Agreeing to a kind closes what waits of it, as satisfied: whoever of its own actors waited
    /// decides again. The same policy again changes nothing.
    @Test func agreeingClosesWhatWaits() throws {
        let clock = try Party(DynamicObject.actorID(for: ObjectIdentity(rawValue: "clock"), in: family.address))
        let id = AccessRequestID(UUID())
        let asked = run([needing(id, by: clock)], from: none)
        let policy = RequestPolicy(alwaysAgrees: false, agreed: [.http])
        #expect(RequestsDecider.decide(.setPolicy(policy), asked) == [.policySet(policy), .closed(id, .satisfied)])
        let agreed = run([.setPolicy(policy)], from: asked)
        #expect(agreed.untold[id] == Untold(asker: clock, ended: .decideAgain))
        #expect(RequestsDecider.decide(.setPolicy(policy), agreed).isEmpty)
    }
}
