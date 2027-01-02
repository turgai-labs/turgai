import DistributedCluster
import Hail
import Logging
import ServiceLifecycle
import TurgaiCalls
import TurgaiConversations
import TurgaiIntegrations
import TurgaiMemory
import TurgaiPeople
import TurgaiTelegram

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A space's Telegram integration: its bot, polling from where it read last, each chat a
/// conversation of the space.
public enum TelegramIntegrations {
    /// The commands a chat can give: Telegram hands each over by its name, and anything else as
    /// something said.
    static let commands: Set<String> = [
        "start", "link", "reset", "memory", "forget", "context", "diagnose", "reminders", "tasks", "pause-task",
        "unpause-task", "cancel-task", "cancel-reminder", "objects", "object", "forget-fact", "memory-on",
        "memory-off",
    ]

    /// Runs `integration`, one of `space`'s, with `access`, until it's cancelled: why it stopped
    /// when it stops by itself.
    public static func run(
        _ integration: Integration, access: TelegramAccess, of space: SpaceID, on system: ClusterSystem,
        following run: IntegrationRun, serving: @escaping @Sendable (IntegrationRun.Serving?) async -> Void
    )
        async -> IntegrationStopped
    {
        let logger = system.log
        do {
            guard let runtime = system.installedTurgaiChannelRuntime else {
                return IntegrationStopped("This node runs no integrations.")
            }
            let dependencies = try await runtime.dependencies()
            guard let token = try await dependencies.secrets.token(for: integration.id.rawValue) else {
                return IntegrationStopped("It has no bot token.")
            }
            let cursor = try await TelegramCursor.identified(by: integration.id, of: space, on: system)
            // Its chats that were talked in before, so what they do by themselves reaches them.
            let persisted = try await cursor.chats()
                .filter { Int64($0.externalAddress.rawValue).map(access.lets) ?? false }
            let provider = TelegramProvider(
                client: try TelegramAPIClient.live(token: token),
                allowedChatIDs: Set(access.chatIDs),
                initialOffset: try await cursor.offset().next,
                commands: commands,
                checkpoint: { try await cursor.advance(to: $0) },
                logger: logger)
            let chats = SpaceChats(
                of: provider, in: space, following: run, channel: integration.channel, on: system,
                linking: dependencies.linking, talkedIn: { try await cursor.talked(in: $0) }, logger: logger)
            try await chats.run(resuming: persisted, serving: serving)
            return IntegrationStopped("Its bot stopped.")
        } catch is CancellationError {
            return IntegrationStopped("It was stopped.")
        } catch {
            logger.warning("A Telegram integration stopped", metadata: ["error": "\(error)"])
            return IntegrationStopped(String(describing: error))
        }
    }
}

