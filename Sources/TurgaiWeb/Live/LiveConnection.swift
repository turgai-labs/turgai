import Crypto
import DistributedCluster
import DurableWorkflows
import EventSourcing
import HTTPTypes
import Hail
import Hummingbird
import HummingbirdWebSocket
import Logging
import Mosaic
import NIOCore
import TurgaiAccounts
import TurgaiAgents
import TurgaiCalls
import TurgaiConversations
import TurgaiEssentials
import TurgaiMemory
import TurgaiModels
import TurgaiObjects
import TurgaiPeople
import TurgaiSpaces
import TurgaiTelegram
import TurgaiTimers

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A person's live connection, on the server: what it follows, each topic followed once however
/// often it's joined and left once every join of it is, and the conversations it follows, each
/// through the person, whose connection it is; what it's told is shown to its socket as it comes.
actor LiveConnection {
    private struct Joined {
        var joins: Int
        let followed: Followed
    }

    private let person: TurgaiPeople.UserID
    private let user: User
    private let system: ClusterSystem
    private let writer: PublicChatSocketWriter
    /// The person's connection for this socket, once it's made.
    private var connection: UserConnection?
    private var joined: [TurgaiModels.LiveTopic: Joined] = [:]
    /// The conversations it follows through the person, and how what happens in each is shown.
    private var shown: [ConversationAddress: @Sendable (OutboundEvent) async throws -> Void] = [:]
    /// Those conversations, each by its id as the app has it.
    private var conversations: [TurgaiModels.ConversationID: APIConversation] = [:]

    /// The conversation with this id, when it's one it follows.
    func conversation(_ id: TurgaiModels.ConversationID) -> APIConversation? {
        conversations[id]
    }

    /// Whether the conversation with this id, as its space has it, is one it follows.
    func follows(_ id: TurgaiConversations.ConversationID) -> Bool {
        conversations.values.contains { $0.domainID == id }
    }
    /// The conversations the person follows through this socket, as their space gave them.
    private var rooms: [ConversationAddress: TurgaiConversations.Conversation] = [:]

    init(for person: TurgaiPeople.UserID, on system: ClusterSystem, writer: PublicChatSocketWriter) async throws {
        self.person = person
        self.user = try await User.identified(by: person, on: system)
        self.system = system
        self.writer = writer
    }

    private var log: Logger { system.log }

    /// Whoever keeps who follows `topic` besides the person: the space, for one of a space's, which
    /// tells those of its people who follow it.
    private func space(of topic: UserTopic) async throws -> (Space, SpaceTopic)? {
        guard case .space(let address, let what) = topic else { return nil }
        return (try await Space.identified(by: try TurgaiSpaces.SpaceID(address), on: system), what)
    }

    /// The person following `topic` through this socket's connection, and, for one of a space's,
    /// the space knowing they follow it: what it is now, for one of their own.
    private func following(_ topic: UserTopic, from connection: UserConnection) async throws -> UserChange? {
        let now = try await user.follow(topic, from: connection)
        if let (space, what) = try await space(of: topic) { try await space.join(what, by: person) }
        return now
    }

    /// `connection` the one the person follows topics through for this socket.
    func connect(_ connection: UserConnection) {
        self.connection = connection
    }

    /// `topic` joined: followed by `follow` the first time; joined again, followed as it was. Either
    /// way, what it is now, which the join's answer tells, as the chat's open tells its history.
    fileprivate func join(_ topic: TurgaiModels.LiveTopic, by follow: () async throws -> Followed) async throws
        -> LiveEvent.Payload?
    {
        guard let connection else { return nil }
        if var already = joined[topic] {
            already.joins += 1
            joined[topic] = already
            return await already.followed.now(try await following(already.followed.topic, from: connection))
        }
        let followed = try await follow()
        joined[topic] = Joined(joins: 1, followed: followed)
        // Followed first, so no change between this and what's read now is missed.
        return await followed.now(try await following(followed.topic, from: connection))
    }

    /// One join of `topic` left: no longer followed once none is left.
    func leave(_ topic: TurgaiModels.LiveTopic) async {
        guard var already = joined[topic], let connection else { return }
        already.joins -= 1
        guard already.joins == 0 else {
            joined[topic] = already
            return
        }
        joined[topic] = nil
        // What it followed through the person, once nothing else joined follows it.
        if !joined.values.contains(where: { $0.followed.topic == already.followed.topic }) {
            do {
                let still = try await user.unfollow(already.followed.topic, from: connection)
                if !still, let (space, what) = try await space(of: already.followed.topic) {
                    try await space.leave(what, by: person)
                }
            } catch {
                log.warning("A topic wasn't left", metadata: ["topic": "\(topic)", "error": "\(error)"])
            }
        }
        await already.followed.leave()
    }

    /// `conversation` followed through the person from now on, beside whatever else is: each event in
    /// it shown by `telling`, from what it's doing now on.
    func show(
        _ conversation: APIConversation, telling: @escaping @Sendable (OutboundEvent) async throws -> Void
    ) async throws {
        guard let connection else { return }
        let address = conversation.domainID.address(in: conversation.space.address)
        // The conversation, as its space gives it to one of its people; they join it themselves.
        let room = try await Space.identified(by: conversation.space, on: system)
            .conversation(conversation.domainID, for: person)
        rooms[address] = room
        shown[address] = telling
        conversations[conversation.publicID] = conversation
        _ = try await user.follow(.conversation(address), from: connection)
        try await user.send(.join, to: room)
    }

    /// The person saying `message` in `conversation`, one it follows: nothing when it doesn't.
    func say(_ message: ConversationMessage, in conversation: APIConversation) async throws {
        let address = conversation.domainID.address(in: conversation.space.address)
        guard shown[address] != nil, let room = rooms[address] else { return }
        try await user.send(message, to: room)
    }

    /// `conversation` no longer followed: the person stops following it, when no other connection of
    /// theirs does.
    func stopShowing(_ id: TurgaiModels.ConversationID) async throws {
        guard let connection, let conversation = conversations.removeValue(forKey: id) else { return }
        try await stopShowing(conversation.domainID.address(in: conversation.space.address), from: connection)
    }

    private func stopShowing(_ conversation: ConversationAddress, from connection: UserConnection) async throws {
        shown[conversation] = nil
        if try await !user.unfollow(.conversation(conversation), from: connection) {
            try await disconnect(conversation)
        }
    }

    /// The person no longer following `conversation`.
    private func disconnect(_ conversation: ConversationAddress) async throws {
        guard let room = rooms.removeValue(forKey: conversation) else { return }
        try await user.send(.disconnect, to: room)
    }

    /// The socket closed: the person's connection for it is gone, and everything joined left.
    func leaveAll() async {
        if let connection {
            do {
                // What only it followed: its spaces and conversations no longer tell the person of it.
                for topic in try await user.disconnect(connection) {
                    if case .conversation(let conversation) = topic { try await disconnect(conversation) }
                    if let (space, what) = try await space(of: topic) { try await space.leave(what, by: person) }
                }
            } catch {
                log.warning("A connection wasn't closed", metadata: ["error": "\(error)"])
            }
        }
        for already in joined.values { await already.followed.leave() }
        joined = [:]
        shown = [:]
        conversations = [:]
    }

    /// `change`, which the person told this socket's connection, shown by each topic joined that
    /// follows it. One that can't be shown is skipped; one that can't be written ends the socket's
    /// following, as the person finds it can't be told.
    func tell(_ change: UserChange) async throws {
        // What happens in the conversation it shows, while it's that one.
        if case .conversation(let conversation, let event) = change {
            if let telling = shown[conversation] { try await telling(event) }
            return
        }
        for (topic, already) in joined where already.followed.topic == change.topic {
            let payload: LiveEvent.Payload?
            do {
                payload = try await already.followed.told(change)
            } catch {
                log.warning("A change wasn't shown", metadata: ["topic": "\(topic)", "error": "\(error)"])
                continue
            }
            if let payload { try await writer.write(.init(payload: payload)) }
        }
    }
}

