import AttributedCalls
import DiscoverableActors
import DistributedCluster
import EventSourcing
import Foundation
import Hail
import ScopedEffect
import Testing
import TurgaiCalls
import TurgaiConversations
import TurgaiPeople
import VirtualActors

@testable import TurgaiObjects
@testable import TurgaiSpaces

/// What a page's code asks for on someone's behalf is decided at once, for them, through that
/// page: asked of whoever decides when no rule says, whoever they are; theirs through that page
/// alone once it's allowed for good; and gone with the page.
@Suite(.serialized)
struct PageRequestsTests {
    private let family = SpaceID()
    private var ann: CallScope { CallScope.member(UserID.ann, in: family) }
    private var bob: CallScope { CallScope.member(UserID.bob, in: family) }
    private var tester: CallScope { CallScope.admin(UserID.tester, in: family) }

    private static let forecast = "https://example.com/forecast?city=Berlin"
    private static let search = "https://example.com/search?name=Munich"

    /// A web whose gets the space decides, as the node's authority does.
    private let web = ToolsAPI(tools: [
        ToolsAPI.Tool(
            name: "Web", description: "Gets what's at a URL.",
            functions: [
                ToolsAPI.Function(
                    name: "get", description: "Gets what's at a URL.", input: Words.jsonSchema,
                    output: Echoed.jsonSchema
                ) { input, node in
                    let words = try JSONDecoder().decode(Words.self, from: try JSONEncoder().encode(input))
                    let effect = try Http().send(HttpRequest(method: .get, url: words.text, headers: nil, body: nil))
                    let got = try JSONDecoder().decode(
                        JSONValue.self, from: try JSONEncoder().encode(Echoed(bytes: Data(), heard: "")))
                    return try await withEffect(
                        effect, authority: TurgaiAuthority(deciding: .bySpace(node)), called: Http.SendTool.command
                    ) { token in
                        // As the real one runs: its request is decided again as it's sent.
                        try await token.withChild(effect.request) { _ in got }
                    }
                }
            ])
    ])

    private static func code(_ type: String) -> String {
        """
        actor \(type) {
            func read(url: String) async throws -> Int {
                _ = try await Tools.Web.get(Words(text: url))
                return 1
            }
        }
        """
    }

    /// What reading through a page came to.
    private enum Outcome: Equatable {
        case ran
        case asked(Request.ID)
        case refused
    }