/// A platform's chats, as a space's conversations: what's heard in a chat reaches its conversation
/// through whoever did it, and what happens in the conversation, which the integration follows, is
/// shown in the chat. Each side's words are turned into the other's here.
actor SpaceChats<Provider: IntegrationProvider> {
    private let provider: Provider
    private let actorSystem: ClusterSystem
    /// The space its chats' conversations are in.
    private let space: SpaceID
    /// Its integration's run, wherever and whenever it runs: what follows its chats' conversations.
    private let run: IntegrationRun
    /// The channel its chats are in: its integration's.
    private let channel: ChannelID
    /// Its chats' conversations it follows since it started.
    private var joined: Set<ConversationID> = []
    /// Its chats kept as talked in since it started.
    private var kept: Set<ConversationID> = []
    /// Who's the same human as whom, which `/link` says.
    private let linking: PersonLinking
    /// Keeps that one of its chats was talked in.
    private let talkedIn: @Sendable (ConversationID) async throws -> Void
    private let logger: Logger

    init(
        of provider: Provider, in space: SpaceID, following run: IntegrationRun, channel: ChannelID,
        on actorSystem: ClusterSystem, linking: PersonLinking,
        talkedIn: @escaping @Sendable (ConversationID) async throws -> Void, logger: Logger
    ) {
        self.linking = linking
        self.provider = provider
        self.space = space
        self.run = run
        self.channel = channel
        self.actorSystem = actorSystem
        self.talkedIn = talkedIn
        self.logger = logger
    }

    /// Serves its chats until it's stopped: `resuming`, those talked in before, show what happens
    /// in their conversations from the start.
    func run(
        resuming: [ConversationID], serving: @escaping @Sendable (IntegrationRun.Serving?) async -> Void
    ) async throws {
        let provider = provider
        await serving(
            IntegrationRun.Serving(
                fetch: { attachment in
                    let file = try await provider.fetch(attachment.rawValue)
                    return ToolData(body: file.body, contentType: file.contentType)
                },
                show: { event, conversationID in await self.show(event, in: conversationID) }))
        for conversationID in resuming {
            do {
                try await join(try await itsSpace().chat(conversationID), for: conversationID)
            } catch {
                logger.warning(
                    "A chat's conversation isn't followed",
                    metadata: ["conversation": "\(conversationID.stableKey)", "error": "\(error)"])
            }
        }
        do {
            // Stopped as its task is cancelled, or as its node shuts down.
            try await cancelWhenGracefulShutdown {
                try await provider.run { heard in try await self.hear(heard) }
            }
        } catch {
            await serving(nil)
            throw error
        }
        await serving(nil)
    }

    private func itsSpace() async throws -> Space {
        try await Space.identified(by: space, on: actorSystem)
    }

    // MARK: What happens in a conversation, shown in its chat

    /// `event`, of its chat's conversation `conversationID`, shown in the chat: taken once it's
    /// there, when it must arrive, or once it's on its way. A chat that isn't its isn't followed.
    func show(_ event: OutboundEvent, in conversationID: ConversationID) async -> Told {
        guard conversationID.channel == channel else { return .unfollowed }
        guard let showing = shown(of: event) else { return .taken }
        switch await provider.show(showing, in: ChatID(rawValue: conversationID.externalAddress.rawValue)) {
        case .shown: return .taken
        case .missed: return .missed
        case .noSuchChat: return .unfollowed
        }
    }

    /// The answers its bots are writing, by the message each will be: what each answers, as its
    /// text said when it started.
    private var writing: [MessageID: AnswerID] = [:]

    /// What its chat shows of `event`: a bot's answer as far as it's written, under what it
    /// answers, as the answer's text said once, when it started; anything else as it is.
    private func shown(of event: OutboundEvent) -> Showing? {
        switch event {
        case .frame(_, let frame, let message, 0, .bot):
            switch frame {
            case .start(let header):
                writing[message] = header.about?.replyingTo.first.map(AnswerID.init)
                return nil
            case .chunk(let text):
                return writing[message].map { .preview($0, text: String(decoding: text, as: UTF8.self)) }
            case .end:
                return nil
            }
        case .said(let message):
            writing[message.id] = nil
        case .withdrawn(_, let message, _, _):
            writing[message] = nil
        default:
            break
        }
        return Showing(event)
    }

    /// Something of its own told to the chat `conversationID`: a command's answer, or a greeting.
    private func tell(_ text: String, buttons: [MessageAction] = [], in conversationID: ConversationID) async {
        _ = await provider.show(
            .notice(text, of: nil, buttons: buttons.map { ChatButton(label: $0.label, command: $0.command) }),
            in: ChatID(rawValue: conversationID.externalAddress.rawValue))
    }

    /// `conversation`, its chat `conversationID`'s, followed from now on by its integration: once
    /// since it started.
    private func join(_ conversation: Conversation, for conversationID: ConversationID) async throws {
        guard !joined.contains(conversationID) else { return }
        try await conversation.receive(Following.join, from: run)
        joined.insert(conversationID)
    }

    // MARK: What's heard in a chat, done in its conversation

    /// `heard`, in one of its chats: said in the chat's conversation by whoever said it, or done as
    /// the command it is. What it throws is shown in the chat by its platform.
    private func hear(_ heard: Heard) async throws {
        switch heard {
        case .message(let message):
            let conversationID = conversation(of: message.chat)
            try await keep(conversationID)
            let writer = try person(message.by)
            let space = try await itsSpace()
            let conversation = try await space.chat(conversationID, writtenBy: writer)
            try await join(conversation, for: conversationID)
            // Whoever the platform says it's said to is in it too.
            var to: Set<Participant> = []
            if case .users(let users) = message.to {
                for user in users {
                    let addressee = try person(user)
                    try await space.admitToChat(addressee, in: conversationID)
                    to.insert(.person(Person(addressee)))
                }
            }
            guard let through = run.id.virtualActorID else { throw ConversationActorError.notLasting }
            try await User.identified(by: writer, on: actorSystem).send(
                .message(
                    Said(
                        // Named as its platform names its answer: said again, it's the same, and
                        // what answers it finds it.
                        id: MessageID(rawValue: message.answer.rawValue),
                        channelMessageID: ChannelMessageID(rawValue: message.id.rawValue),
                        author: MessageAuthor(displayName: message.by.displayName, handle: message.by.handle),
                        text: message.text,
                        attachments: message.attachments.map {
                            Attachment(
                                id: AttachmentID(rawValue: $0.id), kind: $0.kind == .image ? .image : .file,
                                filename: $0.filename, mimeType: $0.mimeType)
                        },
                        at: message.at, to: to, through: through)),
                to: conversation)

        case .answered(let id, let answer, _, let by):
            // Its space decides whose answer counts: one that doesn't isn't the chat's to hear of.
            do {
                try await itsSpace().answer(id, answer, by: try person(by))
            } catch {
                logger.info("An answer wasn't taken", metadata: ["request": "\(id.rawValue)", "error": "\(error)"])
            }

        case .command(let name, let argument, let chat, let by):
            let conversationID = conversation(of: chat)
            try await keep(conversationID)
            try await command(name, argument ?? "", in: conversationID, by: try person(by))
        }
    }

    /// The command `name`, given in the chat `conversationID` by `person`, who's one of its people
    /// from then on: answered in the chat alone.
    private func command(
        _ name: String, _ argument: String, in conversationID: ConversationID, by person: TurgaiPeople.UserID
    ) async throws {
        switch name {
        case "start":
            return await tell(
                """
                Hi — I'm Turgai, an assistant running locally on this machine. \
                Send me a message to get started. Use /reset to clear this conversation, \
                /memory to inspect saved memory, /context for runtime diagnostics, /diagnose to \
                exercise every tool and report their health, /reminders to list one-shot reminders, \
                /tasks to list recurring tasks, /objects to see your objects, or /forget to clear \
                saved memory.
                """, in: conversationID)
        case "link":
            // Linking is set aside for now: a code said in a group links whoever enters it. Once it
            // isn't, this is what does it: `await link(LinkAsk(argument), by: person, in: conversationID)`.
            return
        case "memory": return try await memory(nil, of: person, shownIn: conversationID)
        case "forget": return try await memory(.forgetEverything, of: person, shownIn: conversationID)
        case "memory-on": return try await memory(.remember(.on), of: person, shownIn: conversationID)
        case "memory-off": return try await memory(.remember(.off), of: person, shownIn: conversationID)
        case "forget-fact":
            guard let fact = UUID(uuidString: argument) else { throw NotAFact(written: argument) }
            return try await memory(.forget(MemoryFactID(rawValue: fact)), of: person, shownIn: conversationID)
        default:
            break
        }
        let space = try await itsSpace()
        try await join(try await space.chat(conversationID, writtenBy: person), for: conversationID)
        let answer: CommandAnswer
        switch name {
        case "reset": return try await space.reset(conversationID, by: person)
        case "context": return try await space.showContext(of: nil, in: conversationID, for: person)
        case "diagnose": return try await space.showDiagnostics(of: nil, in: conversationID, for: person)
        case "reminders": answer = try await space.command(.reminders, in: conversationID, for: person)
        case "tasks": answer = try await space.command(.tasks, in: conversationID, for: person)
        case "pause-task":
            answer = try await space.command(.changeTask(.pause, name: argument), in: conversationID, for: person)
        case "unpause-task":
            answer = try await space.command(.changeTask(.resume, name: argument), in: conversationID, for: person)
        case "cancel-task":
            answer = try await space.command(.changeTask(.cancel, name: argument), in: conversationID, for: person)
        case "cancel-reminder":
            answer = try await space.command(.cancelReminder(name: argument), in: conversationID, for: person)
        case "objects": answer = try await space.command(.objects, in: conversationID, for: person)
        case "object": answer = try await space.command(.object(argument), in: conversationID, for: person)
        default: return
        }
        await tell(answer.text, buttons: answer.actions, in: conversationID)
    }

    /// `command`, given by `person`, done on what's remembered about them: then what's remembered,
    /// or what was forgotten, shown in the chat `conversationID` alone, where they asked. Without a
    /// command, what's remembered is only shown.
    private func memory(
        _ command: MemoryCommand?, of person: TurgaiPeople.UserID, shownIn conversationID: ConversationID
    ) async throws {
        let user = try await User.identified(by: person, on: actorSystem)
        if let command, case .forgot(let facts) = try await user.handle(command), command == .forgetEverything {
            return await tell(MemoryPresentation.forgotten(factCount: facts), in: conversationID)
        }
        let remembered = try await user.remembered()
        let remembering = try await user.currentRemembering()
        await tell(
            MemoryPresentation.text(remembered, remembering: remembering),
            buttons: MemoryPresentation.actions(for: remembered, remembering: remembering), in: conversationID)
    }

    /// `/link`, asked in the chat `conversationID` by `person`: answered in the chat alone.
    private func link(_ ask: LinkAsk, by person: TurgaiPeople.UserID, in conversationID: ConversationID) async {
        let reply: String
        do {
            switch ask {
            case .newCode:
                let code = try await linking.code(for: person)
                let minutes = Int(PersonLinking.codeLifetime / 60)
                reply = "Your link code: \(code). Enter it in Turgai on your Mac within \(minutes) minutes."
            case .code(let code):
                reply = "Linked: this is you, as \(Self.said(try await linking.link(person, using: code)))."
            case .notACode:
                reply = PersonLinkingError.codeDoesNotWork.description
            }
        } catch let error as PersonLinkingError {
            reply = error.description
        } catch {
            reply = "Couldn't link: \(error)"
        }
        await tell(reply, in: conversationID)
    }

    /// A linked person, as a reply names them.
    private static func said(_ person: TurgaiPeople.UserID) -> String {
        switch person {
        case .account: "your Turgai account"
        case .telegram(let id): "Telegram user \(id)"
        case .guest: "a guest"
        }
    }

    /// The chat `conversationID` is one of its integration's from now on, which a restart shows
    /// again: kept once since it started.
    private func keep(_ conversationID: ConversationID) async throws {
        guard !kept.contains(conversationID) else { return }
        try await talkedIn(conversationID)
        kept.insert(conversationID)
    }

    /// The conversation the chat `chat` is, in its integration's channel.
    private func conversation(of chat: ChatID) -> ConversationID {
        ConversationID(channel: channel, externalAddress: ExternalConversationAddress(chat.rawValue))
    }

    /// Who `user` is in Turgai: whoever writes on Telegram under that id.
    private func person(_ user: ChatUser) throws -> TurgaiPeople.UserID {
        guard let id = Int64(user.id) else { throw NotAChatUser(id: user.id) }
        return .telegram(id)
    }
}

