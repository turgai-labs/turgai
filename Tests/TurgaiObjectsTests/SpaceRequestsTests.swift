import Foundation
import Hail
import ScopedEffect
import Testing
import TurgaiAgents
import TurgaiCalls
import TurgaiPeople
import TurgaiSpaces

@testable import TurgaiObjects

/// What a space lets be done, and what's asked of it. A grant is a tool's command and where; a
/// space's rules say what may be done and what never may, for whom and through what, from now on
/// or one time. With none, whoever decides is asked, and a request waits: answered, or closed with
/// no answer, it's ended, and whoever's work stopped for it is told.
struct SpaceRequestsTests {
    private let family = SpaceID()
    private let ann = UserID.ann
    private let bob = UserID.bob
    private let cat = UserID.cat
    private let forecast = Actions.http("https://example.com/forecast?city=Berlin")
    private let search = Actions.http("https://example.com/search?name=Munich")
    private let elsewhere = Actions.http("https://other.example/forecast")
    private let helper = Bot(
        name: BotName("Helper")!, instructions: "",
        models: NonEmpty(BotModel(
            location: .server(
                ModelServer(software: .ollama, address: .localOllama, key: nil, context: .chosen(.standard))),
            name: ModelName("llama3")!, abilities: [.text])))

    private func page(_ name: String) -> SpaceActor {
        SpaceActor(in: family.address, .init("object", name))
    }
    private var weather: Through { .object(page("weather")) }
    private var news: Through { .object(page("news")) }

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

    /// `space` once answering `open` as `answer` made its rules.
    private func answered(_ open: Request.Asked, _ answer: Request.Answer, in space: SpaceState.Space) throws
        -> SpaceState.Space
    {
        let state = try run(space.rules(answering: open, answer).map(SpaceCommand.rule), from: .active(space))
        return try #require(state.space)
    }

    /// What Bob's work asks for through the weather page, unless said otherwise.
    private func asked(
        _ actions: Action..., by asker: Party? = nil, through: Through? = nil, stopped: SpaceActor? = nil
    ) -> Request.Asked {
        Request.Asked(
            id: Request.ID(UUID()), actions: actions.isEmpty ? [forecast] : actions, by: asker ?? .person(bob.actor),
            through: through ?? weather, stopped: stopped)
    }

    private func read<Value: Decodable>(_ json: String) throws -> Value {
        try JSONDecoder().decode(Value.self, from: Data(json.utf8))
    }

    private func kept(_ value: some Encodable) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    // MARK: What a grant is about

    /// The HTTP tool's command is named by its tool: nothing else names it.
    @Test func aCommandIsNamedByItsTool() {
        #expect(Http.SendTool.command == CommandName(tool: "http", command: "send"))
        #expect(forecast.command == Http.SendTool.command)
        #expect("\(forecast.grant)" == "http.send at example.com")
        #expect("\(forecast)" == "GET https://example.com/forecast?city=Berlin")
    }

    /// A grant for the HTTP tool's command is about its host: any path, query and method there,
    /// and nothing at another host, or at one whose name only starts the same.
    @Test func aHostCoversWhateverIsAskedOfIt() {
        let grant = forecast.grant
        #expect(grant == Grant(Http.SendTool.command, scope: ["example.com"]))
        #expect(grant.covers(search))
        #expect(grant.covers(Actions.http("https://EXAMPLE.com")))
        #expect(grant.covers(Actions.http("https://example.com/forecast", .post)))
        #expect(!grant.covers(elsewhere))
        #expect(!grant.covers(Actions.http("https://example.com.evil.test/forecast")))
        #expect(!grant.covers(Actions.http("https://example.com:8443/forecast")))
        // Another command's, at the same place, isn't the HTTP tool's.
        let bare = NetworkEffect(host: "example.com", operation: "get", request: NetworkRequest(url: "https://example.com"))
        #expect(!grant.covers(Action(bare)))
        // With no scope, it's the command wherever it goes.
        #expect(Grant(Http.SendTool.command).covers(forecast) && Grant(Http.SendTool.command).covers(elsewhere))
    }

