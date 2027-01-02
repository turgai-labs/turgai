import DistributedCluster
import EventSourcing
import Hail
import Testing
import TurgaiCalls
import TurgaiPeople
import TurgaiSpaces

@testable import TurgaiConversations

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A person keeps the spaces and conversations they're in, as each tells them, and whoever follows
/// them is told what they are now, then each change.
@Suite(.serialized)
struct PersonListsTests {
    /// Their spaces: the ones they made or joined, the first first; one they left isn't theirs.
    /// Someone following them is told each as it happens.
    @Test(.timeLimit(.minutes(1)))
    func aPersonKeepsTheSpacesTheyreIn() async throws {
        try await withClusterSystem("spaces", store: MemoryEventStore(), hostsVirtualActors: true, people: []) {
            system in
            let family = try await madeSpace("Family", by: .ann, on: system)
            let bob = try await User.identified(by: .bob, on: system)
            let heard = Heard()
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            #expect(try await bob.follow(.spaces, from: connection) == UserFollow(following: .started, now: .spaces([])))

            let work = try await madeSpace("Work", by: .ann, joinedBy: [.bob], on: system)
            try await Space.identified(by: work, on: system).rename(to: SpaceName("Office")!, by: .ann)
            try await Space.identified(by: work, on: system).leave(.bob)

            #expect(try await User.identified(by: .ann, on: system).spaces() == [family.address, work.address])
            #expect(try await bob.spaces().isEmpty)
            #expect(await heard.changes(3) == [.joined(work.address), .relisted(work.address), .left(work.address)])
            try await bob.disconnect(connection)
        }
    }

    /// A person follows a topic from their first connection that follows it until their last one
    /// stops: whoever keeps its followers by person is told only then.
    @Test(.timeLimit(.minutes(1)))
    func aPersonStartsAndStopsFollowingWithTheirFirstAndLastConnection() async throws {
        try await withClusterSystem("following", store: MemoryEventStore(), hostsVirtualActors: true, people: []) {
            system in
            let family = try await madeSpace("Family", by: .ann, on: system)
            let ann = try await User.identified(by: .ann, on: system)
            let phone = UserConnection(actorSystem: system) { _ in }
            let mac = UserConnection(actorSystem: system) { _ in }
            let tasks = UserTopic.space(family.address, .tasks)

            #expect(try await ann.follow(tasks, from: phone).following == .started)
            #expect(try await ann.follow(tasks, from: mac).following == .continues)
            #expect(try await ann.follow(tasks, from: phone).following == .continues)
            #expect(try await ann.unfollow(tasks, from: phone) == .continues)
            #expect(try await ann.unfollow(tasks, from: mac) == .stopped)
            #expect(try await ann.follow(tasks, from: mac).following == .started)
            try await ann.disconnect(phone)
            try await ann.disconnect(mac)
        }
    }

    /// A connection that couldn't be told something goes on following: it's told the next thing,
    /// and what it followed is still its own to leave when it closes.
    @Test(.timeLimit(.minutes(1)))
    func aConnectionThatCouldntBeToldStillFollowsUntilItCloses() async throws {
        try await withClusterSystem("untold", store: MemoryEventStore(), hostsVirtualActors: true, people: []) {
            system in
            let family = try await madeSpace("Family", by: .ann, on: system)
            let ann = try await User.identified(by: .ann, on: system)
            let heard = Heard()
            let connection = UserConnection(actorSystem: system) { change in
                await heard.add(change)
                // The first thing it's told can't be shown.
                if await heard.changes.count == 1 { throw CancellationError() }
            }
            let tasks = UserTopic.space(family.address, .tasks)
            #expect(try await ann.follow(tasks, from: connection).following == .started)

            #expect(try await ann.changed(.tasks, in: family.address))
            #expect(try await ann.changed(.tasks, in: family.address))
            #expect(await heard.changes(2).count == 2, "it wasn't told again")
            // Closed, what only it followed is told to whoever closes it.
            #expect(try await ann.disconnect(connection) == [tasks])
        }
    }

