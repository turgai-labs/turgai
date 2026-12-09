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

/// Where the conversations of Turgai's own apps are: each by the id it's given as it starts.
let turgaiChannel = ChannelID("turgai")

extension TurgaiMainWebApp {
    func registerPublicChatRoutes(
        on router: Router<BasicWebSocketRequestContext>,
        dependencies: TurgaiRouteDependencies
    ) {
        // Every API call comes from a client the API's configuration lets in.
        let api = router.group("api/v1").add(
            middleware: PublicAPIAuthorization(configuration: dependencies.apiConfiguration))
        // Someone who doesn't sign in, coming into a space as a guest, in its guests group: allowed
        // what its admins allow that group, nothing unless they do. With the cookie that says
        // they're them from now on.
        api.post("spaces/:space/guests") { _, context in
            guard let id = spaceID(in: context) else { return noSuchSpace() }
            let space = try await Space.identified(by: id, on: dependencies.system)
            guard try await space.status() != nil else { return noSuchSpace() }
            let (guest, token) = try await dependencies.auth.newGuest()
            try await space.admit(TurgaiPeople.UserID(guest), into: NonEmptySet(.guests))
            var response = Response(status: .created)
            response.setCookie(TurgaiWebSupport.guestCookie(token))
            return response
        }
        // Who's signed in: their id and name.
        api.get("me") { request, _ in
            guard let person = try await signedInPerson(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            let names = ParticipantNames(auth: dependencies.auth, in: nil)
            return try publicAPIResponse(Me(id: person.key, name: try await names.name(of: .person(Person(person)))))
        }
        // What's remembered about whoever's signed in, and whether they're remembered; remembering
        // turned on or off; and all of it forgotten.
        api.get("me/memory") { request, _ in
            guard let person = try await signedInPerson(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            return try publicAPIResponse(try await memory(of: person, on: dependencies.system))
        }
        api.put("me/memory/remembering") { request, context in
            guard let person = try await signedInPerson(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            let input = try await body(SetRememberingRequest.self, of: request, context: context)
            try await User.identified(by: person, on: dependencies.system).handle(
                .remember(Remembering(input.remembering)))
            return Response(status: .noContent)
        }
        api.delete("me/memory") { request, _ in
            guard let person = try await signedInPerson(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            try await User.identified(by: person, on: dependencies.system).handle(.forgetEverything)
            return Response(status: .noContent)
        }
        // What a provider offers, asked with what's chosen so far for a bot's model: with the key
        // typed, or else the one the bot named keeps, when it's for the same place.
        api.post("models") { request, context in
            guard let person = try await signedInPerson(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            let input = try await body(ModelsRequest.self, of: request, context: context)
            var saved: AgentProviderConfiguration?
            if let space = input.spaceID.flatMap(TurgaiSpaces.SpaceID.init), let id = input.botID,
                let bot = TurgaiAgents.BotID(id.rawValue)
            {
                saved = try await Space.identified(by: space, on: dependencies.system).bots(for: person)
                    .first { $0.id == bot }?.model.location
            }
            let draft = AgentDraft(
                BotConfiguration(
                    name: "", instructions: "",
                    model: ModelChoice(
                        provider: input.provider, address: input.address, apiKey: input.apiKey, model: "")))
            let answer: ModelsAnswer =
                switch await ModelSearch.search(draft, saved: saved, credentials: dependencies.agentCredentials) {
                case .found(let models): .found(models.map(\.rawValue))
                case .invalid(let field): .unavailable("The \(field) isn't valid.")
                case .unavailable(let reason): .unavailable(reason.sentence)
                }
            return try publicAPIResponse(answer)
        }
        registerConversations(on: api.group("conversations"), dependencies: dependencies)
        registerLinks(on: api.group("me/links"), dependencies: dependencies)
        registerSpaces(on: api.group("spaces"), dependencies: dependencies)
        registerChatSocket(on: router, dependencies: dependencies)
        registerLiveSocket(on: router, dependencies: dependencies)
    }

    /// The web chat page's conversation, over a WebSocket, as HTML. Not behind the API's middleware:
    /// a socket it refuses isn't upgraded, rather than answered.
    private func registerChatSocket(
        on router: Router<BasicWebSocketRequestContext>, dependencies: TurgaiRouteDependencies
    ) {
        router.ws("/api/v1/chat") { request, _ in
            // Only one of a conversation's people opens it.
            guard dependencies.apiConfiguration.authorizes(request),
                let owner = try await chatOwner(from: request, auth: dependencies.auth),
                try await apiConversation(
                    request.uri.queryParameters["conversationID"].map(String.init),
                    in: request.uri.queryParameters["space"].map(String.init), readBy: owner.person,
                    dependencies: dependencies) != nil
            else {
                return .dontUpgrade
            }
            return .upgrade([:])
        } onUpgrade: { inbound, outbound, context in
            guard let owner = try await chatOwner(from: context.request, auth: dependencies.auth),
                let conversation = try await apiConversation(
                    context.request.uri.queryParameters["conversationID"].map(String.init),
                    in: context.request.uri.queryParameters["space"].map(String.init), readBy: owner.person,
                    dependencies: dependencies)
            else {
                try await outbound.close(.policyViolation, reason: "Conversation not found")
                return
            }
            let userID = owner.person
            let names = ParticipantNames(auth: dependencies.auth, in: conversation.space, on: dependencies.system)
            do {
                let space = try await conversation.reached(on: dependencies.system)
                let history = try await publicAPIMessages(
                    try await space.history(of: conversation.domainID, for: userID), names: names)
                let status = try await space.status(of: conversation.domainID, for: userID)
                // The durable snapshot before live delivery, which could otherwise come first and be
                // replaced by it.
                let writer = HTMLChatSocketWriter(outbound: outbound, viewer: userID, names: names)
                try await writer.write(ChatLiveFragment.history(history.map { $0.shown(to: userID) }))
                if case .running = status {
                    try await writer.write(ChatLiveFragment.started())
                }
                // The person follows it through this socket's connection, and joins it themselves, as
                // swift-chat's participant joins its room.
                let address = conversation.domainID.address(in: conversation.space.address)
                let user = try await User.identified(by: userID, on: dependencies.system)
                let connection = UserConnection(actorSystem: dependencies.system) { change in
                    guard case .conversation(address, let event) = change else { return }
                    try await writer.write(event)
                }
                let room = try await space.conversation(conversation.domainID, for: userID)
                _ = try await user.follow(.conversation(address), from: connection)
                try await user.send(.join, to: room)
                do {
                    try await runHTMLChatSocket(
                        inbound: inbound, conversation: conversation, room: room, user: user, userID: userID,
                        on: dependencies.system)
                } catch {
                    dependencies.system.log.info("Chat connection ended", metadata: ["error": "\(error)"])
                }
                // Closed: the person no longer follows it, unless another connection of theirs does.
                if try await user.disconnect(connection).contains(.conversation(address)) {
                    try await user.send(.disconnect, to: room)
                }
            } catch {
                dependencies.system.log.info("Chat connection couldn't open", metadata: ["error": "\(error)"])
                try await outbound.close(.goingAway, reason: "Chat connection ended")
            }
        }
    }

    /// An app's one connection, over a WebSocket: the conversation it has open, with its history and
    /// live turns, and notices about the person's other conversations. Not behind the API's
    /// middleware: a socket the API refuses isn't upgraded, rather than answered; one whose session
    /// Turgai doesn't take is, and closed saying so, so the app asks to sign in again rather than
    /// connecting again.
    private func registerLiveSocket(
        on router: Router<BasicWebSocketRequestContext>, dependencies: TurgaiRouteDependencies
    ) {
        router.ws("/api/v1/live") { request, _ in
            guard dependencies.apiConfiguration.authorizes(request) else { return .dontUpgrade }
            return .upgrade([:])
        } onUpgrade: { inbound, outbound, context in
            guard let owner = try await chatOwner(from: context.request, auth: dependencies.auth) else {
                try await outbound.close(.policyViolation, reason: "Sign in first")
                return
            }
            let connection = UUID().uuidString
            let person = owner.person
            let writer = PublicChatSocketWriter(outbound: outbound)
            let shown = ShownConversation()
            let log = dependencies.system.log
            log.info("Live connection opened", metadata: ["connection": "\(connection)"])
            do {
                // What it's told about besides the conversation it shows, while it's joined.
                // The person's connection for this socket, as swift-chat's participant is: what it's
                // told, the topics joined show.
                let topics = try await JoinedTopics(for: person, on: dependencies.system, writer: writer)
                let connection = UserConnection(actorSystem: dependencies.system) { try await topics.tell($0) }
                await topics.connect(connection)
                defer { await topics.leaveAll() }

                try await withThrowingTaskGroup(of: Void.self) { group in
                    group.addTask {
                        for try await input in inbound.messages(maxSize: 1_000_000) {
                            guard case .text(let text) = input else { continue }
                            // One that doesn't read is the app's mistake: said, and the next read.
                            let command: TurgaiModels.LiveCommand
                            do {
                                command = try JSONDecoder().decode(TurgaiModels.LiveCommand.self, from: Data(text.utf8))
                            } catch {
                                dependencies.system.log.warning(
                                    "A live command didn't read", metadata: ["error": "\(error)"])
                                continue
                            }
                            switch command {
                            case .open(let space, let id):
                                guard
                                    let conversation = try await apiConversation(
                                        id.rawValue, in: space.rawValue, readBy: person, dependencies: dependencies)
                                else {
                                    try await writer.write(
                                        publicAPIErrorEvent(
                                            conversationID: id, code: "conversation_not_found",
                                            message: "The conversation does not exist."))
                                    continue
                                }
                                await shown.show(conversation)
                                try await writeOpened(
                                    conversation, for: person, on: writer, names: conversation.names,
                                    dependencies: dependencies)
                                // What happens in it from now on, as its events come through the
                                // person: only while it's the one shown.
                                do {
                                    try await topics.show(conversation) { event in
                                        guard
                                            let shownEvent = PublicChatEvent(
                                                event: event, publicConversationID: conversation.publicID,
                                                author: try await author(
                                                    of: event, answeredBy: conversation.bot?.id,
                                                    names: conversation.names)
                                            ).event
                                        else { return }
                                        try await writer.write(shownEvent)
                                    }
                                } catch {
                                    log.warning(
                                        "A conversation wasn't followed",
                                        metadata: ["conversation": "\(id.rawValue)", "error": "\(error)"])
                                    try await writer.write(
                                        publicAPIErrorEvent(
                                            conversationID: id, code: "conversation_unavailable",
                                            message: "The conversation could not be opened."))
                                    continue
                                }
                            case .message(let request):
                                guard let conversation = await shown.conversation else { continue }
                                try await say(
                                    request, in: conversation, as: person, through: topics, on: dependencies.system,
                                    writer: writer)
                            case .push(let ref, let ask):
                                let reply = await answer(
                                    ask, for: person, topics: topics, writer: writer, shown: shown,
                                    dependencies: dependencies)
                                let metadata: Logger.Metadata = [
                                    "connection": "\(connection)", "ref": "\(ref.rawValue)", "ask": "\(ask)",
                                    "reply": "\(reply)",
                                ]
                                do {
                                    try await writer.write(.init(payload: .reply(ref: ref, reply: reply)))
                                    log.info("Reply written", metadata: metadata)
                                } catch {
                                    log.warning(
                                        "Reply not written", metadata: metadata.merging(["error": "\(error)"]) { $1 })
                                    throw error
                                }
                            }
                        }
                    }
                    _ = try await group.next()
                    group.cancelAll()
                }
                log.info("Live connection closed", metadata: ["connection": "\(connection)"])
            } catch {
                log.warning("Live connection ended", metadata: ["connection": "\(connection)", "error": "\(error)"])
                try? await outbound.close(.goingAway, reason: "Chat connection ended")
            }
        }
    }

    /// The API's conversations: the person's own, starting one, reading one, titling it, and
    /// leaving it.
    private func registerConversations(
        on conversations: RouterGroup<BasicWebSocketRequestContext>, dependencies: TurgaiRouteDependencies
    ) {
        // The person's conversations in Turgai's apps, the one something was last said in first.
        // A new conversation, in a space the person is in, with them its first:
        // answered by the bot asked for, or the space's main one.
        conversations.post { request, context in
            guard let owner = try await chatOwner(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            let input = try await body(TurgaiModels.CreateConversationRequest.self, of: request, context: context)
            guard let startedIn = TurgaiSpaces.SpaceID(input.spaceID) else { return noSuchSpace() }
            let bot: TurgaiAgents.BotID?
            if let written = input.botID {
                guard let id = TurgaiAgents.BotID(written.rawValue) else { return noSuchBot() }
                bot = id
            } else {
                bot = nil
            }
            let conversationID = TurgaiConversations.ConversationID(
                channel: turgaiChannel, externalAddress: .init(UUID().uuidString))
            let space = try await Space.identified(by: startedIn, on: dependencies.system)
            do {
                try await space.start(conversationID, with: bot, by: owner.person)
            } catch let refusal as SpaceRefusal {
                return spaceRefused(refusal)
            } catch let refusal as ConversationRefusal {
                return conversationRefused(refusal)
            }
            return try publicAPIResponse(
                TurgaiModels.Conversation(
                    id: .init(rawValue: conversationID.externalAddress.rawValue),
                    botID: try await space.answeringBot(of: conversationID).map { .init(rawValue: $0.id.role) },
                    spaceID: startedIn.api, people: 1),
                status: .created
            )
        }
    }

    /// One of a space's conversations, through the API, by the space and the id it was given: reading
    /// it, titling it, who's in it, adding someone, and leaving it.
    private func registerSpaceConversations(
        on conversations: RouterGroup<BasicWebSocketRequestContext>, dependencies: TurgaiRouteDependencies
    ) {
        /// The conversation `context` names, as `person` reads it.
        @Sendable func named(in context: BasicWebSocketRequestContext, readBy person: TurgaiPeople.UserID)
            async throws -> APIConversation?
        {
            try await apiConversation(
                context.parameters.get("id"), in: context.parameters.get("space"), readBy: person,
                dependencies: dependencies)
        }

        conversations.get(":id") { request, context in
            guard let owner = try await chatOwner(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            guard let conversation = try await named(in: context, readBy: owner.person) else {
                return conversationNotFound()
            }
            return try publicAPIResponse(conversation.info)
        }

        conversations.patch(":id") { request, context in
            guard let owner = try await chatOwner(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            guard let conversation = try await named(in: context, readBy: owner.person) else {
                return conversationNotFound()
            }
            let input = try await body(TurgaiModels.TitleConversationRequest.self, of: request, context: context)
            guard let title = ConversationTitle(input.title) else {
                return publicAPIErrorResponse(
                    status: .badRequest, code: "invalid_title",
                    message: "A conversation's title is some words, at most \(ConversationTitle.maximumLength) letters."
                )
            }
            try await conversation.reached(on: dependencies.system).title(
                conversation.domainID, title, by: owner.person)
            return Response(status: .noContent)
        }

        // Who's in it: its bot, and its people.
        conversations.get(":id/participants") { request, context in
            guard let owner = try await chatOwner(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            guard let conversation = try await named(in: context, readBy: owner.person) else {
                return conversationNotFound()
            }
            var participants: [ParticipantSummary] = []
            for participant in conversation.outline.participants {
                participants.append(try await conversation.names.summary(of: participant))
            }
            return try publicAPIResponse(
                participants.sorted { ($0.kind == .agent ? 0 : 1, $0.name) < ($1.kind == .agent ? 0 : 1, $1.name) })
        }

        // One of the agent's turns in it, step by step: the tools it called and what they gave back.
        conversations.get(":id/turns/:turn") { request, context in
            guard let owner = try await chatOwner(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            guard let conversation = try await named(in: context, readBy: owner.person) else {
                return conversationNotFound()
            }
            let space = try await conversation.reached(on: dependencies.system)
            let turns = try await space.turns(in: conversation.domainID, for: owner.person)
            guard let asked = context.parameters.get("turn").flatMap(UUID.init(uuidString:)),
                let turn = turns.first(where: { $0.id.rawValue == asked })
            else {
                return publicAPIErrorResponse(
                    status: .notFound, code: "turn_not_found", message: "The conversation has no such turn.")
            }
            return try publicAPIResponse(TurnRecord(turn))
        }

        // Someone added by one of its people: a person of its space, or one of its bots.
        conversations.post(":id/participants") { request, context in
            guard let owner = try await chatOwner(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            guard let conversation = try await named(in: context, readBy: owner.person) else {
                return conversationNotFound()
            }
            let input = try await body(ParticipantRef.self, of: request, context: context)
            guard let participant = Participant(input) else { return noSuchParticipant() }
            do {
                try await conversation.reached(on: dependencies.system).add(
                    participant, to: conversation.domainID, by: owner.person)
            } catch let refusal as ConversationRefusal {
                return conversationRefused(refusal)
            } catch let refusal as SpaceRefusal {
                return spaceRefused(refusal)
            }
            return Response(status: .noContent)
        }

        // The person leaving it: it's off their list, and they no longer read it.
        conversations.delete(":id/me") { request, context in
            guard let owner = try await chatOwner(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            guard let conversation = try await named(in: context, readBy: owner.person) else {
                return conversationNotFound()
            }
            try await conversation.reached(on: dependencies.system).leave(conversation.domainID, as: owner.person)
            return Response(status: .noContent)
        }
    }

    /// The signed-in person's other ways in: listing them, a code for one to enter, entering a
    /// code one got, and unlinking one.
    private func registerLinks(
        on links: RouterGroup<BasicWebSocketRequestContext>, dependencies: TurgaiRouteDependencies
    ) {
        let auth = dependencies.auth
        let linking = dependencies.linking

        links.get { request, _ in
            guard let person = try await signedInPerson(from: request, auth: auth) else { return signInRequired() }
            return try publicAPIResponse(try await linking.pairedWith(person).compactMap(LinkedPerson.init))
        }

        links.post("codes") { request, _ in
            guard let person = try await signedInPerson(from: request, auth: auth) else { return signInRequired() }
            let now = Date()
            let code = try await linking.code(for: person, now: now)
            return try publicAPIResponse(
                LinkCodeOffer(code: code.description, expiresAt: now.addingTimeInterval(PersonLinking.codeLifetime)),
                status: .created)
        }

        links.post { request, context in
            guard let person = try await signedInPerson(from: request, auth: auth) else { return signInRequired() }
            let input = try await body(EnterLinkCodeRequest.self, of: request, context: context)
            guard let code = LinkCode(input.code) else {
                return publicAPIErrorResponse(
                    status: .badRequest, code: "not_a_code", message: PersonLinkingError.codeDoesNotWork.description)
            }
            do {
                let other = try await linking.link(person, using: code)
                guard let linked = LinkedPerson(other) else { return Response(status: .noContent) }
                return try publicAPIResponse(linked, status: .created)
            } catch let error as PersonLinkingError {
                return publicAPIErrorResponse(
                    status: .conflict, code: "code_does_not_work", message: error.description)
            }
        }

        links.delete(":person") { request, context in
            guard let person = try await signedInPerson(from: request, auth: auth) else { return signInRequired() }
            guard let key = context.parameters.get("person"), let other = try? TurgaiPeople.UserID(key: key) else {
                return publicAPIErrorResponse(
                    status: .notFound, code: "not_linked", message: "No one like that is linked.")
            }
            try await linking.unlink(person, from: other)
            return Response(status: .noContent)
        }
    }

    /// The signed-in person's spaces: their list, making one, renaming it, leaving it, inviting
    /// someone, the invites that work, taking one back, and joining with one.
    /// Everything under `/spaces`: the spaces themselves, their bots, people and integrations here,
    /// and their conversations, messages and objects in parts of their own.
    private func registerSpaces(
        on spaces: RouterGroup<BasicWebSocketRequestContext>, dependencies: TurgaiRouteDependencies
    ) {
        registerSpaceConversations(on: spaces.group(":space/conversations"), dependencies: dependencies)
        registerMessages(on: spaces.group(":space/conversations/:id/messages"), dependencies: dependencies)
        registerSpaceObjects(on: spaces, dependencies: dependencies)
        let auth = dependencies.auth
        let system = dependencies.system

        /// What `request`'s person asks of spaces, refused when no one signed in, and said back as
        /// the API says it.
        @Sendable func answering(
            _ request: Request, _ answer: (TurgaiPeople.UserID) async throws -> Response
        ) async throws -> Response {
            guard let person = try await signedInPerson(from: request, auth: auth) else { return signInRequired() }
            do {
                return try await answer(person)
            } catch let refusal as SpaceRefusal {
                return spaceRefused(refusal)
            }
        }

        /// The space `id`, as `person`'s list shows it, the API's way: refused when they're not in it.
        @Sendable func summary(of space: Space, for person: TurgaiPeople.UserID) async throws -> SpaceSummary {
            guard let listing = try await space.listing(for: person) else { throw SpaceRefusal.notInIt }
            return SpaceSummary(listing)
        }

        spaces.post { request, context in
            try await answering(request) { person in
                let input = try await body(MakeSpaceRequest.self, of: request, context: context)
                guard let name = SpaceName(input.name) else { return nameRequired() }
                // Its first bot, its model checked where it runs; a key typed now is kept first, and
                // let go when the space isn't made.
                let made: (bot: TurgaiAgents.Bot, newKey: (reference: AgentCredentialReference, value: String)?)
                do {
                    made = try await AgentDraft(input.bot).bot(over: nil, credentials: dependencies.agentCredentials)
                } catch {
                    return publicAPIErrorResponse(
                        status: .badRequest, code: "invalid_bot", message: TurgaiWebSupport.profileErrorMessage(error))
                }
                if let newKey = made.newKey {
                    try await dependencies.agentCredentials.save(newKey.value, for: newKey.reference)
                }
                let id = TurgaiSpaces.SpaceID()
                let space = try await Space.identified(by: id, on: system)
                do {
                    // It starts with every built-in object there is.
                    try await space.make(
                        named: name, by: person, bot: made.bot)
                } catch {
                    if let newKey = made.newKey {
                        await TurgaiWebSupport.cleaningUp("a bot's model key", logging: dependencies.system.log) {
                            try await dependencies.agentCredentials.remove(newKey.reference)
                        }
                    }
                    throw error
                }
                return try publicAPIResponse(try await summary(of: space, for: person), status: .created)
            }
        }

        spaces.patch(":space") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context) else { return noSuchSpace() }
                let input = try await body(RenameSpaceRequest.self, of: request, context: context)
                guard let name = SpaceName(input.name) else { return nameRequired() }
                let space = try await Space.identified(by: id, on: system)
                try await space.rename(to: name, by: person)
                return try publicAPIResponse(try await summary(of: space, for: person))
            }
        }

        spaces.delete(":space/me") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context) else { return noSuchSpace() }
                try await Space.identified(by: id, on: system).leave(person)
                return Response(status: .noContent)
            }
        }

        spaces.post(":space/invites") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context) else { return noSuchSpace() }
                let input = try await body(MakeInviteRequest.self, of: request, context: context)
                let lifetime: SpaceInviteLifetime
                switch input.validForDays {
                case nil: lifetime = .untilUsed
                case let days? where days >= 1:
                    lifetime = .until(Date().addingTimeInterval(TimeInterval(days) * 86_400))
                case _?:
                    return publicAPIErrorResponse(
                        status: .badRequest, code: "invalid_days", message: "An invite works for a day or more.")
                }
                // The token its link carries: only this answer ever holds it, and the space its hash.
                let token = SpaceInviteToken.new()
                let invite = SpaceInvite(hash: token.hash, by: person, lifetime: lifetime)
                try await Space.identified(by: id, on: system).invite(invite)
                return try publicAPIResponse(
                    SpaceInviteOffer(
                        id: invite.id.rawValue.uuidString, token: token.rawValue,
                        link: SpaceInviteLink(spaceID: id.api, token: token.rawValue).description,
                        expiresAt: invite.expiresAt),
                    status: .created)
            }
        }

        let credentials = dependencies.agentCredentials

        /// The bot `configuration` describes, `saved` changed or a new one, its model checked where
        /// it runs, saved by `save`: a key typed now is kept first, and let go when it isn't saved;
        /// the key it replaces is let go once it is. Why it's refused, when it is.
        @Sendable func saving(
            _ configuration: BotConfiguration, over saved: TurgaiAgents.Bot?,
            _ save: (TurgaiAgents.Bot) async throws -> Void
        ) async throws -> Response? {
            let made: (bot: TurgaiAgents.Bot, newKey: (reference: AgentCredentialReference, value: String)?)
            do {
                made = try await AgentDraft(configuration).bot(over: saved, credentials: credentials)
            } catch {
                return publicAPIErrorResponse(
                    status: .badRequest, code: "invalid_bot", message: TurgaiWebSupport.profileErrorMessage(error))
            }
            if let newKey = made.newKey { try await credentials.save(newKey.value, for: newKey.reference) }
            do {
                try await save(made.bot)
            } catch {
                if let newKey = made.newKey {
                    await TurgaiWebSupport.cleaningUp("a bot's model key", logging: dependencies.system.log) {
                        try await credentials.remove(newKey.reference)
                    }
                }
                throw error
            }
            if let old = saved?.model.location.credentialReference, old != made.bot.model.location.credentialReference {
                await TurgaiWebSupport.cleaningUp("a bot's model key", logging: dependencies.system.log) {
                    try await credentials.remove(old)
                }
            }
            return nil
        }

        /// The bot `context` names, of the space it names, as `person`, who may use its bots, sees it.
        @Sendable func named(in context: BasicWebSocketRequestContext, for person: TurgaiPeople.UserID)
            async throws -> (Space, TurgaiAgents.Bot)?
        {
            guard let id = spaceID(in: context),
                let bot = context.parameters.get("bot").flatMap({ TurgaiAgents.BotID($0) })
            else { return nil }
            let space = try await Space.identified(by: id, on: system)
            guard let found = try await space.bots(for: person).first(where: { $0.id == bot }) else { return nil }
            return (space, found)
        }

        // Its bots, the main first, as the person, who may use them, sees them: each with its
        // configuration, but its key.
        spaces.get(":space/bots") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context) else { return noSuchSpace() }
                let bots = try await Space.identified(by: id, on: system).bots(for: person)
                return try publicAPIResponse(bots.enumerated().map { SpaceBot($1, isMain: $0 == 0) })
            }
        }

        // A bot added, as the person, who may configure its bots, adds it.
        spaces.post(":space/bots") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context) else { return noSuchSpace() }
                let input = try await body(BotConfiguration.self, of: request, context: context)
                let space = try await Space.identified(by: id, on: system)
                let added = Added()
                if let refused = try await saving(
                    input, over: nil,
                    { bot in
                        try await space.addBot(bot, by: person)
                        await added.keep(bot)
                    })
                {
                    return refused
                }
                guard let bot = await added.bot else { return noSuchBot() }
                return try publicAPIResponse(SpaceBot(bot, isMain: false), status: .created)
            }
        }

        // A bot as it's configured from now on, as the person, who may configure its bots, changes
        // it: its saved key kept when none is typed.
        spaces.patch(":space/bots/:bot") { request, context in
            try await answering(request) { person in
                guard let (space, saved) = try await named(in: context, for: person) else { return noSuchBot() }
                let input = try await body(BotConfiguration.self, of: request, context: context)
                let changed = Added()
                if let refused = try await saving(
                    input, over: saved,
                    { bot in
                        try await space.changeBot(bot, by: person)
                        await changed.keep(bot)
                    })
                {
                    return refused
                }
                guard let bot = await changed.bot else { return noSuchBot() }
                return try publicAPIResponse(SpaceBot(bot, isMain: try await space.mainBot().id == bot.id))
            }
        }

        // A bot removed, as the person, who may configure its bots, asks: it's in none of its
        // conversations any more, and its key is let go.
        spaces.delete(":space/bots/:bot") { request, context in
            try await answering(request) { person in
                guard let (space, saved) = try await named(in: context, for: person) else { return noSuchBot() }
                try await space.removeBot(saved.id, by: person)
                if let key = saved.model.location.credentialReference {
                    await TurgaiWebSupport.cleaningUp("a bot's model key", logging: dependencies.system.log) {
                        try await credentials.remove(key)
                    }
                }
                return Response(status: .noContent)
            }
        }

        // A bot its space's main one from now on: it answers where no other is asked for.
        spaces.put(":space/bots/:bot/main") { request, context in
            try await answering(request) { person in
                guard let (space, saved) = try await named(in: context, for: person) else { return noSuchBot() }
                try await space.chooseMain(saved.id, by: person)
                return Response(status: .noContent)
            }
        }

        let channelSecrets = dependencies.channelSecrets

        /// The integration `context` names, of the space it names, as `person`, who may configure
        /// them, sees it.
        @Sendable func integration(in context: BasicWebSocketRequestContext, for person: TurgaiPeople.UserID)
            async throws -> (TurgaiSpaces.SpaceID, Integration)?
        {
            guard let id = spaceID(in: context),
                let integration = context.parameters.get("integration").flatMap(IntegrationID.init)
            else { return nil }
            let space = try await Space.identified(by: id, on: system)
            guard let found = try await space.integrations(for: person).first(where: { $0.id == integration }) else {
                return nil
            }
            return (id, found)
        }

        /// `integration` with `token` typed now, checked with its platform first: `save` saves it,
        /// and when that fails, the token saved before is put back.
        @Sendable func saving(
            _ integration: Integration, token typed: String?, _ save: () async throws -> Void
        ) async throws -> Response? {
            let id = integration.id.rawValue
            let token = typed?.trimmed().isEmpty == false ? typed?.trimmed() : nil
            if let token {
                do {
                    switch integration.platform {
                    case .telegram: try await TelegramAPIClient.live(token: token).validateToken()
                    }
                } catch {
                    return publicAPIErrorResponse(
                        status: .badRequest, code: "token_refused", message: "The platform refused this token.")
                }
            }
            let previous = token == nil ? nil : try await channelSecrets.token(for: id)
            do {
                if let token { try await channelSecrets.setToken(for: id, token: token) }
                try await save()
            } catch {
                if token != nil {
                    if let previous {
                        await TurgaiWebSupport.cleaningUp("an integration's token", logging: dependencies.system.log) {
                            try await channelSecrets.setToken(for: id, token: previous)
                        }
                    } else {
                        await TurgaiWebSupport.cleaningUp("an integration's token", logging: dependencies.system.log) {
                            try await channelSecrets.remove(for: id)
                        }
                    }
                }
                throw error
            }
            return nil
        }

        /// What `settings` set up, over `saved` when it changes one: none when its label isn't one.
        @Sendable func integration(_ settings: IntegrationSettings, over saved: Integration?) -> Integration? {
            guard let label = IntegrationLabel(settings.label) else { return nil }
            let platform: TurgaiSpaces.IntegrationPlatform =
                switch settings.platform {
                case .telegram(let chatIDs): .telegram(TelegramAccess(chatIDs: chatIDs))
                }
            return Integration(
                id: saved?.id ?? IntegrationID(), label: label, enabled: settings.enabled, platform: platform)
        }

        // Its integrations, as the person, who may configure them, sees them.
        spaces.get(":space/integrations") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context) else { return noSuchSpace() }
                var listed: [SpaceIntegration] = []
                let space = try await Space.identified(by: id, on: system)
                let scope = try await space.scope(of: person)
                for integration in try await space.integrations(for: person) {
                    let status = try await CallChain.$current.withValue(.start(scope, in: nil)) {
                        try await IntegrationRun.of(integration.id, in: id, on: system).status
                    }
                    listed.append(
                        SpaceIntegration(
                            integration, status: status,
                            hasToken: try await channelSecrets.hasToken(for: integration.id.rawValue)))
                }
                return try publicAPIResponse(listed)
            }
        }

        // An integration added: it runs once it's enabled, with its token.
        spaces.post(":space/integrations") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context) else { return noSuchSpace() }
                let input = try await body(IntegrationSettings.self, of: request, context: context)
                guard let added = integration(input, over: nil) else { return invalidLabel() }
                if let refused = try await saving(
                    added, token: input.token,
                    {
                        try await Space.identified(by: id, on: system).addIntegration(added, by: person)
                    })
                {
                    return refused
                }
                return Response(status: .created)
            }
        }

        // An integration as the settings say from now on, its saved token kept when none is typed: it
        // runs again as it is now.
        spaces.patch(":space/integrations/:integration") { request, context in
            try await answering(request) { person in
                guard let (space, saved) = try await integration(in: context, for: person) else {
                    return noSuchIntegration()
                }
                let input = try await body(IntegrationSettings.self, of: request, context: context)
                guard let changed = integration(input, over: saved) else { return invalidLabel() }
                if let refused = try await saving(
                    changed, token: input.token,
                    {
                        try await Space.identified(by: space, on: system).changeIntegration(changed, by: person)
                    })
                {
                    return refused
                }
                return Response(status: .noContent)
            }
        }

        // An integration removed: it stops, and its token is let go.
        spaces.delete(":space/integrations/:integration") { request, context in
            try await answering(request) { person in
                guard let (space, saved) = try await integration(in: context, for: person) else {
                    return noSuchIntegration()
                }
                try await Space.identified(by: space, on: system).removeIntegration(saved.id, by: person)
                await TurgaiWebSupport.cleaningUp("an integration's token", logging: dependencies.system.log) {
                    try await channelSecrets.remove(for: saved.id.rawValue)
                }
                return Response(status: .noContent)
            }
        }

        spaces.get(":space/people") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context) else { return noSuchSpace() }
                let names = ParticipantNames(auth: auth, in: id, on: system)
                var people: [SpacePerson] = []
                for (person, groups) in try await Space.identified(by: id, on: system).people(for: person) {
                    people.append(
                        SpacePerson(
                            id: person.key, name: try await names.name(of: .person(Person(person))),
                            groups: groups.map(\.rawValue).sorted()))
                }
                return try publicAPIResponse(people.sorted { $0.name < $1.name })
            }
        }

        spaces.get(":space/invites") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context) else { return noSuchSpace() }
                return try publicAPIResponse(
                    try await Space.identified(by: id, on: system).openInvites(for: person).map {
                        SpaceInviteListing(id: $0.id.rawValue.uuidString, expiresAt: $0.expiresAt)
                    })
            }
        }

        spaces.delete(":space/invites/:invite") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context),
                    let invite = context.parameters.get("invite").flatMap(UUID.init(uuidString:))
                else { return noSuchSpace() }
                try await Space.identified(by: id, on: system).takeBack(SpaceInviteID(rawValue: invite), by: person)
                return Response(status: .noContent)
            }
        }

        spaces.post(":space/join") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context) else { return noSuchSpace() }
                let input = try await body(JoinSpaceRequest.self, of: request, context: context)
                let space = try await Space.identified(by: id, on: system)
                try await space.join(with: SpaceInviteToken(input.token).hash, as: person)
                return try publicAPIResponse(try await summary(of: space, for: person))
            }
        }
    }

    /// A space's objects, as its people may read them: those made in it and its installed built-in
    /// ones, listed, and shared with everyone in it. Part of ``registerSpaces(on:dependencies:)``.
    private func registerSpaceObjects(
        on spaces: RouterGroup<BasicWebSocketRequestContext>, dependencies: TurgaiRouteDependencies
    ) {
        let auth = dependencies.auth
        let system = dependencies.system

        /// What `request`'s person asks of a space's objects, refused when no one signed in, and
        /// said back as the API says it.
        @Sendable func answering(
            _ request: Request, _ answer: (TurgaiPeople.UserID) async throws -> Response
        ) async throws -> Response {
            guard let person = try await signedInPerson(from: request, auth: auth) else { return signInRequired() }
            do {
                return try await answer(person)
            } catch let refusal as SpaceRefusal {
                return spaceRefused(refusal)
            }
        }

        // One of its objects' card, by its handle as listed: what it is, its YAML and its Swift. Only
        // for one the person may read.
        spaces.get(":space/objects/:object/card") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context) else { return noSuchSpace() }
                guard let handle = context.parameters.get("object") else { return noSuchObject() }
                let space = try await Space.identified(by: id, on: system)
                let scope = try await space.scope(of: person)
                // Asked on the person's behalf, as the list is: one they may not read isn't found.
                let card = try await CallChain.$current.withValue(.start(scope, in: nil)) { () async throws -> Card? in
                    // A made object's card is its own: read from it, by its id.
                    if let made = try await DynamicObjects.of(reachedBy: try await id.reference(on: system), on: system)
                        .existing(ObjectIdentity(rawValue: handle))
                    {
                        return try await made.card
                    }
                    // A built-in object's, or a bot's: what it says it is and holds.
                    return try await ObjectSession(in: id, actorSystem: system).card(named: handle)
                }
                guard case .markdown(let markdown)? = card else { return noSuchObject() }
                return try publicAPIResponse(ObjectCard(markdown: markdown))
            }
        }

        // One of its objects shared with everyone in it, or that taken back: only one who may change
        // it does.
        spaces.post(":space/objects/:object/share") { request, context in
            try await answering(request) { person in
                guard let id = spaceID(in: context), let object = context.parameters.get("object") else {
                    return noSuchSpace()
                }
                let sharing = try await body(ObjectSharingRequest.self, of: request, context: context)
                let level: AccessLevel? =
                    switch sharing.everyone {
                    case .read: .read
                    case .write: .write
                    case .none: nil
                    }
                let space = try await Space.identified(by: id, on: system)
                let scope = try await space.scope(of: person)
                // The object, by its id: its space is asked as it's called.
                let made = try await DynamicObject.identified(
                    by: ObjectIdentity(rawValue: object), reachedBy: try await id.reference(on: system), on: system)
                do {
                    try await CallChain.$current.withValue(.start(scope, in: nil)) {
                        try await made.share(with: .everyone, level)
                    }
                } catch is NotAllowed {
                    return Response(status: .forbidden)
                }
                return Response(status: .noContent)
            }
        }
    }

    /// A conversation's messages, through the API: reading them, and sending one.
    private func registerMessages(
        on messages: RouterGroup<BasicWebSocketRequestContext>, dependencies: TurgaiRouteDependencies
    ) {
        messages.get { request, context in
            guard let owner = try await chatOwner(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            guard
                let conversation = try await apiConversation(
                    context.parameters.get("id"), in: context.parameters.get("space"), readBy: owner.person,
                    dependencies: dependencies)
            else { return conversationNotFound() }
            let history = try await conversation.reached(on: dependencies.system).history(
                of: conversation.domainID, for: owner.person)
            return try publicAPIResponse(try await publicAPIMessages(history, names: conversation.names))
        }

        messages.post { request, context in
            guard let owner = try await chatOwner(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            guard
                let conversation = try await apiConversation(
                    context.parameters.get("id"), in: context.parameters.get("space"), readBy: owner.person,
                    dependencies: dependencies)
            else { return conversationNotFound() }
            let input = try await body(TurgaiModels.SendMessageRequest.self, of: request, context: context)
            let text = input.text.trimmed()
            guard !text.isEmpty else {
                return publicAPIErrorResponse(
                    status: .badRequest,
                    code: "empty_message",
                    message: "A message must contain text."
                )
            }
            let addressed = input.to.compactMap(Participant.init)
            guard addressed.count == input.to.count else { return noSuchParticipant() }
            let to = Set(addressed)
            do {
                let event = try await send(
                    input: input,
                    text: text,
                    conversation: conversation,
                    as: owner.person,
                    to: to,
                    dependencies: dependencies,
                    names: conversation.names
                )
                var response = try publicAPIResponse(event)
                if case .guest(_, let token) = owner { response.setCookie(TurgaiWebSupport.guestCookie(token)) }
                return response
            } catch {
                return publicAPIErrorResponse(
                    status: .conflict,
                    code: "message_rejected",
                    message: "The message could not be accepted."
                )
            }
        }
    }
}

private struct APIConversation: Sendable {
    /// The space it's one of, which it's reached through.
    let space: TurgaiSpaces.SpaceID
    let domainID: TurgaiConversations.ConversationID
    /// Who's in it.
    let outline: ConversationOutline
    /// The bot that answers in it, as its space has it now: none once it's left.
    let bot: TurgaiAgents.Bot?
    /// What its participants are called.
    let names: ParticipantNames

    /// What the API calls it: the id it was given as it started.
    var publicID: TurgaiModels.ConversationID { .init(rawValue: domainID.externalAddress.rawValue) }

    var info: TurgaiModels.Conversation {
        .init(
            id: publicID, botID: bot.map { .init(rawValue: $0.id.role) }, spaceID: space.api,
            people: outline.participants.count { if case .person = $0 { true } else { false } })
    }

    /// Its space, which it's reached through.
    func reached(on system: ClusterSystem) async throws -> Space {
        try await Space.identified(by: space, on: system)
    }
}

/// The conversation the API calls `id` in the space it calls `space`, as `person` reads it: none
/// when there's no such conversation, or they're not one of its people, which the API doesn't tell
/// apart.
private func apiConversation(
    _ id: String?, in space: String?, readBy person: TurgaiPeople.UserID, dependencies: TurgaiRouteDependencies
) async throws -> APIConversation? {
    guard let id, let minted = UUID(uuidString: id),
        let spaceID = space.flatMap({ TurgaiSpaces.SpaceID(TurgaiModels.SpaceID(rawValue: $0)) })
    else { return nil }
    let domainID = TurgaiConversations.ConversationID(channel: turgaiChannel, externalAddress: .init(minted.uuidString))
    let reached = try await Space.identified(by: spaceID, on: dependencies.system)
    let outline: ConversationOutline
    do {
        outline = try await reached.reading(domainID, by: person)
    } catch is ConversationRefusal {
        return nil
    } catch is SpaceRefusal {
        return nil
    }
    return APIConversation(
        space: spaceID, domainID: domainID, outline: outline, bot: try await reached.answeringBot(of: domainID),
        names: ParticipantNames(auth: dependencies.auth, in: spaceID, on: dependencies.system))
}

/// The conversation an app's connection has open, if it has one.
/// The topics a connection has joined, each followed once however often it's joined, and left
/// once every join of it is: each followed through the person, whose connection it is, and shown
/// to the socket as it changes.
private actor JoinedTopics {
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
    /// The conversation it shows, followed through the person, and how what happens in it is shown.
    private var shown: (conversation: ConversationAddress, telling: @Sendable (OutboundEvent) async throws -> Void)?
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
    func join(_ topic: TurgaiModels.LiveTopic, by follow: () async throws -> Followed) async throws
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

    /// `conversation` the one it shows from now on, followed through the person: each event in it
    /// shown by `telling`, from what it's doing now on. One it showed before isn't followed any more.
    func show(
        _ conversation: APIConversation, telling: @escaping @Sendable (OutboundEvent) async throws -> Void
    ) async throws {
        guard let connection else { return }
        if let before = shown?.conversation { try await stopShowing(before, from: connection) }
        let address = conversation.domainID.address(in: conversation.space.address)
        // The conversation, as its space gives it to one of its people; they join it themselves.
        let room = try await Space.identified(by: conversation.space, on: system)
            .conversation(conversation.domainID, for: person)
        rooms[address] = room
        shown = (address, telling)
        _ = try await user.follow(.conversation(address), from: connection)
        try await user.send(.join, to: room)
    }

    /// The person saying `message` in the conversation it shows: none when it shows none.
    func say(_ message: ConversationMessage) async throws {
        guard let address = shown?.conversation, let room = rooms[address] else { return }
        try await user.send(message, to: room)
    }

    /// `conversation` no longer shown: the person stops following it, when no other connection of
    /// theirs does.
    private func stopShowing(_ conversation: ConversationAddress, from connection: UserConnection) async throws {
        shown = nil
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
    }

    /// `change`, which the person told this socket's connection, shown by each topic joined that
    /// follows it. One that can't be shown is skipped; one that can't be written ends the socket's
    /// following, as the person finds it can't be told.
    func tell(_ change: UserChange) async throws {
        // What happens in the conversation it shows, while it's that one.
        if case .conversation(let conversation, let event) = change {
            if let shown, shown.conversation == conversation { try await shown.telling(event) }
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
        }
    }
}

/// `following` followed for `person`, on the connection `writer` writes to: each change told as it
/// comes, until it's left. What it is now, its join's answer tells.
private func follow(
    _ following: Following, for person: TurgaiPeople.UserID, writer: PublicChatSocketWriter,
    shown: ShownConversation, dependencies: TurgaiRouteDependencies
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
                    await shown.conversation?.domainID != listing.id
                else { return nil }
                return .conversationSaid(conversation: .init(listing))
            case .retitled(let address):
                return try await turgaiListing(of: address, for: person, on: system).map {
                    .conversationTitled(conversation: .init($0))
                }
            case .leftConversation(let address):
                let id = try TurgaiConversations.ConversationID(address)
                guard id.channel == turgaiChannel, await shown.conversation?.domainID != id else { return nil }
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
private func answer(
    _ ask: TurgaiModels.LiveAsk, for person: TurgaiPeople.UserID, topics: JoinedTopics,
    writer: PublicChatSocketWriter, shown: ShownConversation, dependencies: TurgaiRouteDependencies
) async -> TurgaiModels.LiveReply {
    let system = dependencies.system
    do {
        switch ask {
        case .join(let topic):
            guard let following = Following(topic) else { return .failed(notASpace) }
            let started = ContinuousClock.now
            let now = try await topics.join(topic) {
                try await follow(following, for: person, writer: writer, shown: shown, dependencies: dependencies)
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
private func memory(of person: TurgaiPeople.UserID, on system: ClusterSystem) async throws -> MemorySummary {
    let user = try await User.identified(by: person, on: system)
    return MemorySummary(try await user.remembered(), remembering: try await user.currentRemembering())
}

/// What a push names no space by.
private let notASpace = TurgaiModels.ChatError(code: "not_a_space", message: "There's no such space.")

/// What a push names no chat by.
private let notAChat = TurgaiModels.ChatError(code: "not_a_chat", message: "There's no such chat.")

extension InChatCommand.TaskChange {
    /// `change`, as the app asks for it.
    fileprivate init(_ change: ScheduleChange) {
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

private actor ShownConversation {
    private(set) var conversation: APIConversation?

    func show(_ conversation: APIConversation) {
        self.conversation = conversation
    }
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
private func say(
    _ request: TurgaiModels.SendMessageRequest, in conversation: APIConversation, as person: TurgaiPeople.UserID,
    through topics: JoinedTopics, on system: ClusterSystem, writer: PublicChatSocketWriter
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
                    context: request.context.facts.map(MessageFact.init))))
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

/// What a conversation refused, as the API says it: one the person isn't in is one that isn't
/// there.
private func conversationRefused(_ refusal: ConversationRefusal) -> Response {
    switch refusal {
    case .notStarted, .notInIt: conversationNotFound()
    case .guestsStayOut:
        publicAPIErrorResponse(status: .forbidden, code: "guests_stay_out", message: refusal.description)
    case .alreadyStarted:
        publicAPIErrorResponse(status: .conflict, code: "already_started", message: refusal.description)
    case .oneBotForNow:
        publicAPIErrorResponse(status: .conflict, code: "one_bot_for_now", message: refusal.description)
    case .addresseeNotInIt:
        publicAPIErrorResponse(status: .badRequest, code: "addressee_not_in_it", message: refusal.description)
    case .deleted: conversationNotFound()
    case .othersAreInIt:
        publicAPIErrorResponse(status: .forbidden, code: "others_are_in_it", message: refusal.description)
    case .spaceArchived:
        publicAPIErrorResponse(status: .conflict, code: "space_archived", message: refusal.description)
    }
}

/// The answer for a participant the API can't name.
private func noSuchIntegration() -> Response {
    publicAPIErrorResponse(
        status: .notFound, code: "integration_not_found", message: "The space has no such integration.")
}

private func invalidLabel() -> Response {
    publicAPIErrorResponse(
        status: .badRequest, code: "invalid_label",
        message: "A connection's label is some words, at most \(IntegrationLabel.maximumLength) letters.")
}

private func noSuchBot() -> Response {
    publicAPIErrorResponse(status: .notFound, code: "bot_not_found", message: "The space has no such bot.")
}

private func noSuchParticipant() -> Response {
    publicAPIErrorResponse(status: .badRequest, code: "invalid_participant", message: "No person or bot has that id.")
}

extension Participant {
    /// The participant `reference` names: none when it names no person.
    fileprivate init?(_ reference: ParticipantRef) {
        switch reference.kind {
        case .person:
            guard let person = try? TurgaiPeople.UserID(key: reference.id) else { return nil }
            self = .person(Person(person))
        case .agent:
            guard let bot = TurgaiAgents.BotID(role: reference.id) else { return nil }
            self = .bot(TurgaiConversations.BotID(bot))
        // An object posts in a conversation; nothing is said to it there.
        case .object:
            return nil
        }
    }
}

extension ParticipantRef {
    /// `participant` as the API refers to them.
    fileprivate init(_ participant: Participant) {
        switch participant {
        case .person(let person): self.init(kind: .person, id: person.id)
        case .bot(let bot): self.init(kind: .agent, id: bot.rawValue)
        }
    }
}

/// What participants are called, as the API shows them, each looked up once: an account by its
/// username, a bot by its name in `space`, a Telegram person and a guest by what they are.
private actor ParticipantNames {
    private let auth: TurgaiAuth
    /// The space whose bots are named, and the cluster it's reached on: none where no bot is.
    private let space: (id: TurgaiSpaces.SpaceID, system: ClusterSystem)?
    private var known: [Participant: String] = [:]

    init(auth: TurgaiAuth, in space: TurgaiSpaces.SpaceID, on system: ClusterSystem) {
        self.auth = auth
        self.space = (space, system)
    }

    /// Names for where no bot is: people only.
    init(auth: TurgaiAuth, in _: Never?) {
        self.auth = auth
        self.space = nil
    }

    /// `participant` as the API names them.
    func summary(of participant: Participant) async throws -> ParticipantSummary {
        ParticipantSummary(participant, name: try await name(of: participant))
    }

    func name(of participant: Participant) async throws -> String {
        if let name = known[participant] { return name }
        let name =
            switch participant {
            case .person(let person):
                switch try TurgaiPeople.UserID(person) {
                case .account(let id): try await auth.accounts().first { $0.id == id }?.username ?? "Someone"
                case .telegram(let id): "Telegram user \(id)"
                case .guest: "Guest"
                }
            case .bot(let role):
                if let space, let bot = TurgaiAgents.BotID(role: role.rawValue) {
                    try await Space.identified(by: space.id, on: space.system).bot(bot)?.name.rawValue ?? "Bot"
                } else {
                    "Bot"
                }
            }
        known[participant] = name
        return name
    }
}

extension TurgaiModels.Message {
    /// It as `viewer` is shown it in the web chat: with its author only when that's someone else,
    /// a person.
    fileprivate func shown(to viewer: TurgaiPeople.UserID) -> Self {
        guard let author, author.kind == .person, author.id != viewer.key else {
            return Self(id: id, role: role, text: text, at: at)
        }
        return self
    }
}

extension ParticipantSummary {
    /// The object `poster` names, as the API names it: by its name in the space.
    fileprivate init(_ poster: ObjectPoster) {
        self.init(kind: .object, id: poster.object.description, name: poster.name)
    }

    /// `participant` as the API names them, called `name`.
    fileprivate init(_ participant: Participant, name: String) {
        switch participant {
        case .person(let person): self.init(kind: .person, id: person.id, name: name)
        case .bot(let bot): self.init(kind: .agent, id: bot.rawValue, name: name)
        }
    }
}

/// The answer for a conversation the person can't read, or that isn't there.
private func conversationNotFound() -> Response {
    publicAPIErrorResponse(
        status: .notFound, code: "conversation_not_found", message: "The conversation does not exist.")
}

/// The person a request is from: its signed-in account's.
private func signedInPerson(from request: Request, auth: TurgaiAuth) async throws -> TurgaiPeople.UserID? {
    try await TurgaiWebSupport.authenticatedAccount(from: request, auth: auth).map { .account($0.id) }
}

/// The space a path names.
private func spaceID(in context: BasicWebSocketRequestContext) -> TurgaiSpaces.SpaceID? {
    context.parameters.get("space").flatMap { TurgaiSpaces.SpaceID(TurgaiModels.SpaceID(rawValue: $0)) }
}

private func noSuchObject() -> Response {
    publicAPIErrorResponse(status: .notFound, code: "no_such_object", message: "No object like that here.")
}

private func noSuchSpace() -> Response {
    publicAPIErrorResponse(status: .notFound, code: "no_such_space", message: "No space like that.")
}

private func nameRequired() -> Response {
    publicAPIErrorResponse(
        status: .badRequest, code: "invalid_name",
        message: "A space's name is some words, at most \(SpaceName.maximumLength) letters.")
}

/// What a space refused, as the API says it.
private func spaceRefused(_ refusal: SpaceRefusal) -> Response {
    let (status, code): (HTTPResponse.Status, String) =
        switch refusal {
        case .alreadyMade: (.conflict, "already_made")
        case .guestsStayOut: (.forbidden, "guests_stay_out")
        case .notMadeYet: (.notFound, "not_made_yet")
        case .notAllowed: (.forbidden, "not_allowed")
        case .noSuchGroup: (.notFound, "no_such_group")
        case .groupExists: (.conflict, "group_exists")
        case .membersGroupStays: (.conflict, "members_group_stays")
        case .guestsGroupStays: (.conflict, "guests_group_stays")
        case .someoneIsOnlyIn: (.conflict, "someone_is_only_in_it")
        case .anAdmin: (.conflict, "an_admin")
        case .notInIt: (.notFound, "not_in_it")
        case .lastAdmin: (.conflict, "last_admin")
        case .inviteDoesNotWork: (.conflict, "invite_does_not_work")
        case .noSuchBot: (.notFound, "bot_not_found")
        case .botExists: (.conflict, "bot_exists")
        case .mainBotStays: (.conflict, "main_bot_stays")
        case .noSuchIntegration: (.notFound, "integration_not_found")
        case .integrationExists: (.conflict, "connection_exists")
        case .archived: (.conflict, "archived")
        }
    return publicAPIErrorResponse(status: status, code: code, message: refusal.description)
}

extension TurgaiSpaces.SpaceID {
    /// The space the API's `id` names: none when it names none.
    fileprivate init?(_ id: TurgaiModels.SpaceID) {
        guard let uuid = UUID(uuidString: id.rawValue) else { return nil }
        self.init(rawValue: uuid)
    }

    /// What the API calls it.
    fileprivate var api: TurgaiModels.SpaceID { TurgaiModels.SpaceID(rawValue: rawValue.uuidString) }
}

extension SpaceSummary {
    /// `listing`, as the API gives it.
    fileprivate init(_ listing: SpaceListing) {
        self.init(
            id: listing.id.api, name: listing.name.rawValue,
            permissions: SpacePermissions(listing.permissions),
            status: listing.status == .archived ? .archived : .active)
    }
}

extension SpaceIntegration {
    /// `integration` with its run's `status`, as the API gives it: its token only as whether it has
    /// one.
    fileprivate init(_ integration: Integration, status: IntegrationStatus, hasToken: Bool) {
        let platform: TurgaiModels.IntegrationPlatform =
            switch integration.platform {
            case .telegram(let access): .telegram(chatIDs: access.chatIDs)
            }
        self.init(
            id: integration.id.description, label: integration.label.rawValue, enabled: integration.enabled,
            platform: platform, hasToken: hasToken, running: status.running, stopped: status.stopped?.description)
    }
}

/// The bot a save made, once it's saved.
private actor Added {
    private(set) var bot: TurgaiAgents.Bot?

    func keep(_ bot: TurgaiAgents.Bot) {
        self.bot = bot
    }
}

extension SpaceBot {
    /// `bot`, its space's main one or not, as the API gives it: its key only as whether it has one.
    fileprivate init(_ bot: TurgaiAgents.Bot, isMain: Bool) {
        let configuration = bot.model.location
        let address: String?
        let window: Int?
        if case .server(let server) = configuration {
            address = server.address.description
            window = if case .chosen(let chosen) = server.context { chosen.tokens } else { nil }
        } else {
            (address, window) = (nil, nil)
        }
        self.init(
            id: .init(rawValue: bot.id.role), name: bot.name.rawValue, instructions: bot.instructions,
            provider: ModelProvider(rawValue: configuration.provider.name) ?? .ollama, address: address,
            hasKey: configuration.credentialReference != nil, model: bot.model.name.rawValue, contextWindow: window,
            isMain: isMain)
    }
}

extension SpacePermissions {
    /// `permissions`, as the API gives them.
    fileprivate init(_ permissions: Permissions) {
        self.init(
            people: permissions.people.map { $0 == .manage ? .manage : .see },
            bots: permissions.bots.map { $0 == .configure ? .configure : .use },
            requests: permissions.requests.map { $0 == .runAny ? .runAny : .answer },
            tasks: permissions.tasks.map { $0 == .manage ? .manage : .see },
            integrations: permissions.integrations, deleteConversations: permissions.deleteConversations,
            configureSpace: permissions.configureSpace)
    }
}

extension MemorySummary {
    /// What's `remembered`, a line for each relation, and whether its person is remembered, as the
    /// API gives them.
    fileprivate init(_ remembered: Remembered, remembering: TurgaiMemory.Remembering) {
        self.init(
            nodes: remembered.lines.map { Node(name: $0.relation.words, said: $0.said, children: []) },
            remembering: Remembering(remembering))
    }
}

extension MemorySummary.Remembering {
    /// `remembering`, as the API gives it.
    fileprivate init(_ remembering: TurgaiMemory.Remembering) {
        switch remembering {
        case .on: self = .on
        case .off: self = .off
        }
    }
}

extension TurgaiModels.Preferences {
    /// `preferences`, as the API gives them.
    fileprivate init(_ preferences: TurgaiPeople.Preferences) throws(SpaceIDError) {
        let speakingOver: TurgaiModels.SpeakingOver? = preferences.speakingOver.map {
            switch $0 {
            case .interrupts: .interrupts
            case .waits: .waits
            }
        }
        guard let order = preferences.pageOrder else {
            self.init(speakingOver: speakingOver)
            return
        }
        var pageOrder: [TurgaiModels.SpaceID: [MadeObjectID]] = [:]
        for (space, pages) in order {
            pageOrder[try TurgaiSpaces.SpaceID(space).api] = pages.map { MadeObjectID(rawValue: $0.rawValue) }
        }
        self.init(pageOrder: pageOrder, speakingOver: speakingOver)
    }
}

extension TurgaiPeople.Preferences {
    /// What the API's `preferences` set: none when they name a space that isn't one.
    fileprivate init?(_ preferences: TurgaiModels.Preferences) {
        let speakingOver: TurgaiPeople.SpeakingOver? = preferences.speakingOver.map {
            switch $0 {
            case .interrupts: .interrupts
            case .waits: .waits
            }
        }
        guard let order = preferences.pageOrder else {
            self.init(speakingOver: speakingOver)
            return
        }
        var pageOrder: [SpaceAddress: [PreferredPage]] = [:]
        for (space, pages) in order {
            guard let id = TurgaiSpaces.SpaceID(space) else { return nil }
            pageOrder[id.address] = pages.map { PreferredPage(rawValue: $0.rawValue) }
        }
        self.init(pageOrder: pageOrder, speakingOver: speakingOver)
    }
}

extension TurgaiMemory.Remembering {
    /// `remembering`, as the API gives it.
    fileprivate init(_ remembering: MemorySummary.Remembering) {
        switch remembering {
        case .on: self = .on
        case .off: self = .off
        }
    }
}

extension SpaceInvite {
    /// When it stops working: none when it works until it's used.
    fileprivate var expiresAt: Date? {
        if case .until(let end) = lifetime { end } else { nil }
    }
}

/// The answer to a request that needs a person, and has none.
private func signInRequired() -> Response {
    publicAPIErrorResponse(status: .unauthorized, code: "sign_in_required", message: "Sign in first.")
}

extension LinkedPerson {
    /// `person` as the API names them: none for a guest, whom no one links.
    fileprivate init?(_ person: TurgaiPeople.UserID) {
        switch person {
        case .account: self.init(id: person.key, kind: .account, telegramUserID: nil)
        case .telegram(let id): self.init(id: person.key, kind: .telegram, telegramUserID: id)
        case .guest: return nil
        }
    }
}

private enum ChatOwner: Sendable {
    case account(UUID)
    /// A guest no one signed in as, by the token they come back with.
    case guest(TurgaiPeople.UserID, token: String)

    /// Who writes for it: the signed-in account's person, or the guest.
    var person: TurgaiPeople.UserID {
        switch self {
        case .account(let id): .account(id)
        case .guest(let guest, _): guest
        }
    }
}

/// Who a request is from: its signed-in account, or the guest its cookie says. None when it's
/// neither: becoming a guest is asked for on its own.
private func chatOwner(from request: Request, auth: TurgaiAuth) async throws -> ChatOwner? {
    if let account = try await TurgaiWebSupport.authenticatedAccount(from: request, auth: auth) {
        return .account(account.id)
    }
    guard let token = request.cookies[TurgaiWebSupport.guestCookieName]?.value else { return nil }
    do {
        return .guest(TurgaiPeople.UserID(try await auth.guest(from: token)), token: token)
    } catch {
        // A cookie Turgai didn't sign for a guest says no one: becoming a guest is asked for on its own.
        return nil
    }
}

/// `history`, as the API shows it, each message with its author.
private func publicAPIMessages(
    _ history: [ConversationHistoryEntry], names: ParticipantNames
) async throws -> [TurgaiModels.Message] {
    var messages: [TurgaiModels.Message] = []
    for entry in history {
        let value = entry.id.split(separator: ":").last.map(String.init) ?? entry.id
        let author: ParticipantSummary? =
            if let poster = entry.postedBy {
                ParticipantSummary(poster)
            } else if let author = entry.author {
                try await names.summary(of: author)
            } else {
                nil
            }
        messages.append(
            .init(
                id: .init(rawValue: UUID(uuidString: value) ?? UUID()),
                role: entry.role == .user ? .user : .assistant,
                text: entry.text,
                author: author,
                to: entry.to.map(ParticipantRef.init),
                at: entry.at
            ))
    }
    return messages
}

/// Who said what `event` carries, as the API names them: a person's message's author, or the agent
/// that answers for what it says; none for the rest.
private func author(
    of event: OutboundEvent, answeredBy bot: TurgaiAgents.BotID?, names: ParticipantNames
) async throws -> ParticipantSummary? {
    switch event {
    case .said(let message, _): try await names.summary(of: .person(message.person))
    case .reply(.partial), .reply(.finished):
        if let bot { try await names.summary(of: .bot(TurgaiConversations.BotID(bot))) } else { nil }
    default: nil
    }
}

private func publicAPIResponse<T: Encodable>(
    _ value: T,
    status: HTTPResponse.Status = .ok
) throws -> Response {
    Response(
        status: status,
        headers: [.contentType: "application/json"],
        body: .init(byteBuffer: ByteBuffer(data: try JSONEncoder().encode(value)))
    )
}

private func publicAPIUnauthorizedResponse() -> Response {
    Response(status: .unauthorized)
}

private func publicAPIErrorResponse(
    status: HTTPResponse.Status,
    code: String,
    message: String
) -> Response {
    (try? publicAPIResponse(
        TurgaiModels.ChatError(code: code, message: message),
        status: status
    )) ?? Response(status: status)
}

/// A request's body the API can't read: answered with 400, and what's wrong with it.
private struct UnreadableBody: HTTPResponseError {
    let reason: String

    var status: HTTPResponse.Status { .badRequest }

    init(_ error: any Error) {
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map(\.stringValue).joined(separator: ".")
        }
        reason =
            switch error {
            case DecodingError.keyNotFound(let key, let context):
                "\((context.codingPath + [key]).map(\.stringValue).joined(separator: ".")) is missing."
            case DecodingError.valueNotFound(_, let context) where !context.codingPath.isEmpty:
                "\(path(context)) is missing."
            case DecodingError.typeMismatch(_, let context) where !context.codingPath.isEmpty:
                "\(path(context)) isn't the kind of value it takes."
            case DecodingError.dataCorrupted(let context) where !context.codingPath.isEmpty:
                "\(path(context)) can't be read."
            default:
                "The body isn't the JSON this takes."
            }
    }

    func response(from request: Request, context: some RequestContext) throws -> Response {
        publicAPIErrorResponse(status: status, code: "invalid_request", message: reason)
    }
}

/// `request`'s body, as `Body`: when it isn't one, the API answers with 400 and why.
private func body<Body: Decodable & Sendable>(
    _: Body.Type, of request: Request, context: some RequestContext
) async throws -> Body {
    do {
        return try await JSONDecoder().decode(Body.self, from: request, context: context)
    } catch {
        throw UnreadableBody(error)
    }
}

private func publicConversationStatus(
    _ status: TurgaiConversations.ConversationStatus
) -> TurgaiModels.ConversationStatus {
    switch status {
    case .idle:
        .idle
    case .running:
        .running
    case .failed:
        .failed
    }
}

private func publicAPIErrorEvent(
    conversationID: TurgaiModels.ConversationID,
    code: String,
    message: String
) -> TurgaiModels.LiveEvent {
    .init(
        payload: .notice(
            conversationID: conversationID,
            turnID: nil,
            error: .init(code: code, message: message)
        )
    )
}

private func send(
    input: TurgaiModels.SendMessageRequest,
    text: String,
    conversation: APIConversation,
    as person: TurgaiPeople.UserID,
    to: Set<Participant>,
    dependencies: TurgaiRouteDependencies,
    names: ParticipantNames
) async throws -> TurgaiModels.LiveEvent {
    let system = dependencies.system
    let space = try await conversation.reached(on: system)
    let user = try await User.identified(by: person, on: system)
    let address = conversation.domainID.address(in: conversation.space.address)
    // What happens in it while the request waits: followed through the person, for this request.
    let (events, heard) = AsyncStream<OutboundEvent>.makeStream()
    let connection = UserConnection(actorSystem: system) { change in
        guard case .conversation(address, let event) = change else { return }
        heard.yield(event)
    }
    let room = try await space.conversation(conversation.domainID, for: person)
    _ = try await user.follow(.conversation(address), from: connection)
    let receivedAt = Date()
    do {
        try await user.send(.join, to: room)
        // Whoever it's said to is in it from then on: anyone in it may add someone from its space.
        for case .person(let mentioned) in to {
            try await space.add(.person(mentioned), to: conversation.domainID, by: person)
        }
        try await user.send(
            .message(
                Said(
                    id: .init(rawValue: input.id.rawValue), text: text, at: receivedAt, to: to,
                    context: input.context.facts.map(MessageFact.init))), to: room)
    } catch {
        system.log.warning(
            "A message didn't reach its conversation",
            metadata: ["conversation": "\(conversation.publicID.rawValue)", "error": "\(error)"])
        try await leave(room, from: connection, of: user, address)
        throw PublicAPIChatError.messageRejected
    }
    // Its answer: the turn's end, or, said only to people, the message taken.
    var answered: TurgaiModels.LiveEvent?
    for await event in events {
        let author: ParticipantSummary?
        do {
            author = try await TurgaiWeb.author(of: event, answeredBy: conversation.bot?.id, names: names)
        } catch {
            system.log.warning("An author wasn't named", metadata: ["error": "\(error)"])
            author = nil
        }
        guard
            let shown = PublicChatEvent(event: event, publicConversationID: conversation.publicID, author: author).event
        else { continue }
        if shown.type == .turnCompleted || shown.type == .turnFailed {
            answered = shown
            break
        }
        if case .said(let message, nil) = event, message.id.rawValue == input.id.rawValue {
            answered = shown
            break
        }
    }
    try await leave(room, from: connection, of: user, address)
    return answered
        ?? .init(
            payload: .messageAccepted(
                conversationID: conversation.publicID, turnID: nil,
                message: .init(id: input.id, role: .user, text: text, at: receivedAt)))
}

/// `connection`, a request's, done: `user` no longer follows `room` unless another connection of
/// theirs does.
private func leave(
    _ room: TurgaiConversations.Conversation, from connection: UserConnection, of user: User,
    _ address: ConversationAddress
) async throws {
    if try await user.disconnect(connection).contains(.conversation(address)) {
        try await user.send(.disconnect, to: room)
    }
}

private enum PublicAPIChatError: Error {
    case messageRejected
}

private actor PublicChatSocketWriter {
    private let outbound: WebSocketOutboundWriter

    init(outbound: WebSocketOutboundWriter) {
        self.outbound = outbound
    }

    func write(_ event: TurgaiModels.LiveEvent) async throws {
        let data = try JSONEncoder().encode(event)
        guard let text = String(data: data, encoding: .utf8) else {
            throw PublicChatSocketWriterError.encodingFailed
        }
        try await outbound.write(.text(text))
    }
}

private enum PublicChatSocketWriterError: Error {
    case encodingFailed
}

private actor HTMLChatSocketWriter {
    private let outbound: WebSocketOutboundWriter
    /// Who the chat is shown to: their own messages are shown without their name.
    private let viewer: TurgaiPeople.UserID
    private let names: ParticipantNames
    private var activeTurns: Set<UUID> = []

    init(outbound: WebSocketOutboundWriter, viewer: TurgaiPeople.UserID, names: ParticipantNames) {
        self.outbound = outbound
        self.viewer = viewer
        self.names = names
    }

    func write(_ html: String) async throws {
        try await outbound.write(.text(html))
    }

    func write(_ event: OutboundEvent) async throws {
        // Another person's message is shown with their name.
        var author: ParticipantSummary?
        if case .said(let message, _) = event, message.person != Person(viewer) {
            author = try await names.summary(of: .person(message.person))
        }
        guard let fragment = fragment(for: event, author: author) else { return }
        try await write(fragment)
    }

    /// The HTML for `event`, its message said by `author` when that's shown, or `nil` for what the
    /// web chat doesn't show, such as a turn's steps.
    private func fragment(for event: OutboundEvent, author: ParticipantSummary?) -> String? {
        switch event {
        case .said(let message, _):
            return ChatLiveFragment.accepted(
                .init(
                    id: .init(rawValue: message.id.rawValue), role: .user, text: message.text, author: author,
                    at: message.receivedAt))
        case .reply(let reply):
            switch reply {
            case .started:
                return ChatLiveFragment.started()
            case .phase(_, _, let phase), .keepAlive(_, _, let phase):
                return ChatLiveFragment.phase(
                    phase == .thinking ? .thinking : .typing
                )
            case .status(_, _, let message):
                return ChatLiveFragment.status(message)
            case .step:
                return nil
            case .partial(_, let turnID, let text):
                let id = turnID.rawValue
                let reply = ReplySoFar(id: .init(rawValue: id), text: text)
                if activeTurns.insert(id).inserted {
                    return ChatLiveFragment.appendedPartial(reply, turnID: .init(rawValue: id))
                } else {
                    return ChatLiveFragment.partial(reply, turnID: .init(rawValue: id))
                }
            case .finished(_, let turnID, let text, let at):
                let id = turnID.rawValue
                let message = TurgaiModels.Message(
                    id: .init(rawValue: id), role: .assistant, text: text, at: at
                )
                let fragment =
                    activeTurns.remove(id) == nil
                    ? ChatLiveFragment.appendedCompleted(message, turnID: .init(rawValue: id))
                    : ChatLiveFragment.completed(message, turnID: .init(rawValue: id))
                return fragment
            case .completed:
                return ChatLiveFragment.cleared()
            case .failed(_, _, let message):
                return ChatLiveFragment.failed(message)
            }
        case .notice(_, _, let text), .noticeWithActions(_, _, let text, _):
            return ChatLiveFragment.failed(text)
        case .posted(_, let post):
            return ChatLiveFragment.accepted(
                .init(
                    id: .init(rawValue: post.id.rawValue), role: .assistant, text: post.text,
                    author: ParticipantSummary(post.by), at: post.at))
        case .reset:
            return ChatLiveFragment.cleared()
        case .asked(_, let request):
            return ChatLiveFragment.accessRequested(.init(request))
        case .answered(_, let request, let answer, _, _):
            return ChatLiveFragment.accessAnswered(request.id.rawValue, answer: answer.public)
        case .noted, .unnoted, .stopped, .left, .deleted:
            return nil
        }
    }
}

/// What the browser chat's forms send over the socket.
private enum HTMLChatCommand: Decodable, Sendable {
    case message(text: String)
    case answer(id: UUID, answer: TurgaiModels.AccessAnswer)
    /// The reply being worked on stopped.
    case stop

    private enum CodingKeys: String, CodingKey {
        case command, text, id, answer
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(String.self, forKey: .command) {
        case "message":
            self = .message(text: try values.decode(String.self, forKey: .text))
        case "stop":
            self = .stop
        case "answer":
            self = .answer(
                id: try values.decode(UUID.self, forKey: .id),
                answer: try values.decode(TurgaiModels.AccessAnswer.self, forKey: .answer)
            )
        case let other:
            throw DecodingError.dataCorruptedError(
                forKey: .command, in: values, debugDescription: "Unknown chat command \(other)")
        }
    }
}

private func runHTMLChatSocket(
    inbound: WebSocketInboundStream,
    conversation: APIConversation,
    room: TurgaiConversations.Conversation,
    user: User,
    userID: TurgaiPeople.UserID,
    on system: ClusterSystem
) async throws {
    for try await input in inbound.messages(maxSize: 1_000_000) {
        guard case .text(let text) = input else { continue }
        let command: HTMLChatCommand
        do {
            command = try JSONDecoder().decode(HTMLChatCommand.self, from: Data(text.utf8))
        } catch {
            system.log.debug("A chat command wasn't read", metadata: ["error": "\(error)"])
            continue
        }
        switch command {
        case .message(let text):
            let messageText = text.trimmed()
            guard !messageText.isEmpty else { continue }
            do {
                try await user.send(.message(Said(text: messageText)), to: room)
            } catch {
                system.log.warning(
                    "A message didn't reach its conversation",
                    metadata: ["conversation": "\(conversation.publicID.rawValue)", "error": "\(error)"])
            }
        case .answer(let id, let answer):
            // Its space decides whose answer counts.
            do {
                try await conversation.reached(on: system).answer(AccessRequestID(id), answer.domain, by: userID)
            } catch {
                system.log.warning("An answer wasn't taken", metadata: ["request": "\(id)", "error": "\(error)"])
            }
        case .stop:
            do {
                try await conversation.reached(on: system).stop(conversation.domainID, by: userID)
            } catch {
                system.log.warning(
                    "A reply wasn't stopped",
                    metadata: ["conversation": "\(conversation.publicID.rawValue)", "error": "\(error)"])
            }
        }
    }
}

private struct PublicChatEvent: Sendable {
    /// What the client is sent, or `nil` for what the API doesn't show.
    let event: TurgaiModels.LiveEvent?

    /// `event` as the API sends it, its message said by `author`.
    init(
        event: OutboundEvent,
        publicConversationID: TurgaiModels.ConversationID,
        author: ParticipantSummary?
    ) {
        switch event {
        case .said(let message, let turnID):
            self.event = .init(
                payload: .messageAccepted(
                    conversationID: publicConversationID,
                    turnID: turnID.map { .init(rawValue: $0.rawValue) },
                    message: .init(
                        id: .init(rawValue: message.id.rawValue), role: .user, text: message.text, author: author,
                        to: message.to.map(ParticipantRef.init), at: message.receivedAt)))
        case .reply(let reply):
            // The connection hears what's said, not the tools the agent calls to say it.
            self.event = Self.replyEvent(
                reply,
                publicConversationID: publicConversationID,
                author: author
            )
        case .posted(_, let post):
            self.event = .init(
                payload: .messageAccepted(
                    conversationID: publicConversationID, turnID: nil,
                    message: .init(
                        id: .init(rawValue: post.id.rawValue), role: .assistant, text: post.text,
                        author: ParticipantSummary(post.by), at: post.at)))
        case .notice(_, let turnID, let text),
            .noticeWithActions(_, let turnID, let text, _):
            self.event = .init(
                payload: .notice(
                    conversationID: publicConversationID,
                    turnID: turnID.map { .init(rawValue: $0.rawValue) },
                    error: .init(code: "notice", message: text)
                )
            )
        case .reset:
            self.event = .init(
                payload: .notice(
                    conversationID: publicConversationID,
                    turnID: nil,
                    error: .init(code: "reset", message: "Conversation reset.")
                )
            )
        // An app asks what waits for an answer from its space, wherever it is, not in a conversation.
        case .asked, .answered, .noted, .unnoted, .stopped, .left, .deleted:
            self.event = nil
        }
    }

    private static func replyEvent(
        _ reply: ReplyEvent,
        publicConversationID: TurgaiModels.ConversationID,
        author: ParticipantSummary?
    ) -> TurgaiModels.LiveEvent? {
        switch reply {
        case .started(_, let turnID):
            return .init(
                payload: .turnStarted(
                    conversationID: publicConversationID,
                    turnID: .init(rawValue: turnID.rawValue)
                )
            )
        case .phase(_, let turnID, let phase), .keepAlive(_, let turnID, let phase):
            let publicPhase: TurgaiModels.ConversationPhase =
                switch phase {
                case .thinking: .thinking
                case .typing: .typing
                }
            return .init(
                payload: .turnPhase(
                    conversationID: publicConversationID,
                    turnID: .init(rawValue: turnID.rawValue),
                    phase: publicPhase
                )
            )
        case .status(_, let turnID, let message):
            return .init(
                payload: .turnStatus(
                    conversationID: publicConversationID,
                    turnID: .init(rawValue: turnID.rawValue),
                    activity: message
                )
            )
        case .step:
            // A tool call, read over HTTP as its turn is.
            return nil
        case .partial(_, let turnID, let text):
            return .init(
                payload: .turnPartial(
                    conversationID: publicConversationID,
                    turnID: .init(rawValue: turnID.rawValue),
                    reply: .init(id: .init(rawValue: turnID.rawValue), text: text, author: author)
                )
            )
        case .finished(_, let turnID, let text, let at):
            return .init(
                payload: .turnCompleted(
                    conversationID: publicConversationID,
                    turnID: .init(rawValue: turnID.rawValue),
                    message: .init(
                        id: .init(rawValue: turnID.rawValue),
                        role: .assistant,
                        text: text,
                        author: author,
                        at: at
                    )
                )
            )
        case .failed(_, let turnID, let message):
            return .init(
                payload: .turnFailed(
                    conversationID: publicConversationID,
                    turnID: turnID.map { .init(rawValue: $0.rawValue) },
                    error: .init(code: "turn_failed", message: message)
                )
            )
        case .completed:
            return .init(
                payload: .notice(
                    conversationID: nil,
                    turnID: nil,
                    error: .init(code: "completed", message: "Conversation completed.")
                ))
        }
    }
}

extension TurgaiModels.AccessAnswer {
    fileprivate var domain: TurgaiCalls.AccessAnswer {
        switch self {
        case .once: .once
        case .always: .always
        case .everyone: .everyone
        case .no: .no
        }
    }
}

extension TurgaiCalls.AccessAnswer {
    fileprivate var `public`: TurgaiModels.AccessAnswer {
        switch self {
        case .once: .once
        case .always: .always
        case .everyone: .everyone
        case .no: .no
        }
    }
}

extension TurgaiModels.AccessRequest {
    /// A request as a client shows it: exactly what was asked for, as people read it.
    fileprivate init(_ request: TurgaiCalls.AccessRequest) {
        self.init(
            id: request.id.rawValue, request: request.request.description,
            fromNowOn: Grant(covering: request.request).description)
    }
}

extension TurnStep {
    /// The domain's step, as the chat protocol sends it.
    init(_ step: ReplyStep) {
        switch step {
        case .toolCalled(let name, let arguments, let at):
            self.init(at: at, kind: .toolCalled(name: name, arguments: arguments))
        case .toolFinished(let name, let output, let failure, let at):
            self.init(at: at, kind: .toolFinished(name: name, output: output, failure: failure))
        case .noticed(let words, let at):
            self.init(at: at, kind: .noticed(words: words))
        }
    }
}

extension TurnRecord {
    /// A past turn, as the chat protocol sends it, identified as its live turn events identify it.
    init(_ turn: ConversationRound) {
        let outcome: TurnOutcome =
            switch turn.outcome {
            case .running: .running
            case .replied(let text, let at): .replied(text, at: at)
            case .failed(let reason, let at): .failed(reason, at: at)
            case .cancelled(let at): .cancelled(at: at)
            case .interrupted(let at): .interrupted(at: at)
            }
        self.init(
            id: TurnID(rawValue: turn.id.rawValue), message: turn.message, startedAt: turn.startedAt,
            steps: turn.steps.map(TurnStep.init), outcome: outcome)
    }
}

/// Lets an API call through only from a client the API's configuration authorizes.
struct PublicAPIAuthorization<Context: RequestContext>: RouterMiddleware {
    let configuration: APIConfiguration

    @concurrent func handle(
        _ request: Request, context: Context, next: @concurrent (Request, Context) async throws -> Response
    ) async throws -> Response {
        guard configuration.authorizes(request) else { return publicAPIUnauthorizedResponse() }
        return try await next(request, context)
    }
}

extension TaskListing {
    /// `task`, as the API lists it.
    fileprivate init(_ task: KeptTask) throws {
        let title: String
        let does: String?
        switch task.of {
        case .chat(_, let name, let what):
            title = name
            does = what
        case .object(let object, let field):
            title = "\(object) · \(field)"
            does = nil
        }
        let when: When =
            switch task.due {
            case .schedule(let schedule): .repeating(schedule.described)
            case .timer(let timer): .once(timer.date)
            }
        let kind: Kind =
            switch (task.of, task.id) {
            case (.chat(let chat, let name, _), .schedule):
                .schedule(in: Chat(rawValue: try TurgaiConversations.ConversationID(chat).stableKey), named: name)
            case (.chat(let chat, let name, _), .timer):
                .reminder(in: Chat(rawValue: try TurgaiConversations.ConversationID(chat).stableKey), named: name)
            case (.object, _): .object
            }
        self.init(id: task.id.listed, title: title, does: does, when: when, paused: task.paused, kind: kind)
    }
}

extension KeptTask.ID {
    /// How the API names it: its durable schedule's or timer's id.
    fileprivate var listed: TaskListing.ID {
        switch self {
        case .schedule(let id): TaskListing.ID(rawValue: id.rawValue)
        case .timer(let id): TaskListing.ID(rawValue: id.rawValue)
        }
    }
}

extension ObjectListing {
    /// An object as the API lists it.
    fileprivate init(_ listed: ListedObject) {
        let entry = listed.entry
        let endpoint = entry.object.id.node.endpoint
        self.init(
            id: entry.object.id.description, title: entry.id.description, summary: entry.description,
            actions: entry.actions, events: entry.events, node: "\(endpoint.host):\(endpoint.port)",
            made: DynamicObject.identity(of: entry.object.id).map { MadeObjectID(rawValue: $0.rawValue) },
            available: listed.available)
    }
}

extension TurgaiModels.Conversation {
    /// `listing`, a conversation in Turgai's apps, as the API gives it.
    fileprivate init(_ listing: ConversationListing) {
        self.init(
            id: .init(rawValue: listing.id.externalAddress.rawValue),
            botID: listing.bot.map { .init(rawValue: $0.role) },
            title: listing.title, spaceID: listing.space.api, people: listing.people)
    }
}

extension MessageFact {
    /// What an app told of a message, as its conversation keeps it.
    init(_ fact: TurgaiModels.MessageContext.Fact) {
        self.init(kind: fact.kind.rawValue, description: fact.description, reference: fact.reference)
    }
}