    /// A grant for a file is about what's done with it, whatever is written: a folder's is about
    /// everything under it, and nothing a path reaches by going back up.
    @Test func aFileCoversWhateverIsWrittenAndAFolderWhatsUnderIt() {
        func file(_ action: FileEffect.Action, _ path: String, _ content: String? = nil) -> Action {
            Action(FileEffect(path: path, action: action, content: content))
        }
        let write = file(.write, "/notes/today.txt", "one").grant
        #expect(write.covers(file(.write, "/notes/today.txt", "two")))
        #expect(!write.covers(file(.read, "/notes/today.txt")))
        #expect(!write.covers(file(.write, "/notes/tomorrow.txt", "one")))

        let folder = Grant(file(.read, "/notes").command, scope: ["notes"])
        #expect(folder.covers(file(.read, "/notes/today.txt")))
        #expect(folder.covers(file(.read, "/notes/old/../today.txt")))
        #expect(!folder.covers(file(.read, "/notes/../secrets.txt")))
        #expect(!folder.covers(file(.read, "/notes-private/today.txt")))
    }

    /// A command run in a terminal is about exactly itself.
    @Test func aCommandRunIsExactlyItself() {
        func run(_ arguments: String...) -> Action {
            Action(TerminalEffect(command: "ls", arguments: arguments, cwd: "/notes"))
        }
        #expect(run("-l").grant == run("-l").exactly)
        #expect(run("-l").grant.covers(run("-l")))
        #expect(!run("-l").grant.covers(run("-a")))
    }

    /// A command of a tool nothing here knows is asked for and ruled on like any other: by its
    /// name, and where it goes, or nowhere in particular.
    @Test func aCommandNothingHereKnowsIsAskedForLikeAnyOther() throws {
        let capture = CommandName(tool: "camera", command: "capture")
        let picture = Action(capture, at: EffectPlace(words: "take a picture"))
        #expect(picture.grant == Grant(capture) && "\(picture.grant)" == "camera.capture")
        #expect(picture.grant.covers(Action(capture, at: EffectPlace(words: "take another"))))
        #expect(!picture.grant.covers(Action(CommandName(tool: "camera", command: "record"), at: EffectPlace(words: "film"))))
        #expect(asked(picture).words == "May weather: take a picture?")

        let space = try answered(asked(picture), .always, in: try family())
        #expect(try space.decision(on: picture, for: .person(bob.actor), through: weather) == true)
        #expect(try space.decision(on: forecast, for: .person(bob.actor), through: weather) == nil)
    }

    // MARK: What a space's rules say

    /// What someone may do by their role says nothing of what a page or a bot does for them: an
    /// admin runs any request themselves, and is asked like anyone when it goes through a page.
    @Test func aRoleCoversOnlyWhatSomeoneDoesThemselves() throws {
        let space = try family()
        #expect(try space.decision(on: forecast, for: .person(ann.actor), through: nil) == true)
        #expect(try space.decision(on: forecast, for: .person(ann.actor), through: weather) == nil)
        #expect(try space.decision(on: forecast, for: .person(ann.actor), through: .bot("helper")) == nil)
        #expect(try space.decision(on: forecast, for: .person(bob.actor), through: nil) == nil)
    }

    /// Answered for good, it may run for whoever asked, through what they asked through, anywhere
    /// at the site: not through another page, and not for someone else.
    @Test func alwaysIsForWhoeverAskedThroughWhatTheyAskedThrough() throws {
        let space = try answered(asked(), .always, in: try family())
        #expect(try space.decision(on: forecast, for: .person(bob.actor), through: weather) == true)
        #expect(try space.decision(on: search, for: .person(bob.actor), through: weather) == true)
        #expect(try space.decision(on: elsewhere, for: .person(bob.actor), through: weather) == nil)
        #expect(try space.decision(on: forecast, for: .person(bob.actor), through: news) == nil)
        #expect(try space.decision(on: forecast, for: .person(cat.actor), through: weather) == nil)
        // Through a page, it's nothing they may through anything.
        #expect(try !space.scope(of: bob).allows(forecast))
    }

    @Test func everyoneIsForTheGroupsOfWhoeverAsked() throws {
        let space = try answered(asked(), .everyone, in: try family())
        #expect(try space.decision(on: forecast, for: .person(cat.actor), through: weather) == true)
        #expect(try space.decision(on: forecast, for: .person(cat.actor), through: news) == nil)
    }

    /// A guest isn't in the members' groups: what's allowed everyone there isn't theirs.
    @Test func whatsAllowedEveryoneIsntAGuests() throws {
        let guest = UserID.guest(UUID())
        let withGuest = try family([
            .setPermissions(.guests, Permissions(bots: .use), by: ann), .admit(guest, into: NonEmptySet(.guests)),
        ])
        let space = try answered(asked(), .everyone, in: withGuest)
        #expect(try space.decision(on: forecast, for: .person(guest.actor), through: weather) == nil)
    }