/// A topic followed: what it follows through the person, what it is now, as a join's answer tells
/// it, how a change is shown, and what else ends as it's left.
private struct Followed: Sendable {
    let topic: UserTopic
    /// What it is now, from what the person says it is, for one of their own; a space's is read.
    let now: @Sendable (UserChange?) async -> LiveEvent.Payload?
    let told: @Sendable (UserChange) async throws -> LiveEvent.Payload?
    var leave: @Sendable () async -> Void = {}

    /// One of the person's own topics, `topic`: what it is now and each change, both as `shown`
    /// shows them.
    static func own(
        _ topic: UserTopic, log: Logger, shown: @escaping @Sendable (UserChange) async throws -> LiveEvent.Payload?
    ) -> Followed {
        Followed(
            topic: topic,
            now: { current in
                guard let current else { return nil }
                do {
                    return try await shown(current)
                } catch {
                    log.warning("A topic wasn't read", metadata: ["topic": "\(topic)", "error": "\(error)"])
                    return nil
                }
            },
            told: shown)
    }

    /// One of a space's topics, `topic`: what it is now, as `now` reads it, and each change as
    /// `shown` shows it.
    static func space(
        _ topic: UserTopic, now: @escaping @Sendable () async -> LiveEvent.Payload?,
        shown: @escaping @Sendable (UserChange) async throws -> LiveEvent.Payload?
    ) -> Followed {
        Followed(topic: topic, now: { _ in await now() }, told: shown)
    }
}

