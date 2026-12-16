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

/// A topic followed: what it follows through the person, what it is now, as a join's answer tells
/// it, how a change is shown, and what else ends as it's left.
struct Followed: Sendable {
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

    /// One of a space's lists, `topic`: what it is as `read` reads it, now and again each time it
    /// changes.
    static func space(
        _ topic: UserTopic, log: Logger, read: @escaping @Sendable () async throws -> LiveEvent.Payload
    ) -> Followed {
        let now: @Sendable () async -> LiveEvent.Payload? = {
            do {
                return try await read()
            } catch {
                log.warning("A space's list wasn't read", metadata: ["topic": "\(topic)", "error": "\(error)"])
                return nil
            }
        }
        return .space(topic, now: now) { change in
            guard case .space(_, let changed) = change, case .space(_, changed) = topic else { return nil }
            return await now()
        }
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
enum Following {
    case spaces
    case conversations
    case memory
    case preferences
    case tasks(TurgaiSpaces.SpaceID)
    case objects(TurgaiSpaces.SpaceID)
    case pages(TurgaiSpaces.SpaceID)
    case page(TurgaiSpaces.SpaceID, ObjectIdentity)
    case requests(TurgaiSpaces.SpaceID)
    case people(TurgaiSpaces.SpaceID)
    case bots(TurgaiSpaces.SpaceID)
    case integrations(TurgaiSpaces.SpaceID)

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
        case .people(let space):
            guard let id = TurgaiSpaces.SpaceID(space) else { return nil }
            self = .people(id)
        case .bots(let space):
            guard let id = TurgaiSpaces.SpaceID(space) else { return nil }
            self = .bots(id)
        case .integrations(let space):
            guard let id = TurgaiSpaces.SpaceID(space) else { return nil }
            self = .integrations(id)
        // Followed as a conversation is, not as these are: its join is answered on its own.
        case .conversation:
            return nil
        }
    }
}

/// `following` followed for `person`, on the connection `writer` writes to: each change told as it
/// comes, until it's left. What it is now, its join's answer tells.
func follow(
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
                return .spaces(spaces)
            case .joined(let address): return try await listed(address).map { .spaceJoined(SpaceSummary($0)) }
            case .relisted(let address): return try await listed(address).map { .spaceListed(SpaceSummary($0)) }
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
                return .conversations(conversations)
            case .joinedConversation(let address):
                return try await turgaiListing(of: address, for: person, on: system).map {
                    .conversationJoined(.init($0))
                }
            case .said(let address):
                guard let listing = try await turgaiListing(of: address, for: person, on: system),
                    await !topics.follows(listing.id)
                else { return nil }
                return .conversationSaid(.init(listing))
            case .retitled(let address):
                return try await turgaiListing(of: address, for: person, on: system).map {
                    .conversationTitled(.init($0))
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
    case .people(let space):
        // Its people, by name, with their groups.
        let reached = try await Space.identified(by: space, on: system)
        let names = ParticipantNames(auth: dependencies.auth, in: space, on: system)
        return .space(.space(space.address, .people), log: system.log) {
            .people(space: space.api, people: try await people(of: reached, for: person, named: names))
        }
    case .bots(let space):
        // Its bots, the main first.
        let reached = try await Space.identified(by: space, on: system)
        return .space(.space(space.address, .bots), log: system.log) {
            .bots(space: space.api, bots: try await bots(of: reached, for: person))
        }
    case .integrations(let space):
        // Its integrations, and how each runs.
        let reached = try await Space.identified(by: space, on: system)
        let secrets = dependencies.channelSecrets
        return .space(.space(space.address, .integrations), log: system.log) {
            .integrations(
                space: space.api,
                integrations: try await integrations(of: reached, space, for: person, secrets: secrets, on: system))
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
                        "took": "\(ContinuousClock.now - started)",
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
                            "took": "\(ContinuousClock.now - started)",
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
func pageListings(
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
func keptTasks(in space: TurgaiSpaces.SpaceID, on system: ClusterSystem) async throws -> [KeptTask] {
    let keeper = TimerKeeper(on: system)
    return try await (keeper.schedules() + keeper.timers()).compactMap { KeptTask($0, in: space) }
}

/// The conversation `address`, as `person`'s list in Turgai's apps shows it: none for one
/// elsewhere, or one they can't read now.
func turgaiListing(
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