    /// Never allowed, it isn't asked again; and it counts before what allows it, so what's allowed
    /// everyone isn't whoever's it was never allowed.
    @Test func neverCountsBeforeWhatAllowsIt() throws {
        let never = try answered(asked(), .never, in: try family())
        #expect(try never.decision(on: search, for: .person(bob.actor), through: weather) == false)
        let both = try answered(asked(by: .person(cat.actor)), .everyone, in: never)
        #expect(try both.decision(on: forecast, for: .person(bob.actor), through: weather) == false)
        #expect(try both.decision(on: forecast, for: .person(cat.actor), through: weather) == true)
    }

    /// A later answer about the same takes the place of the earlier one.
    @Test func aLaterRuleTakesThePlaceOfAnEarlierOne() throws {
        let asked = asked()
        let space = try answered(asked, .always, in: try answered(asked, .never, in: try family()))
        #expect(space.rules.count == 1)
        #expect(try space.decision(on: forecast, for: .person(bob.actor), through: weather) == true)
    }

    /// No makes no rule. Once makes one for one time, for whoever asked, through what they asked
    /// through: what it allows uses it up, and asked for again, nothing decides it.
    @Test func onceIsARuleForOneTime() throws {
        let open = asked()
        #expect(try family().rules(answering: open, .no).isEmpty)
        let once = Rule(forecast.grant, for: .person(bob.actor), through: weather, allows: true, once: true)
        #expect(try family().rules(answering: open, .once) == [once])

        let space = try answered(open, .once, in: try family())
        #expect(try space.decision(on: search, for: .person(bob.actor), through: weather) == true)
        #expect(try space.decision(on: forecast, for: .person(cat.actor), through: weather) == nil)
        #expect(try space.decision(on: forecast, for: .person(bob.actor), through: news) == nil)
        // It's nothing from now on.
        #expect(try space.decision(on: forecast, for: .person(bob.actor), through: weather, lasting: true) == nil)
        #expect(try space.ruleUsed(by: search, for: .person(bob.actor), through: weather) == once)

        let used = try #require(try run([.useUp(once)], from: .active(space)).space)
        #expect(try used.decision(on: forecast, for: .person(bob.actor), through: weather) == nil)
        #expect(try SpaceDecider.decide(.useUp(once), .active(used)).isEmpty)
    }

    /// Allowed from now on as well, what's done uses up no rule for one time; and a rule from now
    /// on is never used up.
    @Test func whatsAllowedFromNowOnUsesNothingUp() throws {
        let once = try answered(asked(), .once, in: try family())
        let both = try answered(asked(), .always, in: once)
        #expect(try both.ruleUsed(by: forecast, for: .person(bob.actor), through: weather) == nil)
        let always = Rule(forecast.grant, for: .person(bob.actor), through: weather, allows: true)
        #expect(try SpaceDecider.decide(.useUp(always), .active(both)).isEmpty)
    }


    /// A page that's gone takes its rules with it: what goes through it, and what it may working
    /// by itself. One made later under its name starts with none.
    @Test func aPageThatsGoneTakesItsRulesWithIt() throws {
        let itself = Party.actor(page("weather"))
        var space = try answered(asked(), .always, in: try family())
        space = try answered(asked(by: itself), .always, in: space)
        space = try answered(asked(through: news), .always, in: space)
        #expect(try space.decision(on: forecast, for: itself, through: weather) == true)

        let after = try #require(try run([.dropRules(through: weather)], from: .active(space)).space)
        #expect(try after.decision(on: forecast, for: .person(bob.actor), through: weather) == nil)
        #expect(try after.decision(on: forecast, for: itself, through: weather) == nil)
        #expect(try after.decision(on: forecast, for: .person(bob.actor), through: news) == true)
        #expect(try SpaceDecider.decide(.dropRules(through: weather), .active(after)).isEmpty)
    }