/// What a connection follows, its topic read: a space's tasks by the space's id.
private enum Following {
    case spaces
    case conversations
    case memory
    case preferences
    case tasks(TurgaiSpaces.SpaceID)
    case objects(TurgaiSpaces.SpaceID)
    case pages(TurgaiSpaces.SpaceID)
    case page(TurgaiSpaces.SpaceID, ObjectIdentity)
    case requests(TurgaiSpaces.SpaceID)

    /// `topic`, read: none when the space it names isn't one.
    init?(_ topic: TurgaiModels.LiveTopic) {
        switch topic {
        case .spaces:
            self = .spaces
        case .conversations:
            self = .conversations
        case .memory:
            self = .memory
        case .preferences:
            self = .preferences
        case .tasks(let space):
            guard let id = TurgaiSpaces.SpaceID(space) else { return nil }
            self = .tasks(id)
        case .objects(let space):
            guard let id = TurgaiSpaces.SpaceID(space) else { return nil }
            self = .objects(id)
        case .pages(let space):
            guard let id = TurgaiSpaces.SpaceID(space) else { return nil }
            self = .pages(id)
        case .page(let space, let page):
            guard let id = TurgaiSpaces.SpaceID(space) else { return nil }
            self = .page(id, ObjectIdentity(rawValue: page.rawValue))
        case .requests(let space):
            guard let id = TurgaiSpaces.SpaceID(space) else { return nil }
            self = .requests(id)
        // Followed as a conversation is, not as these are: its join is answered on its own.
        case .conversation:
            return nil
        }
    }
}

