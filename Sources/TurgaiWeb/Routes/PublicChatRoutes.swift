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
import TurgaiBots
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
                let bot = TurgaiAgents.BotID(role: id.rawValue)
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
                let history = try await publicAPIHistory(of: conversation.domainID, in: space, for: userID, names: names)
                // The durable snapshot before live delivery, which could otherwise come first and be
                // replaced by it.
                let writer = HTMLChatSocketWriter(outbound: outbound, viewer: userID, names: names)
                try await writer.write(ChatLiveFragment.history(history, to: userID.key))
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
            let log = dependencies.system.log
            log.info("Live connection opened", metadata: ["connection": "\(connection)"])
            do {
                // What it's told about besides the conversation it shows, while it's joined.
                // The person's connection for this socket, as swift-chat's participant is: what it's
                // told, the topics joined show.
                let topics = try await LiveConnection(for: person, on: dependencies.system, writer: writer)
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
                            case .message(let request, let id):
                                // Said in a conversation the connection has joined: not otherwise.
                                guard let conversation = await topics.conversation(id) else { continue }
                                try await say(
                                    request, in: conversation, as: person, through: topics, on: dependencies.system,
                                    writer: writer)
                            case .frame(let frame, let message, let part, let id):
                                guard let conversation = await topics.conversation(id) else { continue }
                                // A frame of a message they're making: as it starts, it says who's
                                // making it, by name, as they're named everywhere.
                                let passed: TurgaiConversations.Frame
                                switch frame {
                                case .start(let header):
                                    var about: TurgaiConversations.About?
                                    if let said = header.about {
                                        about = TurgaiConversations.About(
                                            kind: said.kind == .spoken ? .spoken : .written,
                                            to: Set(said.to.compactMap(Participant.init)),
                                            replyingTo: said.replyingTo.map { .init(rawValue: $0.rawValue) },
                                            author: MessageAuthor(
                                                displayName: try await conversation.names.name(of: .person(Person(person)))))
                                    }
                                    passed = .start(TurgaiConversations.Header(header.mediaType, about: about))
                                case .chunk(let data): passed = .chunk(data)
                                case .end: passed = .end
                                }
                                try await topics.say(
                                    .frame(passed, of: .init(rawValue: message.rawValue), part: part), in: conversation)
                            case .status(let status, let id):
                                guard let conversation = await topics.conversation(id) else { continue }
                                try await topics.doing(status, in: conversation)
                            case .withdrawn(let message, let id):
                                guard let conversation = await topics.conversation(id) else { continue }
                                try await topics.say(.withdrawn(.init(rawValue: message.rawValue)), in: conversation)
                            case .request(let ref, let request):
                                let response = await respond(
                                    to: request, for: person, topics: topics, writer: writer, dependencies: dependencies)
                                let metadata: Logger.Metadata = [
                                    "connection": "\(connection)", "request": "\(ref.rawValue)", "asked": "\(request)",
                                    "response": "\(response)",
                                ]
                                do {
                                    try await writer.write(.init(payload: .response(to: ref, response)))
                                    log.info("Response written", metadata: metadata)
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
                guard let id = TurgaiAgents.BotID(role: written.rawValue) else { return noSuchBot() }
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
                    id: .init(rawValue: conversationID.externalAddress.rawValue), spaceID: startedIn.api, people: 1),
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
            return try publicAPIResponse(try await conversation.participants(in: conversation.outline))
        }

        // One piece of work of one of its bots, step by step: the tools it called and what they gave
        // back.
        conversations.get(":id/turns/:turn") { request, context in
            guard let owner = try await chatOwner(from: request, auth: dependencies.auth) else {
                return signInRequired()
            }
            guard let conversation = try await named(in: context, readBy: owner.person) else {
                return conversationNotFound()
            }
            let space = try await conversation.reached(on: dependencies.system)
            var work: [RoundRecord] = []
            for bot in conversation.outline.bots {
                guard let id = TurgaiAgents.BotID(role: bot.rawValue) else { continue }
                work += try await space.work(of: id, in: conversation.domainID, for: owner.person)
            }
            guard let asked = context.parameters.get("turn").flatMap(UUID.init(uuidString:)),
                let turn = work.first(where: { $0.id.rawValue == asked })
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
                let bot = context.parameters.get("bot").flatMap({ TurgaiAgents.BotID(role: $0) })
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
                return try publicAPIResponse(try await bots(of: Space.identified(by: id, on: system), for: person))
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
                return try publicAPIResponse(
                    try await integrations(
                        of: Space.identified(by: id, on: system), id, for: person, secrets: channelSecrets, on: system))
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
                return try publicAPIResponse(
                    try await people(
                        of: Space.identified(by: id, on: system), for: person,
                        named: ParticipantNames(auth: auth, in: id, on: system)))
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
                let card = try await CallChain.asking(scope, in: nil) { () async throws -> Card? in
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
                    try await CallChain.asking(scope, in: nil) {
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
            // The last page, or the one before the message `before` names.
            let before = request.uri.queryParameters["before"].flatMap { UUID(uuidString: String($0)) }
            return try publicAPIResponse(
                try await publicAPIMessages(
                    of: conversation.domainID, in: try await conversation.reached(on: dependencies.system),
                    for: owner.person, names: conversation.names, before: before.map { .init(rawValue: $0) }))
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

struct APIConversation: Sendable {
    /// The space it's one of, which it's reached through.
    let space: TurgaiSpaces.SpaceID
    let domainID: TurgaiConversations.ConversationID
    /// Who's in it.
    let outline: ConversationOutline
    /// What its participants are called.
    let names: ParticipantNames

    /// What the API calls it: the id it was given as it started.
    var publicID: TurgaiModels.ConversationID { .init(rawValue: domainID.externalAddress.rawValue) }

    var info: TurgaiModels.Conversation {
        .init(
            id: publicID, spaceID: space.api,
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
func apiConversation(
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
        space: spaceID, domainID: domainID, outline: outline,
        names: ParticipantNames(auth: dependencies.auth, in: spaceID, on: dependencies.system))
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
    init?(_ reference: ParticipantRef) {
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
    init(_ participant: Participant) {
        switch participant {
        case .person(let person): self.init(kind: .person, id: person.id)
        case .bot(let bot): self.init(kind: .agent, id: bot.rawValue)
        }
    }
}

/// What participants are called, as the API shows them, each looked up once: an account by its
/// username, a bot by its name in `space`, a Telegram person and a guest by what they are.
actor ParticipantNames {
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


extension ParticipantSummary {
    /// The object `poster` names, as the API names it: by its name in the space.
    init(_ poster: ObjectPoster) {
        self.init(kind: .object, id: poster.object.description, name: poster.name)
    }

    /// `participant` as the API names them, called `name`.
    init(_ participant: Participant, name: String) {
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
    init?(_ id: TurgaiModels.SpaceID) {
        guard let uuid = UUID(uuidString: id.rawValue) else { return nil }
        self.init(rawValue: uuid)
    }

    /// What the API calls it.
    var api: TurgaiModels.SpaceID { TurgaiModels.SpaceID(rawValue: rawValue.uuidString) }
}

extension SpaceSummary {
    /// `listing`, as the API gives it.
    init(_ listing: SpaceListing) {
        self.init(
            id: listing.id.api, name: listing.name.rawValue,
            permissions: SpacePermissions(listing.permissions),
            status: listing.status == .archived ? .archived : .active)
    }
}

extension SpaceIntegration {
    /// `integration` with its run's `status`, as the API gives it: its token only as whether it has
    /// one.
    init(_ integration: Integration, status: IntegrationStatus, hasToken: Bool) {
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
    init(_ bot: TurgaiAgents.Bot, isMain: Bool) {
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
    init(_ permissions: Permissions) {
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
    init(_ remembered: Remembered, remembering: TurgaiMemory.Remembering) {
        self.init(
            nodes: remembered.lines.map { Node(name: $0.relation.words, said: $0.said, children: []) },
            remembering: Remembering(remembering))
    }
}

extension MemorySummary.Remembering {
    /// `remembering`, as the API gives it.
    init(_ remembering: TurgaiMemory.Remembering) {
        switch remembering {
        case .on: self = .on
        case .off: self = .off
        }
    }
}

extension TurgaiModels.Preferences {
    /// `preferences`, as the API gives them.
    init(_ preferences: TurgaiPeople.Preferences) throws(SpaceIDError) {
        let speakingOver: TurgaiModels.SpeakingOver? = preferences.speakingOver.map {
            switch $0 {
            case .interrupts: .interrupts
            case .joins: .joins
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
    init?(_ preferences: TurgaiModels.Preferences) {
        let speakingOver: TurgaiPeople.SpeakingOver? = preferences.speakingOver.map {
            switch $0 {
            case .interrupts: .interrupts
            case .joins: .joins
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
    init(_ remembering: MemorySummary.Remembering) {
        switch remembering {
        case .on: self = .on
        case .off: self = .off
        }
    }
}

extension SpaceInvite {
    /// When it stops working: none when it works until it's used.
    var expiresAt: Date? {
        if case .until(let end) = lifetime { end } else { nil }
    }
}

/// The answer to a request that needs a person, and has none.
private func signInRequired() -> Response {
    publicAPIErrorResponse(status: .unauthorized, code: "sign_in_required", message: "Sign in first.")
}

extension LinkedPerson {
    /// `person` as the API names them: none for a guest, whom no one links.
    init?(_ person: TurgaiPeople.UserID) {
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

/// What's been said in the conversation `id` of `space`, as `person` reads it and the API shows
/// it: each message with its author and who read it.
/// How many messages one read of a conversation gives.
let messagePageSize = 50

/// A page of what's been said in the conversation `id`, as `person` reads it and the API shows it:
/// the last before the message `before`, or the last said when it names none.
func publicAPIMessages(
    of id: TurgaiConversations.ConversationID, in space: Space, for person: TurgaiPeople.UserID,
    names: ParticipantNames, before: TurgaiConversations.MessageID? = nil
) async throws -> TurgaiModels.MessagePage {
    let seen = try await space.seen(in: id, for: person)
    let page = try await space.messages(of: id, before: before, limit: messagePageSize, for: person)
    var messages: [TurgaiModels.Message] = []
    for message in page.messages {
        messages.append(
            TurgaiModels.Message(
                message, author: try await author(of: message, names: names),
                seenBy: (seen[message.id] ?? [:]).sorted { $0.value < $1.value }.map { ParticipantRef($0.key) }))
    }
    return TurgaiModels.MessagePage(messages: messages, hasEarlier: page.hasEarlier)
}

/// Everything said in the conversation `id`, as `person` reads it, read a page at a time: what the
/// chat's web page shows, which shows all of it at once.
func publicAPIHistory(
    of id: TurgaiConversations.ConversationID, in space: Space, for person: TurgaiPeople.UserID,
    names: ParticipantNames
) async throws -> [TurgaiModels.Message] {
    var page = try await publicAPIMessages(of: id, in: space, for: person, names: names)
    var history = page.messages
    while page.hasEarlier, let first = history.first {
        page = try await publicAPIMessages(
            of: id, in: space, for: person, names: names, before: .init(rawValue: first.id.rawValue))
        history.insert(contentsOf: page.messages, at: 0)
    }
    return history
}

/// Who said `message`, as the API names them: a person, a bot or an object; none for the space.
func author(of message: TurgaiConversations.Message, names: ParticipantNames) async throws -> ParticipantSummary? {
    switch message.by {
    case .participant(let participant): try await names.summary(of: participant)
    case .object(let poster): ParticipantSummary(poster)
    case .space: nil
    }
}

extension TurgaiModels.Message {
    /// `message`, as the API shows it, said by `author` and read by `seenBy`.
    init(_ message: TurgaiConversations.Message, author: ParticipantSummary?, seenBy: [ParticipantRef] = []) {
        self.init(
            id: .init(rawValue: message.id.rawValue), text: message.text, author: author,
            to: message.to.map(ParticipantRef.init), replyingTo: message.replyingTo.map { .init(rawValue: $0.rawValue) },
            asking: message.asking.map(TurgaiModels.AccessRequest.init),
            buttons: message.actions.map { MessageButton(label: $0.label, command: $0.command) },
            answered: message.answered.map { RequestAnswer($0.answer.public, by: ParticipantRef(.person($0.by))) },
            closed: message.closed.map(\.public),
            seenBy: seenBy,
            at: message.at)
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

func publicAPIErrorEvent(
    conversationID: TurgaiModels.ConversationID,
    code: String,
    message: String
) -> TurgaiModels.LiveEvent {
    .init(
        payload: .notice(conversationID: conversationID, error: .init(code: code, message: message))
    )
}

/// `input` said by `person` in `conversation`, to whom it names, as the API sends it: once it's
/// accepted. What's said in reply arrives as anyone's messages do, over the live connection.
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
    let room = try await space.conversation(conversation.domainID, for: person)
    let said = Said(
        id: .init(rawValue: input.id.rawValue), text: text, at: Date(), to: to,
        context: input.context.facts.map(MessageFact.init))
    do {
        // Whoever it's said to is in it from then on, person or bot: anyone in it may add someone
        // from its space, and one of its bots who may use them.
        for mentioned in to {
            try await space.add(mentioned, to: conversation.domainID, by: person)
        }
        try await user.send(.message(said), to: room)
    } catch {
        system.log.warning(
            "A message didn't reach its conversation",
            metadata: ["conversation": "\(conversation.publicID.rawValue)", "error": "\(error)"])
        throw PublicAPIChatError.messageRejected
    }
    return .init(
        payload: .message(
            conversationID: conversation.publicID,
            message: .init(
                id: input.id, text: text, author: try await names.summary(of: .person(Person(person))),
                to: to.map(ParticipantRef.init), at: said.at)))
}

private enum PublicAPIChatError: Error {
    case messageRejected
}

actor PublicChatSocketWriter {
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

enum PublicChatSocketWriterError: Error {
    case encodingFailed
}

private actor HTMLChatSocketWriter {
    private let outbound: WebSocketOutboundWriter
    /// Who the chat is shown to: their own messages are shown without their name.
    private let viewer: TurgaiPeople.UserID
    private let names: ParticipantNames

    init(outbound: WebSocketOutboundWriter, viewer: TurgaiPeople.UserID, names: ParticipantNames) {
        self.outbound = outbound
        self.viewer = viewer
        self.names = names
    }

    func write(_ html: String) async throws {
        try await outbound.write(.text(html))
    }

    func write(_ event: OutboundEvent) async throws {
        switch event {
        case .said(let message):
            let shown = TurgaiModels.Message(message, author: try await author(of: message, names: names))
            // What it asks is shown as what's asked, with its answers, in place of its words.
            if let request = message.asking, !message.actions.isEmpty {
                try await write(ChatLiveFragment.accessRequested(.init(request)))
            } else {
                try await write(ChatLiveFragment.said(shown, to: viewer.key))
            }
        case .settled(_, let request, let answer, _):
            try await write(ChatLiveFragment.accessAnswered(.init(request), answer: answer.public))
        case .closed(_, let request, let closing):
            try await write(ChatLiveFragment.accessClosed(.init(request), closing: closing.public))
        case .reset:
            try await write(ChatLiveFragment.cleared())
        case .frame, .withdrawn, .seen, .stopped, .joined, .left, .deleted:
            break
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
                let author = MessageAuthor(displayName: try await conversation.names.name(of: .person(Person(userID))))
                try await user.send(.message(Said(author: author, text: messageText)), to: room)
            } catch {
                system.log.warning(
                    "A message didn't reach its conversation",
                    metadata: ["conversation": "\(conversation.publicID.rawValue)", "error": "\(error)"])
            }
        case .answer(let id, let answer):
            // Its space decides whose answer counts.
            do {
                try await conversation.reached(on: system).answer(TurgaiCalls.Request.ID(id), answer.domain, by: userID)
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

struct PublicChatEvent: Sendable {
    /// What the client is sent, or `nil` for what the API doesn't show.
    let event: TurgaiModels.LiveEvent?

    /// `event` as the API sends it, its message said or being made by `author`, or `author` the one
    /// who joined.
    init(event: OutboundEvent, publicConversationID: TurgaiModels.ConversationID, author: ParticipantSummary?) {
        switch event {
        case .said(let message):
            self.event = .init(
                payload: .message(conversationID: publicConversationID, message: .init(message, author: author)))
        case .frame(_, let frame, let message, let part, _):
            let passed: TurgaiModels.Frame =
                switch frame {
                case .start(let header):
                    .start(
                        TurgaiModels.Header(
                            header.mediaType,
                            about: header.about.map {
                                TurgaiModels.About(
                                    kind: $0.kind == .spoken ? .spoken : .written, author: author,
                                    to: $0.to.map(ParticipantRef.init),
                                    replyingTo: $0.replyingTo.map { .init(rawValue: $0.rawValue) })
                            }))
                case .chunk(let data): .chunk(data)
                case .end: .end
                }
            self.event = .init(
                payload: .frame(
                    conversationID: publicConversationID, passed, of: .init(rawValue: message.rawValue), part: part))
        case .withdrawn(_, let message, _, _):
            self.event = .init(
                payload: .withdrawn(conversationID: publicConversationID, messageID: .init(rawValue: message.rawValue)))
        case .seen(_, let message, let participant):
            self.event = .init(
                payload: .seen(
                    conversationID: publicConversationID, messageID: .init(rawValue: message.rawValue),
                    by: ParticipantRef(participant)))
        case .settled(_, let request, let answer, let person):
            self.event = .init(
                payload: .settled(
                    conversationID: publicConversationID, requestID: request.id.rawValue, answer: answer.public,
                    by: ParticipantRef(.person(person))))
        case .closed(_, let request, let closing):
            self.event = .init(
                payload: .closed(
                    conversationID: publicConversationID, requestID: request.id.rawValue, closing: closing.public))
        case .reset:
            self.event = .init(
                payload: .notice(
                    conversationID: publicConversationID, error: .init(code: "reset", message: "Conversation reset.")))
        case .joined:
            self.event = author.map { .init(payload: .participantJoined(conversationID: publicConversationID, $0)) }
        case .left(_, let participant):
            self.event = .init(
                payload: .participantLeft(conversationID: publicConversationID, ParticipantRef(participant)))
        case .stopped, .deleted:
            self.event = nil
        }
    }
}

extension TurgaiModels.AccessAnswer {
    var domain: TurgaiCalls.Request.Answer {
        switch self {
        case .once: .once
        case .always: .always
        case .everyone: .everyone
        case .no: .no
        case .never: .never
        }
    }
}

extension TurgaiCalls.Request.Answer {
    var `public`: TurgaiModels.AccessAnswer {
        switch self {
        case .once: .once
        case .always: .always
        case .everyone: .everyone
        case .no: .no
        case .never: .never
        }
    }
}

extension TurgaiCalls.Request.Closing {
    /// It, as the API says it.
    var `public`: TurgaiModels.RequestClosing {
        switch self {
        case .satisfied: .satisfied
        case .withdrawn: .withdrawn
        }
    }
}

extension TurgaiModels.AccessRequest {
    /// A request as a client shows it: exactly what was asked for, as people read it.
    init(_ request: TurgaiCalls.Request.Asked) {
        self.init(
            id: request.id.rawValue, requests: request.actions.map(\.description),
            lasting: request.grants.map(\.description), through: request.through.map { "\($0)" },
            throughName: request.named)
    }
}

extension TurnStep {
    /// One thing a bot did, as the chat protocol sends it.
    init(_ step: Step) {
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
    /// A bot's piece of work, as the chat protocol sends it.
    init(_ record: RoundRecord) {
        let outcome: TurnOutcome =
            switch record.outcome {
            case .running: .running
            case .replied(let text, let at): .replied(text, at: at)
            case .failed(let reason, let at): .failed(reason, at: at)
            case .cancelled(let at): .cancelled(at: at)
            case .interrupted(let at): .interrupted(at: at)
            }
        self.init(
            id: TurnID(rawValue: record.id.rawValue), message: record.message, startedAt: record.startedAt,
            steps: record.steps.map(TurnStep.init), outcome: outcome)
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
    init(_ task: KeptTask) throws {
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
    var listed: TaskListing.ID {
        switch self {
        case .schedule(let id): TaskListing.ID(rawValue: id.rawValue)
        case .timer(let id): TaskListing.ID(rawValue: id.rawValue)
        }
    }
}

extension ObjectListing {
    /// An object as the API lists it.
    init(_ listed: ListedObject) {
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
    init(_ listing: ConversationListing) {
        self.init(
            id: .init(rawValue: listing.id.externalAddress.rawValue), title: listing.title, spaceID: listing.space.api, people: listing.people)
    }
}

extension MessageFact {
    /// What an app told of a message, as its conversation keeps it.
    init(_ fact: TurgaiModels.MessageContext.Fact) {
        self.init(kind: fact.kind.rawValue, description: fact.description, reference: fact.reference)
    }
}
