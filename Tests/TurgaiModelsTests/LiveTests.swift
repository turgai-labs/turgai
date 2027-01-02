import Foundation
import Mosaic
import Testing

@testable import TurgaiModels

struct LiveTests {
    @Test
    func messageRequestRoundTrip() throws {
        let messageID = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let request = ChatMessageRequest(
            id: MessageID(rawValue: messageID),
            text: "Hello"
        )

        let data = try JSONEncoder().encode(request)
        let decoded = try JSONDecoder().decode(ChatMessageRequest.self, from: data)

        #expect(decoded == request)
    }

    /// A message says which conversation it's said in, how it was made, and what was so when it
    /// was said: one that tells nothing is written, and reads as telling nothing.
    @Test
    func aMessageTellsWhatWasSoWhenItWasSaid() throws {
        let dinner = ConversationID(rawValue: "dinner")
        let spoken = LiveCommand.message(
            SendMessageRequest(
                id: MessageID(), text: "Hello",
                context: MessageContext(facts: [.init(kind: .init(rawValue: "object"), description: "About the forecast.")]),
                kind: .spoken),
            in: dinner)
        let sent = try JSONEncoder().encode(spoken)
        #expect(try JSONDecoder().decode(LiveCommand.self, from: sent) == spoken)

        let plain =
            #"{"type":"message","id":"AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE","text":"Hello","conversationID":"dinner"}"#
        guard case .message(let request, let conversation) = try JSONDecoder().decode(
            LiveCommand.self, from: Data(plain.utf8))
        else {
            Issue.record("It isn't a message")
            return
        }
        #expect(request.context == .none)
        #expect(request.kind == .written)
        #expect(conversation == dinner)

        // A conversation is joined as a topic of the connection, by its space and its id.
        let join = LiveCommand.request(
            id: LiveRequestID(), .join(.conversation(space: SpaceID(rawValue: "family"), id: dinner)))
        #expect(try JSONDecoder().decode(LiveCommand.self, from: try JSONEncoder().encode(join)) == join)
    }