/// `following` followed for `person`, on the connection `writer` writes to: each change told as it
/// comes, until it's left. What it is now, its join's answer tells.
private func follow(
    _ following: Following, for person: TurgaiPeople.UserID, writer: PublicChatSocketWriter,
    topics: LiveConnection, dependencies: TurgaiRouteDependencies
) async throws -> Followed {
    let system = dependencies.system
    switch following {
    case .spaces:
        // Each as it lists itself for them now: one they've left since isn't theirs.
        let listed: @Sendable (SpaceAddress) async throws -> SpaceListing? = { address in
            try await Space.identified(by: try TurgaiSpaces.SpaceID(address), on: system).listing(for: person)
        }
        return .own(.spaces, log: system.log) { change in
            switch change {
            case .spaces(let addresses):
                var spaces: [SpaceSummary] = []
                for address in addresses {
                    if let listing = try await listed(address) { spaces.append(SpaceSummary(listing)) }
                }
                return .spaces(spaces: spaces)
            case .joined(let address): return try await listed(address).map { .spaceJoined(space: SpaceSummary($0)) }
            case .relisted(let address): return try await listed(address).map { .spaceListed(space: SpaceSummary($0)) }
            case .left(let address): return .spaceLeft(spaceID: try TurgaiSpaces.SpaceID(address).api)
            default: return nil
            }
        }
    case .conversations:
        // Those in Turgai's apps, the one something was last said in first; what's said in the one
        // the connection shows, or its leaving, comes as that conversation's own events.
        return .own(.conversations, log: system.log) { change in
            switch change {
            case .conversations(let addresses):
                var conversations: [TurgaiModels.Conversation] = []
                for address in addresses {
                    guard let listing = try await turgaiListing(of: address, for: person, on: system) else { continue }
                    conversations.append(TurgaiModels.Conversation(listing))
                }
                return .conversations(conversations: conversations)
            case .joinedConversation(let address):
                return try await turgaiListing(of: address, for: person, on: system).map {
                    .conversationJoined(conversation: .init($0))
                }
            case .said(let address):
                guard let listing = try await turgaiListing(of: address, for: person, on: system),
                    await !topics.follows(listing.id)
                else { return nil }
                return .conversationSaid(conversation: .init(listing))
            case .retitled(let address):
                return try await turgaiListing(of: address, for: person, on: system).map {
                    .conversationTitled(conversation: .init($0))
                }
            case .leftConversation(let address):
                let id = try TurgaiConversations.ConversationID(address)
                guard id.channel == turgaiChannel, await !topics.follows(id) else { return nil }
                return .conversationLeft(
                    conversationID: TurgaiModels.ConversationID(rawValue: id.externalAddress.rawValue))
            case .deletedConversation(let address):
                // The open one too: what it showed is gone.
                let id = try TurgaiConversations.ConversationID(address)
                guard id.channel == turgaiChannel else { return nil }
                return .conversationDeleted(
                    conversationID: TurgaiModels.ConversationID(rawValue: id.externalAddress.rawValue))
            default: return nil
            }
        }
    case .objects(let space):
        // Its space lists its objects for someone in it.
        let reached = try await Space.identified(by: space, on: system)
        let now: @Sendable () async -> LiveEvent.Payload? = {
            do {
                let entries = try await reached.objects(for: person)
                return .objects(space: space.api, objects: entries.map(ObjectListing.init))
            } catch {
                system.log.warning("Objects not listed", metadata: ["space": "\(space)", "error": "\(error)"])
                return nil
            }
        }
        return .space(.space(space.address, .objects), now: now) { change in
            guard case .space(_, .objects) = change else { return nil }
            return await now()
        }
    case .requests(let space):
        // What waits for an answer they may give: what its admins are asked.
        let reached = try await Space.identified(by: space, on: system)
        let now: @Sendable () async -> LiveEvent.Payload? = {
            do {
                let waiting = try await reached.waiting(answerableBy: person)
                return .requests(space: space.api, requests: waiting.map(TurgaiModels.AccessRequest.init))
            } catch {
                system.log.warning("Requests not read", metadata: ["space": "\(space)", "error": "\(error)"])
                return nil
            }
        }
        return .space(.space(space.address, .requests), now: now) { change in
            guard case .space(_, .requests) = change else { return nil }
            return await now()
        }
    case .pages(let space):
        // Its pages, among its objects.
        let now: @Sendable () async -> LiveEvent.Payload? = {
            do {
                let started = ContinuousClock.now
                let pages = try await pageListings(of: space, for: person, on: system)
                system.log.info(
                    "Pages listed",
                    metadata: [
                        "space": "\(space)", "pages": "\(pages.count)",
                        "milliseconds": "\(milliseconds(since: started))",
                    ])
                return .pages(space: space.api, pages: pages)
            } catch {
                system.log.warning("Pages not listed", metadata: ["space": "\(space)", "error": "\(error)"])
                return nil
            }
        }
        return .space(.space(space.address, .objects), now: now) { change in
            guard case .space(_, .objects) = change else { return nil }
            return await now()
        }
    case .page(let space, let identity):
        // A page of its space the person may read.
        let reached = try await Space.identified(by: space, on: system)
        let chain = CallChain.start(try await reached.scope(of: person), in: nil)
        let object = try await DynamicObject.identified(
            by: identity, reachedBy: try await space.reference(on: system), on: system)
        let page = MadeObjectID(rawValue: identity.rawValue)
        // Refused for one they may not read, or that isn't a page. Followed first, so no change
        // between this and what's read now is missed. One that was removed is said to be, and
        // closes wherever it's open.
        do {
            try await CallChain.$current.withValue(chain) {
                guard try await object.describe().conforms.contains(Page.name) else { throw NotAPage() }
            }
        } catch DynamicObjectError.removed {
            return .space(
                .space(space.address, .objects), now: { .pageRemoved(space: space.api, page: page) },
                shown: { _ in nil })
        }
        // What it shows as it worked it out after it last changed: the page runs no code here.
        let now: @Sendable () async -> LiveEvent.Payload? = {
            await CallChain.$current.withValue(chain) {
                let started = ContinuousClock.now
                defer {
                    system.log.info(
                        "Page read",
                        metadata: [
                            "space": "\(space)", "page": "\(identity)",
                            "milliseconds": "\(milliseconds(since: started))",
                        ])
                }
                do {
                    switch try await object.page() {
                    case .shown(let shown, let preview):
                        return .page(
                            space: space.api, page: page,
                            shown: PageShown(
                                widget: try Widget(shown.layout), version: shown.version,
                                preview: try preview.map { try PagePreview($0) }))
                    case .failed(let reason):
                        // Why, the page said as it worked it out.
                        return .pageFailed(space: space.api, page: page, reason: reason)
                    case .notAPage:
                        return .pageFailed(space: space.api, page: page, reason: NotAPage().description)
                    }
                } catch DynamicObjectError.removed {
                    return .pageRemoved(space: space.api, page: page)
                } catch {
                    system.log.warning(
                        "Page not read", metadata: ["space": "\(space)", "page": "\(identity)", "error": "\(error)"])
                    return .pageFailed(space: space.api, page: page, reason: String(describing: error))
                }
            }
        }
        // Observed before what it shows now is read, so no change between them is missed. Each
        // change told as what it shows then, heard for whoever opened it: each pull is a call to
        // the page on their behalf. Removed, it's told so, and heard no more.
        let observed = try await CallChain.$current.withValue(chain) { try await object.observeProperties() }
        let hearing = Task {
            do {
                try await CallChain.$current.withValue(chain) {
                    for try await _ in observed {
                        guard let told = await now() else { continue }
                        try await writer.write(.init(payload: told))
                        system.log.info("Page change told", metadata: ["page": "\(identity)"])
                    }
                }
                if observed.end == .actorEnded {
                    try await writer.write(.init(payload: .pageRemoved(space: space.api, page: page)))
                }
            } catch {
                // Whoever had it open is gone, or it can't be heard: it's told no more.
                system.log.info("Page no longer told", metadata: ["page": "\(identity)", "error": "\(error)"])
            }
        }
        var followed = Followed.space(.space(space.address, .objects), now: now, shown: { _ in nil })
        followed.leave = {
            hearing.cancel()
            await observed.cancel()
        }
        return followed
    case .memory:
        return .own(.memory, log: system.log) { change in
            guard case .memory = change else { return nil }
            return .memory(try await memory(of: person, on: system))
        }
    case .preferences:
        return .own(.preferences, log: system.log) { change in
            guard case .preferences = change else { return nil }
            let preferences = try await User.identified(by: person, on: system).currentPreferences()
            return .preferences(try TurgaiModels.Preferences(preferences))
        }
    case .tasks(let space):
        let id = space.api
        let reached = try await Space.identified(by: space, on: system)
        let scope = try await reached.scope(of: person)
        let chain = CallChain.start(scope, in: nil)
        // A chat's task is seen by whoever is in the chat; an object's by whoever may see the
        // object, as it's shared now; and all by whoever may see the space's tasks.
        let sees: @Sendable (KeptTask) async -> Bool = { task in
            if scope.permissions.tasks != nil { return true }
            switch task.of {
            case .chat(let chat, _, _):
                return (try? await reached.reading(try TurgaiConversations.ConversationID(chat), by: person)) != nil
            case .object(let object, _):
                // Whoever may read the object: asked of the object itself, by its id.
                let read = try? await CallChain.$current.withValue(chain) {
                    try await DynamicObject.identified(
                        by: object, reachedBy: try await space.reference(on: system), on: system
                    ).access
                }
                return read != nil
            }
        }
        // What's kept now: those the person sees.
        let now: @Sendable () async -> LiveEvent.Payload? = {
            do {
                var seen: [KeptTask] = []
                for task in try await keptTasks(in: space, on: system)
                where await CallChain.$current.withValue(chain, operation: { await sees(task) }) {
                    seen.append(task)
                }
                return .tasks(space: id, tasks: try seen.map(TaskListing.init))
            } catch {
                system.log.warning("Tasks not listed", metadata: ["space": "\(space)", "error": "\(error)"])
                return nil
            }
        }
        // Each change, as what the person sees then.
        return .space(.space(space.address, .tasks), now: now) { change in
            guard case .space(_, .tasks) = change else { return nil }
            return await now()
        }
    }
}