    /// Their conversations, the one something was last said in first; one they left or that was
    /// deleted isn't theirs. Someone following them is told each change.
    @Test(.timeLimit(.minutes(1)))
    func aPersonKeepsTheConversationsTheyreIn() async throws {
        try await withClusterSystem("chats", store: MemoryEventStore(), hostsVirtualActors: true, people: []) {
            system in
            let id = try await madeSpace("Family", by: .ann, joinedBy: [.bob], on: system)
            let family = try await Space.identified(by: id, on: system)
            let address = id.address
            let ann = try await User.identified(by: .ann, on: system)
            let heard = Heard()
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            #expect(
                try await ann.follow(.conversations, from: connection)
                    == UserFollow(following: .started, now: .conversations([])))

            let first = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            let second = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(first, with: nil, by: .ann)
            try await family.start(second, with: nil, by: .ann)
            #expect(try await ann.conversations() == [second.address(in: address), first.address(in: address)])

            try await family.leave(second, as: .ann)
            try await family.delete(first, by: .ann)
            #expect(try await ann.conversations().isEmpty)
            #expect(
                await heard.changes(4) == [
                    .joinedConversation(first.address(in: address)), .joinedConversation(second.address(in: address)),
                    .leftConversation(second.address(in: address)), .deletedConversation(first.address(in: address)),
                ])
            try await ann.disconnect(connection)
        }
    }
}