    @Test
    func eventEncodesConversationAndMessage() throws {
        let conversationID = ConversationID(rawValue: "bot-default-AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")
        let message = Message(
            id: MessageID(rawValue: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!), text: "Hello",
            author: ParticipantSummary(kind: .person, id: "ann", name: "Ann"), at: Date(timeIntervalSince1970: 1_000))
        let event = LiveEvent(payload: .message(conversationID: conversationID, message: message))
        let data = try JSONEncoder().encode(event)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["type"] as? String == "message")
        #expect(json["conversationID"] as? String == conversationID.rawValue)
        #expect((json["message"] as? [String: Any])?["text"] as? String == "Hello")
        #expect(try JSONDecoder().decode(LiveEvent.self, from: data) == event)
    }

    /// A message being made comes in frames, part by part, under the id it'll be said with: a part
    /// starts, saying what it is and, with the message's first part, what the message is; its
    /// chunks follow; and it ends. The same from whoever sends it as to whoever is told of it.
    @Test
    func aMessageBeingMadeComesInFrames() throws {
        let conversationID = ConversationID(rawValue: "bot-default")
        let message = MessageID(rawValue: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!)
        let ann = ParticipantSummary(kind: .person, id: "ann", name: "Ann")
        let start = Frame.start(Header("audio/pcm;rate=24000", about: About(kind: .spoken, author: ann)))

        let event = LiveEvent(payload: .frame(conversationID: conversationID, start, of: message, part: 1))
        let data = try JSONEncoder().encode(event)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["type"] as? String == "frame")
        #expect(json["part"] as? Int == 1)
        let header = (json["frame"] as? [String: Any])?["start"] as? [String: Any]
        #expect(header?["mediaType"] as? String == "audio/pcm;rate=24000")
        #expect((header?["about"] as? [String: Any])?["kind"] as? String == "spoken")
        #expect(try JSONDecoder().decode(LiveEvent.self, from: data) == event)

        // What follows its start is only its chunks, and its end.
        for frame in [start, .chunk(Data([1, 2, 3, 4])), .end] {
            let told = LiveEvent(payload: .frame(conversationID: conversationID, frame, of: message, part: 1))
            #expect(try JSONDecoder().decode(LiveEvent.self, from: JSONEncoder().encode(told)) == told)
            let command = LiveCommand.frame(frame, of: message, part: 1, in: conversationID)
            #expect(try JSONDecoder().decode(LiveCommand.self, from: JSONEncoder().encode(command)) == command)
        }
    }

    /// A push names what it asks, and its ref; its reply carries the ref back, with how it went.
    @Test
    func pushesAndRepliesRoundTrip() throws {
        let ref = LiveRequestID(rawValue: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!)
        let dinner = ConversationID(rawValue: "dinner")
        let family = SpaceID(rawValue: "family")
        for ask in [
            LiveRequest.join(.memory), .leave(.memory), .join(.tasks(space: family)), .leave(.tasks(space: family)),
            .memory, .forgetMemory, .setRemembering(.off),
            .archiveSpace(family), .unarchiveSpace(family), .leaveConversation(dinner, of: family),
            .deleteConversation(dinner, of: family),
            .changeSchedule(in: TaskListing.Chat(rawValue: "turgai:dinner"), of: family, named: "news", .pause),
            .cancelReminder(in: TaskListing.Chat(rawValue: "turgai:dinner"), of: family, named: "tea"),
            .messages(in: ConversationID(rawValue: "dinner"), of: family, before: MessageID()),
        ] {
            let push = LiveCommand.request(id: ref, ask)
            #expect(try JSONDecoder().decode(LiveCommand.self, from: JSONEncoder().encode(push)) == push)
        }
        let json = try #require(
            JSONSerialization.jsonObject(
                with: JSONEncoder().encode(LiveCommand.request(id: ref, .setRemembering(.off)))) as? [String: Any])
        #expect(json["type"] as? String == "push")
        #expect(json["ask"] as? String == "memory.remembering")
        #expect(json["remembering"] as? String == "off")

        let memory = MemorySummary(nodes: [.init(name: "home", said: "Haar", children: [])], remembering: .on)
        // A join answers with what its topic is now.
        let remembered = LiveEvent(payload: .memory(memory))
        for reply in [
            LiveResponse.ok, .memory(memory), .joined(remembered), .asked(UUID()), .failed(ChatError(code: "push_failed", message: "No")),
            .messages(
                MessagePage(
                    messages: [Message(id: MessageID(), text: "hi", at: Date(timeIntervalSince1970: 1))],
                    hasEarlier: true)),
        ] {
            let event = LiveEvent(payload: .response(to: ref, reply))
            #expect(try JSONDecoder().decode(LiveEvent.self, from: JSONEncoder().encode(event)) == event)
        }
        #expect(try JSONDecoder().decode(LiveEvent.self, from: JSONEncoder().encode(remembered)) == remembered)
        #expect(remembered.type.rawValue == "memory")
        // A space's tasks come as they are, then each change.
        let news = TaskListing(
            id: TaskListing.ID(rawValue: "news"), title: "news", does: "asks for the news",
            when: .repeating("daily at 08:00 (Europe/Berlin)"), paused: false,
            kind: .schedule(in: TaskListing.Chat(rawValue: "turgai:dinner"), named: "news"))
        let alarm = TaskListing(
            id: TaskListing.ID(rawValue: "alarm"), title: "ticker · alarm", does: nil,
            when: .once(Date(timeIntervalSince1970: 60)),
            paused: false, kind: .object)
        for (payload, type) in [
            (LiveEvent.Payload.tasks(space: family, tasks: [news, alarm]), "tasks"),
            (.taskKept(space: family, task: news), "task.kept"),
            (.taskEnded(space: family, id: alarm.id), "task.ended"),
        ] {
            let event = LiveEvent(payload: payload)
            #expect(try JSONDecoder().decode(LiveEvent.self, from: JSONEncoder().encode(event)) == event)
            #expect(event.type.rawValue == type)
        }
        let deleted = LiveEvent(payload: .conversationDeleted(conversationID: dinner))
        #expect(try JSONDecoder().decode(LiveEvent.self, from: JSONEncoder().encode(deleted)) == deleted)
        #expect(deleted.type.rawValue == "conversation.deleted")
    }
    /// The person's preferences are joined as they are, then come again as they change; what's sent
    /// to change them sets only what it holds. A space's page order is kept under the space's id.
    @Test
    func preferencesRoundTrip() throws {
        let ref = LiveRequestID(rawValue: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!)
        let family = SpaceID(rawValue: "family")
        let preferences = Preferences(pageOrder: [
            family: [MadeObjectID(rawValue: "menu"), MadeObjectID(rawValue: "clock")]
        ])
        for ask in [LiveRequest.join(.preferences), .leave(.preferences), .setPreferences(preferences)] {
            let push = LiveCommand.request(id: ref, ask)
            #expect(try JSONDecoder().decode(LiveCommand.self, from: JSONEncoder().encode(push)) == push)
        }
        let json = try #require(
            JSONSerialization.jsonObject(
                with: JSONEncoder().encode(LiveCommand.request(id: ref, .setPreferences(preferences))))
                as? [String: Any])
        #expect(json["ask"] as? String == "preferences.set")
        let set = try #require(json["preferences"] as? [String: Any])
        #expect((set["pageOrder"] as? [String: [String]])?["family"] == ["menu", "clock"])

        let event = LiveEvent(payload: .preferences(preferences))
        #expect(try JSONDecoder().decode(LiveEvent.self, from: JSONEncoder().encode(event)) == event)
        #expect(event.type.rawValue == "preferences")
    }

    /// A space's objects and pages come as they are, then again as they change; a page comes as
    /// what it shows, or why it can't be shown; a press goes with the layout it was pressed on.
    @Test
    func objectsAndPagesRoundTrip() throws {
        let ref = LiveRequestID(rawValue: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!)
        let family = SpaceID(rawValue: "family")
        let menu = MadeObjectID(rawValue: "menu")
        let order = try #require(PiecePath("page/order"))
        for ask in [
            LiveRequest.join(.objects(space: family)), .join(.pages(space: family)), .leave(.pages(space: family)),
            .join(.page(space: family, page: menu)),
            .actOnPage(space: family, page: menu, path: order, version: 7, event: .switched(true)),
        ] {
            let push = LiveCommand.request(id: ref, ask)
            #expect(try JSONDecoder().decode(LiveCommand.self, from: JSONEncoder().encode(push)) == push)
        }
        let widget = Widget.text(try Text("count", "3 ordered"))
        let mac = ObjectListing(
            id: "mac", title: "Mac", summary: nil, actions: ["status"], events: [], node: "127.0.0.1:2550", made: nil)
        for (payload, type) in [
            (LiveEvent.Payload.objects(space: family, objects: [mac]), "objects"),
            (
                .pages(
                    space: family, pages: [PageListing(id: menu, title: "Menu", summary: nil, preview: .medium(widget))]
                ),
                "pages"
            ),
            (
                .page(space: family, page: menu, shown: PageShown(widget: widget, version: 7, preview: .small(widget))),
                "page"
            ),
            (.pageFailed(space: family, page: menu, reason: "two pieces are called order"), "page.failed"),
            (.pageRemoved(space: family, page: menu), "page.removed"),
            (
                .closed(conversationID: ConversationID(rawValue: "c"), requestID: UUID(), closing: .withdrawn),
                "closed"
            ),
        ] {
            let event = LiveEvent(payload: payload)
            #expect(try JSONDecoder().decode(LiveEvent.self, from: JSONEncoder().encode(event)) == event)
            #expect(event.type.rawValue == type)
        }
    }
    /// Their spaces and conversations are topics too: each join named, and each answered with
    /// the whole list.
    @Test
    func spacesAndConversationsRoundTrip() throws {
        let ref = LiveRequestID(rawValue: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!)
        for ask in [LiveRequest.join(.spaces), .leave(.spaces), .join(.conversations), .leave(.conversations)] {
            let push = LiveCommand.request(id: ref, ask)
            #expect(try JSONDecoder().decode(LiveCommand.self, from: JSONEncoder().encode(push)) == push)
        }
        // As the web's spaces page writes it.
        let written =
            #"{"type":"push","ref":{"rawValue":"00000000-0000-0000-0000-000000000001"},"ask":"join","topic":"spaces"}"#
        #expect(
            try JSONDecoder().decode(LiveCommand.self, from: Data(written.utf8))
                == .request(
                    id: LiveRequestID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!),
                    .join(.spaces)))
        let family = SpaceSummary(
            id: SpaceID(rawValue: "family"), name: "Family",
            permissions: SpacePermissions(
                people: .see, bots: .use, requests: nil, tasks: nil, integrations: false, deleteConversations: false,
                configureSpace: false),
            status: .active)
        let dinner = Conversation(
            id: ConversationID(rawValue: "dinner"), title: "plan dinner",
            spaceID: family.id, people: 2)
        for (payload, type) in [
            (LiveEvent.Payload.spaces([family]), "spaces"),
            (.conversations([dinner]), "conversations"),
        ] {
            let joined = LiveEvent(payload: .response(to: ref, .joined(LiveEvent(payload: payload))))
            #expect(try JSONDecoder().decode(LiveEvent.self, from: JSONEncoder().encode(joined)) == joined)
            #expect(LiveEvent(payload: payload).type.rawValue == type)
        }
    }

    /// A conversation's join is answered with what it is now, and who comes and goes follows; a
    /// space's people, bots and integrations are topics of their own: each reads back as it was
    /// written.
    @Test
    func aConversationsSnapshotAndASpacesListsRoundTrip() throws {
        let dinner = ConversationID(rawValue: "dinner")
        let family = SpaceID(rawValue: "family")
        let cat = ParticipantSummary(kind: .person, id: "account-cat", name: "cat")
        let events: [LiveEvent] = [
            LiveEvent(payload: .conversation(ConversationShown(conversationID: dinner, participants: [cat], messages: MessagePage(messages: [], hasEarlier: false)))),
            LiveEvent(payload: .participantJoined(conversationID: dinner, cat)),
            LiveEvent(payload: .participantLeft(conversationID: dinner, ParticipantRef(kind: .person, id: "account-cat"))),
            LiveEvent(payload: .people(space: family, people: [SpacePerson(id: "account-cat", name: "cat", groups: [])])),
            LiveEvent(payload: .bots(space: family, bots: [])),
            LiveEvent(payload: .integrations(space: family, integrations: [])),
        ]
        for event in events {
            #expect(try JSONDecoder().decode(LiveEvent.self, from: JSONEncoder().encode(event)) == event)
        }
        for topic in [LiveTopic.people(space: family), .bots(space: family), .integrations(space: family)] {
            let joining = LiveCommand.request(id: LiveRequestID(), .join(topic))
            #expect(try JSONDecoder().decode(LiveCommand.self, from: JSONEncoder().encode(joining)) == joining)
        }
    }
}