extension PagePreview {
    /// `preview` drawn as a widget, at its size. Throws when its layout can't be drawn.
    init(_ preview: TurgaiObjects.Preview) throws {
        switch preview {
        case .small(let layout): self = .small(try Widget(layout))
        case .medium(let layout): self = .medium(try Widget(layout))
        }
    }
}

/// `space`'s pages `person` may read: its objects that conform to `Page`, each with its own preview
/// when it gives one that can be drawn.
private func pageListings(
    of space: TurgaiSpaces.SpaceID, for person: TurgaiPeople.UserID, on system: ClusterSystem
) async throws -> [PageListing] {
    let reached = try await Space.identified(by: space, on: system)
    let scope = try await reached.scope(of: person)
    let entries = try await reached.objects(for: person)
    return try await CallChain.$current.withValue(.start(scope, in: nil)) { () async throws in
        var pages: [PageListing] = []
        for listed in entries {
            // A page is what says it is, as its space lists it: one that isn't reachable now is
            // listed all the same, as unavailable.
            let entry = listed.entry
            guard let made = DynamicObject.identity(of: entry.object.id), entry.conforms.contains(Page.name) else {
                continue
            }
            let object = try await DynamicObject.identified(
                by: made, reachedBy: try await space.reference(on: system), on: system)
            // Its preview, from it while it's reachable: one that doesn't read or draw is said, and
            // the page is listed without it.
            var preview: PagePreview?
            if listed.available {
                do {
                    preview = try await Previewed.preview(of: object).map { try PagePreview($0) }
                } catch {
                    system.log.warning(
                        "A page's preview not listed", metadata: ["page": "\(made)", "error": "\(error)"])
                }
            }
            pages.append(
                PageListing(
                    id: MadeObjectID(rawValue: made.rawValue), title: entry.id.description,
                    summary: entry.description, preview: preview, available: listed.available))
        }
        return pages
    }
}