/// Someone a platform names that isn't one of its users.
struct NotAChatUser: Error, CustomStringConvertible {
    let id: String

    var description: String { "\(id) isn't a user of this chat's platform" }
}

// MARK: A conversation's words, as a chat's

extension AnswerID {
    /// The answer a chat is shown for the message `message`: under the message's own id, which
    /// the chat named it by.
    init(_ message: MessageID) {
        self.init(rawValue: message.rawValue)
    }
}

extension Showing {
    /// What a chat shows of `event`, in its conversation: none for what isn't the chat's to show,
    /// as what people say, which is shown where they said it.
    init?(_ event: OutboundEvent) {
        switch event {
        case .said(let message):
            switch message.by {
            case .participant(.person):
                return nil
            case .object(let poster):
                self = .posted(by: poster.name, text: message.text)
            case .participant(.bot), .space:
                let answering = message.replyingTo.first.map(AnswerID.init)
                if let request = message.asking, !message.actions.isEmpty {
                    self = .asked(request)
                } else if let answering, message.actions.isEmpty {
                    self = .finished(answering, text: message.text)
                } else {
                    self = .notice(
                        message.text, of: answering,
                        buttons: message.actions.map { ChatButton(label: $0.label, command: $0.command) })
                }
            }
        case .withdrawn(_, _, let replyingTo, .bot):
            guard let answering = replyingTo.first else { return nil }
            self = .ended(AnswerID(answering))
        case .seen(_, let message, .bot):
            self = .seen(AnswerID(message))
        case .settled(_, let request, let answer, _):
            self = .answered(request, answer)
        case .closed(_, let request, let closing):
            self = .closed(request, closing)
        case .reset:
            self = .emptied
        case .frame, .withdrawn, .seen, .stopped, .joined, .left, .deleted:
            return nil
        }
    }
}