    /// `person` reading `url` through `page`.
    private func read(_ url: String, through page: DynamicObject, for person: CallScope) async throws -> Outcome {
        do {
            _ = try await CallChain.asking(person, in: nil) {
                try await page.respond("read", arguments: ["url": .string(url)])
            }
            return .ran
        } catch let asked as EffectAsked {
            return .asked(try #require(DynamicObject.pending(in: asked)))
        } catch is EffectDenied {
            return .refused
        }
    }

    /// A node with the space, Ann and Bob its members and the tester deciding for it, and the
    /// pages `named`, each made by Ann, who lets everyone use them.
    private func pages(
        _ named: [String], _ body: (Space, DynamicObjects, [DynamicObject]) async throws -> Void
    ) async throws {
        let api = web
        let uses = Uses(interface: Uses.interface(of: [], tools: api.tools), objects: [:], lasting: [])
        let (ann, family) = (self.ann, self.family)
        try await withClusterSystem(
            "page-requests", store: MemoryEventStore(), hostsVirtualActors: true, people: [ann, bob],
            installing: { $0.plugins.install(plugin: ToolsAPIPlugin(api)) }
        ) { node in
            let objects = try await DynamicObjects.of(family.address, on: node)
            var made: [DynamicObject] = []
            for name in named {
                made.append(
                    try await CallChain.asking(ann, in: nil) {
                        let id = try await objects.create(
                            name: name, spec: .new(try Script(code: Self.code(name), type: name, uses: uses)))
                        let page = try await objects.held(id)
                        try await page.share(with: .everyone, .read)
                        return page
                    })
            }
            try await body(try await Space.identified(by: family, on: node), objects, made)
        }
    }

    /// Asked of whoever decides, it comes back at once, for a member and for an admin alike: what
    /// an admin may run themselves says nothing of what a page does for them. It's one question
    /// for whoever asks, through that page, at that site.
    @Test(.timeLimit(.minutes(1)))
    func whateverAPageDoesForSomeoneIsAsked() async throws {
        try await pages(["Weather"]) { space, _, pages in
            guard case .asked(let first) = try await read(Self.forecast, through: pages[0], for: ann) else {
                Issue.record("a member's wasn't asked")
                return
            }
            #expect(try await read(Self.search, through: pages[0], for: ann) == .asked(first))
            guard case .asked(let admins) = try await read(Self.forecast, through: pages[0], for: tester) else {
                Issue.record("an admin's wasn't asked")
                return
            }
            #expect(admins != first)
            let waiting = try await space.waiting()
            #expect(waiting.map(\.id) == [first, admins])
            #expect(waiting.first?.through == .object(try #require(pages[0].id.virtualActorID?.spaceActor)))
            #expect(waiting.first?.stopped == nil)
        }
    }

    /// Allowed for good, it's theirs through that page, anywhere at the site: not through another
    /// page, and not someone else's.
    @Test(.timeLimit(.minutes(1)))
    func alwaysIsTheirsThroughThatPage() async throws {
        try await pages(["Weather", "News"]) { space, _, pages in
            guard case .asked(let asked) = try await read(Self.forecast, through: pages[0], for: ann) else {
                Issue.record("it wasn't asked")
                return
            }
            try await space.answer(asked, .always, by: .tester)
            #expect(try await space.waiting().isEmpty)
            #expect(try await read(Self.forecast, through: pages[0], for: ann) == .ran)
            #expect(try await read(Self.search, through: pages[0], for: ann) == .ran)
            #expect(try await read(Self.forecast, through: pages[1], for: ann) != .ran)
            #expect(try await read(Self.forecast, through: pages[0], for: bob) != .ran)
        }
    }

    /// Allowed once, with no one's work stopped for it, the next time it's asked for runs, and
    /// none after: asked for again, it's asked again.
    @Test(.timeLimit(.minutes(1)))
    func onceIsTheNextTryAndNoneAfter() async throws {
        try await pages(["Weather"]) { space, _, pages in
            guard case .asked(let asked) = try await read(Self.forecast, through: pages[0], for: ann) else {
                Issue.record("it wasn't asked")
                return
            }
            try await space.answer(asked, .once, by: .tester)
            #expect(try await read(Self.forecast, through: pages[0], for: ann) == .ran)
            guard case .asked(let again) = try await read(Self.forecast, through: pages[0], for: ann) else {
                Issue.record("what was allowed once ran twice")
                return
            }
            #expect(again != asked)
        }
    }

    /// Refused this time, it's asked again the next; never allowed, it's refused, and no one is
    /// asked again.
    @Test(.timeLimit(.minutes(1)))
    func noAsksAgainAndNeverDoesnt() async throws {
        try await pages(["Weather"]) { space, _, pages in
            guard case .asked(let asked) = try await read(Self.forecast, through: pages[0], for: ann) else {
                Issue.record("it wasn't asked")
                return
            }
            try await space.answer(asked, .no, by: .tester)
            guard case .asked(let again) = try await read(Self.forecast, through: pages[0], for: ann) else {
                Issue.record("after a no, it wasn't asked again")
                return
            }
            try await space.answer(again, .never, by: .tester)
            #expect(try await read(Self.forecast, through: pages[0], for: ann) == .refused)
            #expect(try await space.waiting().isEmpty)
        }
    }

    /// An answer by someone who doesn't decide for the space counts for nothing.
    @Test(.timeLimit(.minutes(1)))
    func onlyWhoeverDecidesAnswers() async throws {
        try await pages(["Weather"]) { space, _, pages in
            guard case .asked(let asked) = try await read(Self.forecast, through: pages[0], for: ann) else {
                Issue.record("it wasn't asked")
                return
            }
            try await space.answer(asked, .always, by: .ann)
            #expect(try await space.waiting().map(\.id) == [asked])
            #expect(try await read(Self.forecast, through: pages[0], for: ann) == .asked(asked))
        }
    }

    /// A page that's removed takes what it was allowed with it, and what was asked through it: one
    /// made later under its name is asked for again.
    @Test(.timeLimit(.minutes(1)))
    func aPageThatsRemovedTakesWhatItWasAllowedWithIt() async throws {
        try await pages(["Weather"]) { space, objects, pages in
            let (ann, api) = (self.ann, web)
            guard case .asked(let asked) = try await read(Self.forecast, through: pages[0], for: ann) else {
                Issue.record("it wasn't asked")
                return
            }
            try await space.answer(asked, .always, by: .tester)
            #expect(try await read(Self.forecast, through: pages[0], for: ann) == .ran)
            // Something else still waits through it.
            guard case .asked = try await read("https://other.example/", through: pages[0], for: ann) else {
                Issue.record("another site wasn't asked")
                return
            }

            let uses = Uses(interface: Uses.interface(of: [], tools: api.tools), objects: [:], lasting: [])
            let again = try await CallChain.asking(ann, in: nil) {
                try await objects.remove(ObjectIdentity(rawValue: "weather"))
                let id = try await objects.create(
                    name: "Weather", spec: .new(try Script(code: Self.code("Weather"), type: "Weather", uses: uses)))
                return try await objects.held(id)
            }
            #expect(try await space.waiting().isEmpty)
            guard case .asked = try await read(Self.forecast, through: again, for: ann) else {
                Issue.record("a page made again under its name had what the old one was allowed")
                return
            }
        }
    }

    /// What work goes through, and whose work stops for what it asks, as the actors it went
    /// through say: the last object or bot it reached; and the bot whose answering it's part of,
    /// or an object working by itself.
    @Test func whatWorkGoesThroughIsTheLastPageOrBotItReached() throws {
        let space = family.address
        let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init("c")).address(in: space)
        let person = UserID.ann.actor.id
        let bot = VirtualActorID("answering", "helper", in: chat.id)
        let agent = AgentPlace.answering(Role("helper"), in: chat).id
        let weather = DynamicObject.actorID(for: ObjectIdentity(rawValue: "weather"), in: space)
        let page = try #require(weather.spaceActor)

        // A bot's own call; a page the bot called; a page someone uses; a page working by itself.
        #expect(Space.through([person, chat.id, bot, agent], in: space) == .bot("helper"))
        #expect(Space.through([person, chat.id, bot, agent, weather], in: space) == .object(page))
        #expect(Space.through([weather], in: space) == .object(page))
        #expect(Space.through([person], in: space) == nil)
        #expect(Space.through([weather], in: SpaceID().address) == nil)

        #expect(Space.stopped([person, chat.id, bot, agent, weather], for: .person(UserID.ann.actor)) == bot.spaceActor)
        #expect(Space.stopped([weather], for: .person(UserID.ann.actor)) == nil)
        #expect(Space.stopped([weather], for: .actor(page)) == page)
    }
}