/// What's kept for `space` now: its objects' schedules and timers, and its chats'.
private func keptTasks(in space: TurgaiSpaces.SpaceID, on system: ClusterSystem) async throws -> [KeptTask] {
    let keeper = TimerKeeper(on: system)
    return try await (keeper.schedules() + keeper.timers()).compactMap { KeptTask($0, in: space) }
}

/// The conversation `address`, as `person`'s list in Turgai's apps shows it: none for one
/// elsewhere, or one they can't read now.
private func turgaiListing(
    of address: ConversationAddress, for person: TurgaiPeople.UserID, on system: ClusterSystem
) async throws -> ConversationListing? {
    let id = try TurgaiConversations.ConversationID(address)
    guard id.channel == turgaiChannel else { return nil }
    do {
        return try await Space.identified(by: try TurgaiSpaces.SpaceID(address.space), on: system)
            .listing(of: id, for: person)
    } catch let refused as ConversationRefusal {
        system.log.debug("A conversation isn't listed", metadata: ["conversation": "\(address)", "why": "\(refused)"])
        return nil
    }
}

/// How long since `start`, in whole milliseconds, as the log says it.
private func milliseconds(since start: ContinuousClock.Instant) -> Int64 {
    let elapsed = ContinuousClock.now - start
    return elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000
}