extension PersonListsTests {
    /// A person joins one of their conversations, as swift-chat's participant joins its room, and
    /// their connection that follows it hears what happens in it, until it stops following.
    @Test(.timeLimit(.minutes(1)))
    func aPersonFollowsAConversationThroughTheirUser() async throws {
        try await withClusterSystem("follow", store: MemoryEventStore(), hostsVirtualActors: true, people: []) {
            system in
            let id = try await madeSpace("Family", by: .ann, on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            let address = chat.address(in: id.address)
            let ann = try await User.identified(by: .ann, on: system)
            let heard = Heard()
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            _ = try await ann.follow(.conversation(address), from: connection)
            let room = try await family.conversation(chat, for: .ann)
            try await ann.send(.join, to: room)

            try await family.notify(chat, "Tea's ready")
            // Its space's notice is a message as any other, said by the space.
            let notices = await heard.changes(1).compactMap { change -> String? in
                guard case .conversation(address, .said(let message)) = change, message.by == .space else { return nil }
                return message.text
            }
            #expect(notices == ["Tea's ready"])

            // No longer followed, it's heard no more: what's said then is kept for whoever follows next.
            _ = try await ann.unfollow(.conversation(address), from: connection)
            try await family.notify(chat, "Again")
            #expect(await heard.said(2) == ["Tea's ready"])
            try await ann.disconnect(connection)
        }
    }
}

extension PersonListsTests {
    /// What a person says, sent to the conversation from them, reaches whoever follows it; someone
    /// who isn't one of its people can't say anything in it.
    @Test(.timeLimit(.minutes(1)))
    func whatsSaidReachesWhoeverFollows() async throws {
        try await withClusterSystem("say", store: MemoryEventStore(), hostsVirtualActors: true, people: []) {
            system in
            let id = try await madeSpace("Family", by: .ann, joinedBy: [.bob], on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            let address = chat.address(in: id.address)
            let room = try await family.conversation(chat, for: .ann)
            let bob = try await User.identified(by: .bob, on: system)
            await #expect(throws: ConversationRefusal.notInIt) {
                try await bob.send(.message(Said(text: "Hi")), to: room)
            }

            try await family.add(.person(Person(UserID.bob)), to: chat, by: .ann)
            let ann = try await User.identified(by: .ann, on: system)
            let heard = Heard()
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            _ = try await bob.follow(.conversation(address), from: connection)
            try await bob.send(.join, to: room)
            try await ann.send(.message(Said(text: "Dinner at 7", to: [.person(Person(UserID.bob))])), to: room)

            let said = await heard.changes(1).compactMap { change -> String? in
                guard case .conversation(address, .said(let message)) = change else { return nil }
                return message.text
            }
            #expect(said == ["Dinner at 7"])
            try await bob.disconnect(connection)
        }
    }
}

extension PersonListsTests {
    /// What a person says from their app reaches their own connection that follows it: that's how
    /// the app knows it was taken.
    @Test(.timeLimit(.minutes(1)))
    func whatsSaidReachesItsOwnWriter() async throws {
        try await withClusterSystem("own", store: MemoryEventStore(), hostsVirtualActors: true, people: []) {
            system in
            let id = try await madeSpace("Family", by: .ann, joinedBy: [.bob], on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            try await family.add(.person(Person(UserID.bob)), to: chat, by: .ann)
            let address = chat.address(in: id.address)
            let room = try await family.conversation(chat, for: .ann)
            let ann = try await User.identified(by: .ann, on: system)
            let heard = Heard()
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            _ = try await ann.follow(.conversation(address), from: connection)
            try await ann.send(.join, to: room)
            // Said to Bob, so no bot answers here.
            try await ann.send(.message(Said(text: "Dinner at 7", to: [.person(Person(UserID.bob))])), to: room)

            let said = await heard.changes(1).compactMap { change -> String? in
                guard case .conversation(address, .said(let message)) = change else { return nil }
                return message.text
            }
            #expect(said == ["Dinner at 7"])
            try await ann.disconnect(connection)
        }
    }
}

extension PersonListsTests {
    /// Who follows a conversation is its own fact, journaled: kept as they join, let go as they
    /// leave, so a conversation that comes back elsewhere still tells whoever follows it.
    @Test(.timeLimit(.minutes(1)))
    func aConversationKeepsWhoFollowsIt() async throws {
        let store = MemoryEventStore()
        try await withClusterSystem("followers", store: store, hostsVirtualActors: true, people: []) { system in
            let id = try await madeSpace("Family", by: .ann, on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            let room = try await family.conversation(chat, for: .ann)
            let ann = try await User.identified(by: .ann, on: system)
            try await ann.send(.join, to: room)
            try await ann.send(.join, to: room)
            try await ann.send(.disconnect, to: room)

            let events: EventStream<ConversationEvent> = try await store.eventStream(
                id: Conversation.persistenceID(for: chat, in: id.address), fromSequenceNumber: 0)
            // Its bot follows it too, from its start: Ann's User is the one this is about.
            let annsUser = try #require(ann.id.virtualActorID).rawValue
            var followed: [String] = []
            for try await envelope in events {
                switch envelope.event {
                case .followed(let follower, _) where follower.rawValue == annsUser:
                    followed.append("followed \(follower.rawValue)")
                case .unfollowed(let follower) where follower.rawValue == annsUser:
                    followed.append("unfollowed \(follower.rawValue)")
                default: break
                }
            }
            #expect(followed == ["followed \(annsUser)", "unfollowed \(annsUser)"])
        }
    }
}

extension PersonListsTests {
    /// A reply its conversation keeps, not yet taken, reaches a person's app as they join it, and
    /// is kept as delivered once it's taken.
    @Test(.timeLimit(.minutes(1)))
    func aKeptReplyReachesWhoeverJoins() async throws {
        let store = MemoryEventStore()
        let helper = ollamaBot("Helper")
        try await withClusterSystem("reply", store: store, hostsVirtualActors: true, people: []) { system in
            let id = try await madeSpace("Family", by: .ann, bot: helper, on: system)
            let family = try await Space.identified(by: id, on: system)
            // A conversation whose bot answered while no one followed it.
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            let ann = Person(UserID.ann)
            let bot = TurgaiConversations.BotID(helper.id)
            let asked = TurgaiConversations.Message(
                conversationID: chat, by: .participant(.person(ann)), text: "Dinner?", at: Date())
            let reply = TurgaiConversations.Message(
                conversationID: chat, by: .participant(.bot(bot)), text: "Pasta", at: Date(), replyingTo: [asked.id])
            let journal = Conversation.persistenceID(for: chat, in: id.address)
            let events: [ConversationEvent] = [
                .started, .joined(.bot(bot)), .joined(.person(ann)), .said(asked), .delivered(asked.id), .said(reply),
            ]
            for (number, event) in events.enumerated() {
                try await store.persistEvent(event, id: journal, sequenceNumber: Int64(number + 1), tags: [])
            }

            let address = chat.address(in: id.address)
            let user = try await User.identified(by: .ann, on: system)
            let heard = Heard()
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            _ = try await user.follow(.conversation(address), from: connection)
            try await user.send(.join, to: try await family.conversation(chat, for: .ann))

            let replies = await heard.changes(1).compactMap { change -> String? in
                guard case .conversation(address, .said(let message)) = change else { return nil }
                return message.text
            }
            #expect(replies == ["Pasta"])
            #expect(await delivered(reply.id, in: journal, of: store))
            try await user.disconnect(connection)
        }
    }
}

extension PersonListsTests {
    /// What's said through one of its followers isn't told back to it, which shows it already:
    /// everyone else following is told.
    @Test(.timeLimit(.minutes(1)))
    func whatsSaidIsntToldBackWhereItCameThrough() async throws {
        try await withClusterSystem("through", store: MemoryEventStore(), hostsVirtualActors: true, people: []) {
            system in
            let id = try await madeSpace("Family", by: .ann, joinedBy: [.bob], on: system)
            let family = try await Space.identified(by: id, on: system)
            let chat = ConversationID(channel: ChannelID("turgai"), externalAddress: .init(UUID().uuidString))
            try await family.start(chat, with: nil, by: .ann)
            try await family.add(.person(Person(UserID.bob)), to: chat, by: .ann)
            let address = chat.address(in: id.address)
            let room = try await family.conversation(chat, for: .ann)
            let (ann, bob) = (
                try await User.identified(by: .ann, on: system), try await User.identified(by: .bob, on: system)
            )
            let (annHeard, bobHeard) = (Heard(), Heard())
            let annsApp = UserConnection(actorSystem: system) { await annHeard.add($0) }
            let bobsApp = UserConnection(actorSystem: system) { await bobHeard.add($0) }
            _ = try await ann.follow(.conversation(address), from: annsApp)
            _ = try await bob.follow(.conversation(address), from: bobsApp)
            try await ann.send(.join, to: room)
            try await bob.send(.join, to: room)

            // Said through Ann's own follower, as a platform's chat passes on what's written there.
            let through = try #require(ann.id.virtualActorID)
            try await ann.send(
                .message(Said(text: "Dinner at 7", to: [.person(Person(UserID.bob))], through: through)), to: room)

            #expect(await bobHeard.said(1) == ["Dinner at 7"])
            #expect(await annHeard.said(1).isEmpty)
            try await ann.disconnect(annsApp)
            try await bob.disconnect(bobsApp)
        }
    }
}

/// Whether the message `message` is kept as delivered in `journal`, once it is, or after two
/// seconds: it's kept a moment after it's taken.
private func delivered(_ message: MessageID, in journal: String, of store: MemoryEventStore) async
    -> Bool
{
    for _ in 0..<100 {
        do {
            let events: EventStream<ConversationEvent> = try await store.eventStream(id: journal, fromSequenceNumber: 0)
            for try await envelope in events where envelope.event == .delivered(message) { return true }
        } catch {
            Issue.record(error)
            return false
        }
        do { try await Task.sleep(for: .milliseconds(20)) } catch { return false }
    }
    return false
}

/// What a person's follower was told, in order.
private actor Heard {
    private(set) var changes: [UserChange] = []

    func add(_ change: UserChange) {
        changes.append(change)
    }

    /// What it was told, once it's `count` changes, or after two seconds: each is told a moment
    /// after it happens.
    func changes(_ count: Int) async -> [UserChange] {
        for _ in 0..<100 where changes.count < count { try? await Task.sleep(for: .milliseconds(20)) }
        return changes
    }

    /// What was said in the conversations it follows, once there are `count` such things, or after
    /// two seconds.
    func said(_ count: Int) async -> [String] {
        var said: [String] { changes.compactMap { if case .conversation(_, .said(let message)) = $0 { message.text } else { nil } } }
        for _ in 0..<100 where said.count < count { try? await Task.sleep(for: .milliseconds(20)) }
        return said
    }
}

extension PersonListsTests {
    /// What someone in a space asks its admins is theirs to answer, wherever they are: an admin
    /// following the space's requests is told as it's asked and as it's answered, and sees it among
    /// what they may answer; someone who may not answer it doesn't.
    @Test(.timeLimit(.minutes(1)))
    func aSpacesAdminsAreAskedWhereverTheyAre() async throws {
        try await withClusterSystem("requests", store: MemoryEventStore(), hostsVirtualActors: true, people: []) {
            system in
            let id = try await madeSpace("Family", by: .ann, joinedBy: [.bob], on: system)
            let family = try await Space.identified(by: id, on: system)
            let topic = UserTopic.space(id.address, .requests)
            let ann = try await User.identified(by: .ann, on: system)
            let heard = Heard()
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            _ = try await ann.follow(topic, from: connection)
            try await family.join(.requests, by: .ann)

            let forecast = Actions.http("https://example.com/forecast")
            let scope = try await family.scope(of: .bob)
            let decided = try await CallChain.asking(scope, in: nil) {
                try await family.decide([forecast], for: .start(scope, in: nil))
            }
            guard case .asked(let asked) = decided else {
                Issue.record("what a member may not run wasn't asked")
                return
            }
            #expect(await heard.changes(1) == [.space(id.address, .requests)])
            #expect(try await family.waiting(answerableBy: .ann).map(\.id) == [asked.id])
            #expect(try await family.waiting(answerableBy: .bob).isEmpty)

            try await family.answer(asked.id, .no, by: .ann)
            #expect(await heard.changes(2).count == 2)
            #expect(try await family.waiting(answerableBy: .ann).isEmpty)
            try await ann.disconnect(connection)
        }
    }

    /// Someone following a space's bots is told each time they change, as a bot is added; following
    /// its people, each time someone joins: whoever changed them.
    @Test(.timeLimit(.minutes(1)))
    func aSpacesBotsAndPeopleAreFollowed() async throws {
        try await withClusterSystem("lists", store: MemoryEventStore(), hostsVirtualActors: true, people: []) {
            system in
            let id = try await madeSpace("Family", by: .ann, on: system)
            let family = try await Space.identified(by: id, on: system)
            let ann = try await User.identified(by: .ann, on: system)
            let heard = Heard()
            let connection = UserConnection(actorSystem: system) { await heard.add($0) }
            for list in [SpaceTopic.bots, .people] {
                _ = try await ann.follow(.space(id.address, list), from: connection)
                try await family.join(list, by: .ann)
            }

            try await family.addBot(ollamaBot("Chef"), by: .ann)
            #expect(await heard.changes(1) == [.space(id.address, .bots)])
            let token = SpaceInviteToken.new()
            try await family.invite(SpaceInvite(hash: token.hash, by: .ann, lifetime: .untilUsed))
            try await family.join(with: token.hash, as: .bob)
            #expect(await heard.changes(2).last == .space(id.address, .people))
            try await ann.disconnect(connection)
        }
    }
}