    /// What a space shared before it had rules still allows what it did: a person through anything,
    /// and one of its own actors as its own work.
    @Test func whatWasSharedBeforeStillAllowsIt() throws {
        let itself = Party.actor(page("weather"))
        let before = Grant(Http.SendTool.command, scope: ["example.com", "forecast"])
        let space = try #require(
            SpaceDecider.evolve(
                .active(try family()),
                [
                    .shared(Sharing(before, with: [.person(bob.actor)])),
                    .shared(Sharing(before, with: [Audience(itself)])),
                ]
            ).space)
        #expect(try space.decision(on: forecast, for: .person(bob.actor), through: news) == true)
        #expect(try space.scope(of: bob).allows(forecast))
        #expect(try space.decision(on: search, for: .person(bob.actor), through: news) == nil)
        #expect(try space.decision(on: forecast, for: itself, through: weather) == true)
        #expect(try space.decision(on: forecast, for: itself, through: news) == nil)
    }

    @Test func onlyWhoeverDecidesMayAnswer() throws {
        let space = try family()
        #expect(!space.mayAnswer(bob))
        #expect(!space.mayAnswer(.dad))
        #expect(space.mayAnswer(ann))
    }

    @Test func aGroupThatMayAnswerDecides() throws {
        let deciders = try #require(GroupID("deciders"))
        let space = try family([
            .makeGroup(deciders, Permissions(requests: .answer), by: ann),
            .place(cat, inGroups: NonEmptySet(.members).inserting(deciders), by: ann),
        ])
        #expect(space.mayAnswer(cat))
    }

    // MARK: Search

    /// Through search, the web is searched and any site is sent to, with no one asked: that's what
    /// search is. Through a page, nothing decides it. And a site never allowed someone isn't
    /// reached for them through search either, as what never allows counts first.
    @Test func searchReachesAnySiteAndMindsWhatsNeverAllowed() throws {
        let viaSearch = Through.object(try #require(Search.actorID(for: family.address).spaceActor))
        let space = try family()
        #expect(try space.decision(on: forecast, for: .person(bob.actor), through: viaSearch) == true)
        #expect(try space.decision(on: elsewhere, for: .person(cat.actor), through: viaSearch) == true)
        #expect(try space.decision(on: forecast, for: .person(bob.actor), through: viaSearch, lasting: true) == true)
        #expect(try space.decision(on: forecast, for: .person(bob.actor), through: weather) == nil)
        // It's a rule from now on: what it allows uses nothing up.
        #expect(try space.ruleUsed(by: forecast, for: .person(bob.actor), through: viaSearch) == nil)

        // The site is never Bob's, through anything: not through search either. Another site is,
        // and the site is still Cat's.
        let never = Rule(forecast.grant, for: .person(bob.actor), through: nil, allows: false)
        let blocked = try #require(try run([.rule(never)], from: .active(space)).space)
        #expect(try blocked.decision(on: search, for: .person(bob.actor), through: viaSearch) == false)
        #expect(try blocked.decision(on: elsewhere, for: .person(bob.actor), through: viaSearch) == true)
        #expect(try blocked.decision(on: forecast, for: .person(cat.actor), through: viaSearch) == true)

        // Never a group's, it's never anyone's in it.
        let group = Rule(forecast.grant, for: .group(family.address, .members), through: nil, allows: false)
        let members = try #require(try run([.rule(group)], from: .active(space)).space)
        #expect(try members.decision(on: forecast, for: .person(cat.actor), through: viaSearch) == false)
    }

    // MARK: A request

    private func run(_ commands: [Request.Command], from requests: [Request] = []) -> [Request] {
        commands.reduce(requests) { requests, command in
            requests.decide(command).reduce(requests) { $0.evolve($1) }
        }
    }

    /// A request waits; answered or closed, it's ended, with how. Each once: what doesn't apply to
    /// it as it stands isn't done.
    @Test func aRequestWaitsThenEnds() {
        let request = Request(asked())
        #expect(request.isWaiting && request.untold == nil && request.told() == nil)
        let answered = request.answered(.always)
        #expect(answered?.standing == .ended(.answered(.always), told: false) && answered?.isWaiting == false)
        #expect(request.closed(.withdrawn)?.standing == .ended(.closed(.withdrawn), told: false))
        // Ended, it isn't answered or closed again.
        #expect(answered?.answered(.no) == nil && answered?.closed(.satisfied) == nil)
    }

    /// A space's requests keep what waits, oldest asked first. Asked again for the same one, through
    /// the same, about the same, it's the request that waits; for another, or through another, or
    /// about something else, it's one of its own.
    @Test func whatsAskedAlreadyIsTheRequestThatWaits() {
        let first = asked()
        let waiting = run([.ask(first)])
        #expect(waiting.waiting == [first])
        #expect(waiting.decide(.ask(asked(search))).isEmpty)
        #expect(waiting.waiting(for: asked(search)) == first)

        let (other, through, about) = (asked(by: .person(cat.actor)), asked(through: news), asked(elsewhere))
        let more = run([.ask(other), .ask(through), .ask(about)], from: waiting)
        #expect(more.waiting == [first, other, through, about])
    }

    /// Answered, or closed, a request with no one's work stopped for it is kept no longer; only
    /// what waits is answered or closed.
    @Test func whatEndedWithNoOneToTellIsKeptNoLonger() {
        let (first, second) = (asked(), asked(elsewhere))
        let waiting = run([.ask(first), .ask(second)])
        #expect(run([.answer(first.id, .no)], from: waiting).waiting == [second])
        #expect(run([.close([first.id, second.id], .withdrawn)], from: waiting).isEmpty)
        let answered = run([.answer(first.id, .once)], from: waiting)
        #expect(answered.decide(.answer(first.id, .always)).isEmpty)
        #expect(answered.decide(.close([first.id], .withdrawn)).isEmpty)
        #expect(answered.decide(.answer(Request.ID(UUID()), .once)).isEmpty)
    }

    /// Ended, a request whose someone's work stopped for it is kept until they're told how, and
    /// no longer.
    @Test func whoeversWorkStoppedIsToldOnce() {
        let stopped = asked(by: .actor(page("weather")), stopped: page("weather"))
        let ended = run([.ask(stopped), .answer(stopped.id, .once)])
        #expect(ended.waiting.isEmpty)
        #expect(ended.untold.map(\.asked) == [stopped] && ended.untold.first?.untold == .answered(.once))
        #expect(ended.decide(.told(stopped.id)) == [.told(stopped.id)])
        let told = run([.told(stopped.id)], from: ended)
        #expect(told.isEmpty && told.decide(.told(stopped.id)).isEmpty)
        // Asked again after it ended, it's a request of its own.
        let again = asked(by: .actor(page("weather")), stopped: page("weather"))
        #expect(run([.ask(again)], from: ended).waiting == [again])
    }

    /// How it ended says what the work that stopped for it does: it asks again when it was
    /// allowed, once or from now on, or allowed another way; and it's refused otherwise.
    @Test func howItEndedSaysWhatTheWorkDoes() {
        #expect(Request.Ending.answered(.once).asksAgain && Request.Ending.answered(.always).asksAgain)
        #expect(Request.Ending.answered(.everyone).asksAgain && Request.Ending.closed(.satisfied).asksAgain)
        #expect(!Request.Ending.answered(.no).asksAgain && !Request.Ending.answered(.never).asksAgain)
        #expect(!Request.Ending.closed(.withdrawn).asksAgain)
    }

    /// What one piece of work needs together is one request: it names each, and its rules are for
    /// each. Asking for all of it or part of it again, for the same one, through the same, is
    /// asking it again; for another, or through another, it isn't.
    @Test func whatWorkNeedsTogetherIsOneRequest() {
        let both = asked(forecast, elsewhere)
        #expect(both.grants == [forecast.grant, elsewhere.grant])
        #expect(both.words.contains("- \(forecast)") && both.words.contains("- \(elsewhere)"))
        #expect(both.asks([forecast, elsewhere], for: .person(bob.actor), through: weather, stopped: nil))
        #expect(both.asks([search], for: .person(bob.actor), through: weather, stopped: nil))
        #expect(!both.asks([forecast], for: .person(cat.actor), through: weather, stopped: nil))
        #expect(!both.asks([forecast], for: .person(bob.actor), through: news, stopped: nil))
        #expect(!both.asks([forecast], for: .person(bob.actor), through: weather, stopped: page("weather")))
    }

    /// Asked in a conversation, it says what it goes through, by the name people know it by, and
    /// what answering for good decides.
    @Test func aRequestSaysWhatItGoesThroughAndWhatForGoodDecides() {
        #expect(
            asked(search).words == """
                May weather: GET https://example.com/search?name=Munich?
                From now on: http.send at example.com.
                """)
        let named = Request.Asked(
            id: Request.ID(UUID()), actions: [search], by: .person(bob.actor), through: .bot("b1"), named: "Helper")
        #expect(named.words.hasPrefix("May Helper: GET"))
        #expect(Request.Answer.once.said(about: named) == "Allowed once: GET https://example.com/search?name=Munich")
        #expect(Request.Answer.never.said(about: named) == "Never allowed: http.send at example.com")
    }

    /// An object that's gone takes what was asked through it, by it, for its work, or to use it.
    @Test func anObjectThatsGoneTakesWhatWasAskedWithIt() {
        let gone = page("weather")
        #expect(asked().isGone(with: gone))
        #expect(asked(by: .actor(gone), through: news).isGone(with: gone))
        #expect(asked(.use(gone), by: .actor(page("news")), through: news).isGone(with: gone))
        #expect(!asked(through: news).isGone(with: gone))
    }

    // MARK: What was kept before

    /// What was kept before a command had a name still reads as the command that does it now: the
    /// HTTP tool's, as that tool names it.
    @Test func whatWasKeptBeforeACommandHadANameStillReads() throws {
        let web: Action = try read(
            #"{"http":{"method":"GET","url":"https://example.com/forecast?city=Berlin","body":""}}"#)
        #expect(web == forecast && web.command == Http.SendTool.command)
        let written: Action = try read(##"{"writeFile":{"path":"/notes/a.txt","content":"one"}}"##)
        #expect(written == Action(FileEffect(path: "/notes/a.txt", action: .write, content: "one")))
        let run: Action = try read(##"{"command":{"_0":"ls","arguments":["-l"],"in":"/notes"}}"##)
        #expect(run == Action(TerminalEffect(command: "ls", arguments: ["-l"], cwd: "/notes")))

        let site: Grant = try read(##"{"at":{"action":"GET","location":"https://example.com"}}"##)
        #expect(site == forecast.grant)
        let folder: Grant = try read(##"{"at":{"action":"read","location":"file:///notes"}}"##)
        #expect(folder.covers(Action(FileEffect(path: "/notes/a.txt", action: .read))))
        let endpoint: Grant = try read(##"{"http":{"method":"GET","endpoint":"https://example.com/forecast"}}"##)
        #expect(endpoint == Grant(Http.SendTool.command, scope: ["example.com", "forecast"]))
        #expect(endpoint.covers(forecast) && !endpoint.covers(search))
        let exactly: Grant = try read(##"{"exactly":{"_0":{"command":{"_0":"ls","arguments":["-l"],"in":"/notes"}}}}"##)
        #expect(exactly == run.exactly)

        // And written now, each reads back the same.
        #expect(try JSONDecoder().decode(Action.self, from: JSONEncoder().encode(forecast)) == forecast)
        #expect(try JSONDecoder().decode(Grant.self, from: JSONEncoder().encode(site)) == site)
    }

    /// A request kept with one thing asked for, before it kept its actions, still reads; and one
    /// written now reads back the same.
    @Test func aRequestKeptBeforeStillReads() throws {
        let id = UUID()
        let before: Request.Asked = try read(
            """
            {"id":{"rawValue":"\(id.uuidString)"},"standing":{"waiting":{}},"place":null,
             "by":\(String(decoding: try JSONEncoder().encode(Party.person(bob.actor)), as: UTF8.self)),
             "request":{"http":{"method":"GET","url":"https://example.com/forecast?city=Berlin","body":""}}}
            """)
        #expect(before == Request.Asked(id: Request.ID(id), actions: [forecast], by: .person(bob.actor)))
        let both = asked(forecast, elsewhere, stopped: page("weather"))
        #expect(try JSONDecoder().decode(Request.Asked.self, from: JSONEncoder().encode(both)) == both)
    }

    /// A rule kept before one could be for one time is from then on.
    @Test func aRuleKeptBeforeIsFromThenOn() throws {
        var rule = try kept(Rule(forecast.grant, for: .person(bob.actor), through: weather, allows: true))
        rule["once"] = nil
        let read = try JSONDecoder().decode(Rule.self, from: JSONSerialization.data(withJSONObject: rule))
        #expect(read == Rule(forecast.grant, for: .person(bob.actor), through: weather, allows: true) && !read.once)
    }

    /// A space kept, before it had rules, who each grant was shared with to run: that's its rules
    /// now, a person's through anything.
    @Test func aSpaceKeptBeforeItHadRulesStillReads() throws {
        let before = Grant(Http.SendTool.command, scope: ["example.com", "forecast"])
        var space = try kept(try family())
        space["rules"] = nil
        space["access"] = [
            ["http": ["method": "GET", "endpoint": "https://example.com/forecast"]],
            try kept(Access(decidedBy: family.address).sharing(with: .person(bob.actor), .read)),
        ]
        let read = try JSONDecoder().decode(SpaceState.Space.self, from: JSONSerialization.data(withJSONObject: space))
        #expect(read.rules == [Rule(before, for: .person(bob.actor), through: nil, allows: true)])
    }
}