/// The answer to `ask`, asked by `person` on the connection `writer` writes to: a topic joined or
/// left, what's remembered about them, forgetting it, or remembering on or off.
func answer(
    _ ask: TurgaiModels.LiveAsk, for person: TurgaiPeople.UserID, topics: LiveConnection,
    writer: PublicChatSocketWriter, dependencies: TurgaiRouteDependencies
) async -> TurgaiModels.LiveReply {
    let system = dependencies.system
    do {
        switch ask {
        // A conversation: that it's ready and what was said in it written as it's joined, then what
        // happens in it, as its events come through the person.
        case .join(.conversation(let space, let id)):
            guard
                let conversation = try await apiConversation(
                    id.rawValue, in: space.rawValue, readBy: person, dependencies: dependencies)
            else {
                return .failed(ChatError(code: "conversation_not_found", message: "The conversation does not exist."))
            }
            try await writeOpened(
                conversation, for: person, on: writer, names: conversation.names, dependencies: dependencies)
            try await topics.show(conversation) { event in
                guard
                    let shownEvent = PublicChatEvent(
                        event: event, publicConversationID: conversation.publicID,
                        author: try await author(
                            of: event, answeredBy: conversation.bot?.id, names: conversation.names)
                    ).event
                else { return }
                try await writer.write(shownEvent)
            }
            return .ok
        case .leave(.conversation(_, let id)):
            try await topics.stopShowing(id)
            return .ok
        case .join(let topic):
            guard let following = Following(topic) else { return .failed(notASpace) }
            let started = ContinuousClock.now
            let now = try await topics.join(topic) {
                try await follow(following, for: person, writer: writer, topics: topics, dependencies: dependencies)
            }
            system.log.info(
                "Topic joined", metadata: ["topic": "\(topic)", "milliseconds": "\(milliseconds(since: started))"])
            // What it is now, as the chat's open answers with its history.
            return now.map { .joined(LiveEvent(payload: $0)) } ?? .ok
        case .leave(let topic):
            await topics.leave(topic)
            return .ok
        case .memory:
            return .memory(try await memory(of: person, on: system))
        case .forgetMemory:
            try await User.identified(by: person, on: system).handle(.forgetEverything)
            return .ok
        case .setRemembering(let remembering):
            try await User.identified(by: person, on: system).handle(.remember(Remembering(remembering)))
            return .ok
        case .setPreferences(let change):
            guard let change = TurgaiPeople.Preferences(change) else { return .failed(notASpace) }
            try await User.identified(by: person, on: system).setPreferences(change)
            return .ok
        case .archiveSpace(let space):
            guard let id = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            try await Space.identified(by: id, on: system).archive(by: person)
            return .ok
        case .unarchiveSpace(let space):
            guard let id = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            try await Space.identified(by: id, on: system).unarchive(by: person)
            return .ok
        case .leaveConversation(let conversation, let space):
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            try await Space.identified(by: space, on: system).leave(domainID(of: conversation), as: person)
            return .ok
        case .deleteConversation(let conversation, let space):
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            try await Space.identified(by: space, on: system).delete(domainID(of: conversation), by: person)
            return .ok
        case .stopConversation(let conversation, let space):
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            try await Space.identified(by: space, on: system).stop(domainID(of: conversation), by: person)
            return .ok
        case .changeSchedule(let chat, let space, let name, let change):
            guard let chat = TurgaiConversations.ConversationID(stableKey: chat.rawValue) else {
                return .failed(notAChat)
            }
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            // On their behalf in the chat, as they are in it: refused unless they made it, or may
            // change the space's tasks.
            let reached = try await Space.identified(by: space, on: system)
            _ = try await reached.reading(chat, by: person)
            let scope = try await reached.scope(of: person)
            try await CallChain.$current.withValue(.start(scope, in: chat.address(in: scope.space))) {
                let scheduler = try await Scheduler.of(space, on: system)
                switch InChatCommand.TaskChange(change) {
                case .pause: _ = try await scheduler.pause(name: name)
                case .resume: _ = try await scheduler.resume(name: name)
                case .cancel: _ = try await scheduler.cancel(name: name)
                }
            }
            return .ok
        case .cancelReminder(let chat, let space, let name):
            guard let chat = TurgaiConversations.ConversationID(stableKey: chat.rawValue) else {
                return .failed(notAChat)
            }
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            // On their behalf in the chat, as they are in it: refused unless they set it, or may
            // change the space's tasks.
            let reached = try await Space.identified(by: space, on: system)
            _ = try await reached.reading(chat, by: person)
            let scope = try await reached.scope(of: person)
            try await CallChain.$current.withValue(.start(scope, in: chat.address(in: scope.space))) {
                _ = try await Timers.of(space, on: system).cancel(name: name)
            }
            return .ok
        case .actOnPage(let space, let page, let path, let version, let event):
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            // On their behalf, as they may read the page: one pressed on a layout since replaced
            // isn't taken, and what it shows now is told on its topic either way.
            let scope = try await Space.identified(by: space, on: system).scope(of: person)
            let object = try await DynamicObject.identified(
                by: ObjectIdentity(rawValue: page.rawValue), reachedBy: try await space.reference(on: system),
                on: system)
            _ = try await CallChain.$current.withValue(.start(scope, in: nil)) {
                try await Page.act(event, at: path, on: version, of: object)
            }
            return .ok
        case .answerRequest(let space, let id, let answer):
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            // Its space decides whose answer counts.
            try await Space.identified(by: space, on: system).answer(AccessRequestID(id), answer.domain, by: person)
            return .ok
        }
    } catch let refusal as DueInChatError {
        return .failed(TurgaiModels.ChatError(code: "refused", message: refusal.description))
    } catch let refusal as SpaceRefusal {
        return .failed(TurgaiModels.ChatError(code: "refused", message: refusal.description))
    } catch let refusal as ConversationRefusal {
        return .failed(TurgaiModels.ChatError(code: "refused", message: refusal.description))
    } catch {
        dependencies.system.log.warning("Push not answered", metadata: ["ask": "\(ask)", "error": "\(error)"])
        return .failed(TurgaiModels.ChatError(code: "push_failed", message: "That didn't work. Try again."))
    }
}

/// What's remembered about `person`, and whether they're remembered, as the API gives it.
func memory(of person: TurgaiPeople.UserID, on system: ClusterSystem) async throws -> MemorySummary {
    let user = try await User.identified(by: person, on: system)
    return MemorySummary(try await user.remembered(), remembering: try await user.currentRemembering())
}

/// What a push names no space by.
private let notASpace = TurgaiModels.ChatError(code: "not_a_space", message: "There's no such space.")

/// What a push names no chat by.
private let notAChat = TurgaiModels.ChatError(code: "not_a_chat", message: "There's no such chat.")

extension InChatCommand.TaskChange {
    /// `change`, as the app asks for it.
    init(_ change: ScheduleChange) {
        self =
            switch change {
            case .pause: .pause
            case .resume: .resume
            case .cancel: .cancel
            }
    }
}

/// The conversation an app calls `id`, as Turgai's apps' conversations are kept.
private func domainID(of id: TurgaiModels.ConversationID) -> TurgaiConversations.ConversationID {
    TurgaiConversations.ConversationID(channel: turgaiChannel, externalAddress: .init(id.rawValue))
}

/// What an app's connection is sent as it opens `conversation` for `person`: that it's open, and
/// what's been said in it. The agent's turns, its tool calls, are read over HTTP, one as it's asked
/// for.
private func writeOpened(
    _ conversation: APIConversation, for person: TurgaiPeople.UserID, on writer: PublicChatSocketWriter,
    names: ParticipantNames, dependencies: TurgaiRouteDependencies
) async throws {
    let space = try await conversation.reached(on: dependencies.system)
    let history = try await publicAPIMessages(
        try await space.history(of: conversation.domainID, for: person), names: names)
    let status = try await space.status(of: conversation.domainID, for: person)
    try await writer.write(
        .init(
            payload: .ready(
                conversationID: conversation.publicID, botID: conversation.bot.map { .init(rawValue: $0.id.role) },
                status: publicConversationStatus(status), you: person.key)))
    try await writer.write(.init(payload: .history(conversationID: conversation.publicID, messages: history)))
}

/// `request`, said by `person` in `conversation` through `session`: what's wrong with it, or that
/// it was refused, written back.
func say(
    _ request: TurgaiModels.SendMessageRequest, in conversation: APIConversation, as person: TurgaiPeople.UserID,
    through topics: LiveConnection, on system: ClusterSystem, writer: PublicChatSocketWriter
) async throws {
    let text = request.text.trimmed()
    guard !text.isEmpty else {
        try await writer.write(
            publicAPIErrorEvent(
                conversationID: conversation.publicID, code: "empty_message", message: "A message must contain text."))
        return
    }
    let to = request.to.compactMap(Participant.init)
    guard to.count == request.to.count else {
        try await writer.write(
            publicAPIErrorEvent(
                conversationID: conversation.publicID, code: "invalid_participant",
                message: "No person or bot has that id."))
        return
    }
    do {
        // Whoever it's said to is in it from then on: anyone in it may add someone from its space.
        let space = try await conversation.reached(on: system)
        for case .person(let mentioned) in to {
            try await space.add(.person(mentioned), to: conversation.domainID, by: person)
        }
        try await topics.say(
            .message(
                Said(
                    id: .init(rawValue: request.id.rawValue), text: text, to: Set(to),
                    context: request.context.facts.map(MessageFact.init))),
            in: conversation)
    } catch {
        system.log.warning(
            "A message didn't reach its conversation",
            metadata: ["conversation": "\(conversation.publicID.rawValue)", "error": "\(error)"])
        try await writer.write(
            publicAPIErrorEvent(
                conversationID: conversation.publicID, code: "message_rejected",
                message: "The message could not be accepted."))
    }
}
