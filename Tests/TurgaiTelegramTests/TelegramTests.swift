import Logging
import Testing
import TurgaiCalls
import TurgaiIntegrations

@testable import TurgaiTelegram

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

struct TelegramTests {
    @Test
    func aFilesTypeIsWhatTelegramSaysElseWhatItsPathSays() {
        #expect(TelegramAPIClient.contentType("image/png", ofFileAt: "photos/file_0.jpg") == "image/png")
        #expect(
            TelegramAPIClient.contentType("application/octet-stream", ofFileAt: "photos/file_0.jpg") == "image/jpeg")
        #expect(TelegramAPIClient.contentType(nil, ofFileAt: "documents/file_1.pdf") == "application/pdf")
        #expect(TelegramAPIClient.contentType(nil, ofFileAt: "documents/file_2") == nil)
    }

    /// Who a message is said to: no one in particular when it's to the bot, or names no one; whoever
    /// it mentions or replies to otherwise, by a username someone wrote under. A username no one
    /// wrote under is no one.
    @Test
    func aMessageIsSaidToWhoItMentionsOrRepliesTo() {
        let bot = TelegramUser(id: 1, isBot: true, firstName: "Turgai", username: "TurgaiBot")
        let ann = TelegramUser(id: 7, firstName: "Ann", username: "ann")
        let bob = TelegramUser(id: 8, firstName: "Bob", username: "bob")
        let group = TelegramChat(id: -100, type: "supergroup", title: "Family")
        func to(_ text: String, entities: [TelegramEntity]? = nil, replyingTo replied: TelegramUser? = nil)
            -> ChatMessage.Addressees?
        {
            let update = TelegramUpdate(
                updateID: 1,
                message: TelegramMessage(
                    messageID: 2, from: ann, chat: group, date: 100, text: text, entities: entities,
                    replyToMessage: replied.map { TelegramRepliedMessage(messageID: 1, from: $0) }))
            guard case .message(let message) = TelegramProvider.heard(for: update, bot: bot, usernames: ["bob": bob.id])
            else { return nil }
            return message.to
        }
        let toBob = ChatMessage.Addressees.users([ChatUser(id: "8", displayName: nil, handle: nil)])

        #expect(to("what's for dinner?") == .anyone)
        #expect(to("sure", replyingTo: bot) == .anyone)
        #expect(
            to("@TurgaiBot what's for dinner?", entities: [TelegramEntity(type: "mention", offset: 0, length: 10)])
                == .anyone)
        #expect(to("pasta?", replyingTo: bob) == toBob)
        #expect(to("@bob pasta?", entities: [TelegramEntity(type: "mention", offset: 0, length: 4)]) == toBob)
        #expect(
            to("Bob, pasta?", entities: [TelegramEntity(type: "text_mention", offset: 0, length: 3, user: bob)])
                == toBob)
        #expect(to("@cat pasta?", entities: [TelegramEntity(type: "mention", offset: 0, length: 4)]) == .anyone)
        #expect(
            to(
                "@TurgaiBot ask @bob",
                entities: [
                    TelegramEntity(type: "mention", offset: 0, length: 10),
                    TelegramEntity(type: "mention", offset: 15, length: 4),
                ]) == .anyone)
    }

    @Test
    func anAnswerButtonIsItsTappersAnswer() {
        let asker = TelegramUser(id: 7, firstName: "Kid")
        let tapper = TelegramUser(id: 8, firstName: "Parent")
        let chat = TelegramChat(id: 42)
        let request = Request.ID(UUID())
        func tap(_ answer: Request.Answer) -> Heard? {
            TelegramProvider.heard(
                for: TelegramUpdate(
                    updateID: 1,
                    callbackQuery: TelegramCallbackQuery(
                        id: "callback",
                        from: tapper,
                        message: TelegramMessage(messageID: 1, from: asker, chat: chat, date: 100, text: "Allow this?"),
                        data: TelegramAnswerButton.data(for: request, answer))
                ))
        }

        // Whoever taps answers; whoever the chat is integrated with decides whether it counts.
        let parent = ChatUser(id: "8", displayName: "Parent", handle: nil)
        for answer in [Request.Answer.once, .always, .everyone, .no] {
            #expect(tap(answer) == .answered(request, answer, in: ChatID(rawValue: "42"), by: parent))
        }
        // Data that isn't a button's is no answer.
        #expect(TelegramAnswerButton.answer(in: "turgai-access:sometimes:\(request)") == nil)
    }

    /// A command it was told of is handed over by its name, with what follows it, whoever's bot it
    /// names and however it's written; anything else that starts with a slash is something said.
    @Test
    func aCommandIsHandedOverByItsName() {
        let user = TelegramUser(id: 7, firstName: "John")
        let john = ChatUser(id: "7", displayName: "John", handle: nil)
        let chat = ChatID(rawValue: "42")
        func heard(_ text: String) -> Heard? {
            TelegramProvider.heard(
                for: TelegramUpdate(
                    updateID: 1,
                    message: TelegramMessage(messageID: 1, from: user, chat: TelegramChat(id: 42), date: 100, text: text)),
                commands: ["forget-fact", "memory-off", "start", "reset"])
        }

        #expect(
            heard("/forget-fact 5E8E4B9A-0000-4000-8000-000000000001")
                == .command(name: "forget-fact", argument: "5E8E4B9A-0000-4000-8000-000000000001", in: chat, by: john))
        #expect(heard("/memory-off") == .command(name: "memory-off", argument: nil, in: chat, by: john))
        #expect(heard("/start@turgai_bot") == .command(name: "start", argument: nil, in: chat, by: john))
        #expect(heard("/RESET extra") == .command(name: "reset", argument: "extra", in: chat, by: john))
        guard case .message(let message) = heard("/shrug whatever") else {
            Issue.record("a command no one knows is something said")
            return
        }
        #expect(message.text == "/shrug whatever")
    }

    /// What happens in its chats is handed over in order, a chat it isn't allowed in left out, and
    /// its place moves past every update, those for no one among them.
    @Test
    func itHandsOverWhatItHearsAndKeepsItsPlace() async throws {
        let chat = TelegramChat(id: 42)
        let user = TelegramUser(id: 7, firstName: "John", lastName: "Appleseed", username: "johnappleseed")
        func update(_ id: Int64, _ text: String, in chat: TelegramChat) -> TelegramUpdate {
            TelegramUpdate(
                updateID: id, message: TelegramMessage(messageID: id - 9, from: user, chat: chat, date: 90 + id, text: text))
        }
        let updates = [
            update(10, "/start@turgai_bot", in: chat), update(11, "hello Turgai", in: chat),
            update(12, "/RESET extra", in: chat), update(13, "ignored", in: TelegramChat(id: 999)),
            TelegramUpdate(updateID: 14),
        ]
        let recorder = TelegramCallRecorder(responses: [updates])
        let offsets = TelegramOffsetRecorder()
        let heard = HeardRecorder()
        let provider = TelegramProvider(
            client: makeClient(recorder: recorder), allowedChatIDs: [42], commands: ["start", "reset"],
            checkpoint: { await offsets.checkpoint($0) },
            configuration: TelegramProviderConfiguration(timeout: 1, retryDelay: .milliseconds(1)))
        let running = Task { try await provider.run { await heard.add($0) } }

        #expect(await eventually { await offsets.currentOffset == 15 })
        running.cancel()
        _ = await running.result

        let john = ChatUser(id: "7", displayName: "John Appleseed", handle: "johnappleseed")
        let all = await heard.all
        #expect(all.count == 3)
        #expect(all.first == .command(name: "start", argument: nil, in: ChatID(rawValue: "42"), by: john))
        if case .message(let message)? = all.dropFirst().first {
            #expect(message.text == "hello Turgai")
            #expect(message.by == john)
            #expect(message.id == ChatMessageID(rawValue: "2"))
            #expect(message.at == Date(timeIntervalSince1970: 101))
        } else {
            Issue.record("Expected the second thing heard to be a message")
        }
        #expect(all.last == .command(name: "reset", argument: "extra", in: ChatID(rawValue: "42"), by: john))
        #expect(await recorder.requestedOffsets.first! == nil)
    }

    /// Its place in Telegram's updates moves on only once what an update said was handled: while
    /// it's still being handled, nothing is kept.
    @Test
    func itsPlaceMovesOnOnlyPastWhatWasHandled() async throws {
        let recorder = TelegramCallRecorder(responses: [[said(5, "hi")]])
        let offsets = TelegramOffsetRecorder()
        let (handling, handled) = AsyncStream.makeStream(of: Void.self)
        let heard = HeardRecorder()
        let provider = TelegramProvider(
            client: makeClient(recorder: recorder), checkpoint: { await offsets.checkpoint($0) },
            configuration: TelegramProviderConfiguration(timeout: 1, retryDelay: .milliseconds(1)))
        let running = Task {
            try await provider.run {
                await heard.add($0)
                for await _ in handling { break }
            }
        }
        #expect(await eventually { await heard.all.count == 1 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(await offsets.currentOffset == nil)

        handled.yield()
        #expect(await eventually { await offsets.currentOffset == 6 })
        running.cancel()
        _ = await running.result
    }

    /// The same Telegram message given again, as after a stop between handling it and keeping the
    /// place, is the same message: it's handed over under the same answer, so whoever hears it says
    /// it once. Another message has another.
    @Test
    func aMessageGivenAgainIsTheSameMessage() async throws {
        let heard = HeardRecorder()
        let provider = TelegramProvider(client: makeClient(recorder: TelegramCallRecorder(responses: [])), checkpoint: { _ in })
        for update in [said(5, "plan dinner"), said(5, "plan dinner"), said(6, "and wine")] {
            try await provider.receive(update) { await heard.add($0) }
        }
        let answers = await heard.all.compactMap { heard -> AnswerID? in
            if case .message(let message) = heard { message.answer } else { nil }
        }
        #expect(answers.count == 3)
        #expect(answers[0] == answers[1])
        #expect(answers[0] != answers[2])
    }

    /// A message whose handling fails is said so in its chat, once, as a reply to it, and doesn't
    /// hold up what comes after it: the next is handed over, and its place moves past both.
    @Test
    func aMessageThatFailsDoesntHoldUpTheRest() async throws {
        struct CantBeHandled: Error, CustomStringConvertible {
            var description: String { "That can't be done here." }
        }
        let recorder = TelegramCallRecorder(responses: [[said(5, "can't be handled"), said(6, "fine")]])
        let offsets = TelegramOffsetRecorder()
        let heard = HeardRecorder()
        let provider = TelegramProvider(
            client: makeClient(recorder: recorder), checkpoint: { await offsets.checkpoint($0) },
            configuration: TelegramProviderConfiguration(timeout: 1, retryDelay: .milliseconds(1)))
        let running = Task {
            try await provider.run { happened in
                await heard.add(happened)
                if case .message(let message) = happened, message.text == "can't be handled" { throw CantBeHandled() }
            }
        }
        #expect(await eventually { await offsets.currentOffset == 7 })
        running.cancel()
        _ = await running.result

        #expect(await heard.all.count == 2)
        #expect(await recorder.sentMessages == ["That can't be done here."])
        #expect(await recorder.sentReplyMessageIDs == [50])
    }

    /// What must arrive is taken once it's sent: a reply Telegram refuses is missed, to be given
    /// again; and while it doesn't run, nothing gets there.
    @Test
    func aReplyThatIsntSentIsMissed() async throws {
        let recorder = TelegramCallRecorder(responses: [])
        let provider = TelegramProvider(
            client: makeClient(recorder: recorder), allowedChatIDs: [42], checkpoint: { _ in },
            configuration: TelegramProviderConfiguration(
                timeout: 1, retryDelay: .milliseconds(1),
                delivery: TelegramDeliveryConfiguration(minimumDraftInterval: .zero, sendBackoff: [])))
        let chat = ChatID(rawValue: "42")
        let answer = AnswerID()
        #expect(await provider.show(.finished(answer, text: "too early"), in: chat) == .missed)

        let running = Task { try await provider.run { _ in } }
        #expect(await eventually { await !recorder.requestedOffsets.isEmpty })
        #expect(await provider.show(.finished(answer, text: "done"), in: ChatID(rawValue: "999")) == .noSuchChat)
        #expect(await provider.show(.finished(answer, text: "done"), in: chat) == .shown)

        await recorder.failSends()
        #expect(await provider.show(.finished(answer, text: "lost"), in: chat) == .missed)
        running.cancel()
        _ = await running.result
        #expect(await recorder.sentMessages == ["done"])
    }

    /// Previews are shown as they can be, the newest only, and the answer itself still goes out
    /// after them.
    @Test
    func previewsDontHoldUpTheAnswer() async throws {
        let recorder = TelegramCallRecorder(responses: [])
        let provider = TelegramProvider(
            client: makeClient(recorder: recorder), checkpoint: { _ in },
            configuration: TelegramProviderConfiguration(
                timeout: 1, retryDelay: .milliseconds(1),
                delivery: TelegramDeliveryConfiguration(minimumDraftInterval: .zero)))
        let chat = ChatID(rawValue: "42")
        let running = Task { try await provider.run { _ in } }
        #expect(await eventually { await !recorder.requestedOffsets.isEmpty })
        // A message in a private chat, which shows the answer as it's written.
        try await provider.receive(said(5, "plan dinner")) { _ in }
        let answer = TelegramProvider.answer(toMessage: 50, in: 42)

        for text in ["Pa", "Past", "Pasta"] { #expect(await provider.show(.preview(answer, text: text), in: chat) == .shown) }
        #expect(await provider.show(.finished(answer, text: "Pasta."), in: chat) == .shown)
        running.cancel()
        _ = await running.result

        #expect(await recorder.sentMessages == ["Pasta."])
        #expect(await recorder.sentReplyMessageIDs == [50])
        let drafts = await recorder.sentDrafts
        #expect(drafts.count <= 3)
        #expect(drafts.allSatisfy { "Pasta".hasPrefix($0) })
    }

    @Test
    func updateIteratorRetriesPendingUpdateWithoutAdvancingProviderOffset() async throws {
        let update = TelegramUpdate(updateID: 42)
        let recorder = TelegramCallRecorder(responses: [[update]])
        let client = makeClient(recorder: recorder)
        var iterator = client.updates(
            startingAt: nil,
            timeout: 1,
            retryDelay: .milliseconds(1),
            logger: Logger(label: "test")
        ).makeAsyncIterator()

        let first = try await iterator.next()
        iterator.retryPendingUpdate()
        let retry = try await iterator.next()

        #expect(first == update)
        #expect(retry == update)
        #expect(await recorder.requestedOffsets == [nil])
    }

    @Test
    func updateIteratorDoesNotRetryAuthenticationFailures() async throws {
        let recorder = TelegramCallRecorder(responses: [])
        await recorder.failGetUpdates(with: .httpStatus(401))
        let client = makeClient(recorder: recorder)
        var iterator = client.updates(
            startingAt: nil,
            timeout: 1,
            retryDelay: .milliseconds(1),
            logger: Logger(label: "test")
        ).makeAsyncIterator()

        await #expect(throws: TelegramAPIError.httpStatus(401)) {
            _ = try await iterator.next()
        }

        #expect(await recorder.requestedOffsets == [nil])
    }

    @Test
    func itStopsWhenTelegramRejectsItsToken() async throws {
        let recorder = TelegramCallRecorder(responses: [])
        await recorder.failGetUpdates(with: .httpStatus(401))
        let provider = TelegramProvider(
            client: makeClient(recorder: recorder), checkpoint: { _ in },
            configuration: TelegramProviderConfiguration(timeout: 1, retryDelay: .milliseconds(1)))

        try await provider.run { _ in }

        #expect(await recorder.requestedOffsets == [nil])
    }

    @Test
    func anUpdateWithNoSenderSaysNothingHappened() {
        let update = TelegramUpdate(
            updateID: 1, message: TelegramMessage(messageID: 1, from: nil, chat: TelegramChat(id: 42), date: 100, text: "hello"))
        #expect(TelegramProvider.heard(for: update) == nil)
    }

    @Test
    func aPhotosFileIDIsKeptOpaqueWithoutDownloadingIt() async throws {
        let update = TelegramUpdate(
            updateID: 1,
            message: TelegramMessage(
                messageID: 1, from: TelegramUser(id: 7), chat: TelegramChat(id: 42), date: 100, text: nil,
                caption: "What is this?",
                photo: [
                    TelegramPhotoSize(fileID: "small", fileUniqueID: "small-unique", width: 100, height: 100, fileSize: 10),
                    TelegramPhotoSize(
                        fileID: "large", fileUniqueID: "large-unique", width: 1000, height: 1000, fileSize: 100),
                ]))
        guard case .message(let message) = TelegramProvider.heard(for: update) else {
            Issue.record("Expected an attachment message")
            return
        }
        #expect(message.text == "What is this?")
        #expect(message.id == ChatMessageID(rawValue: "1"))
        #expect(message.attachments == [ChatAttachment(id: "large", kind: .image, filename: nil, mimeType: "image/jpeg")])
    }

    @Test
    func anAnswerIsShownFromItsStartToItsEndAndSplitWhenLong() async throws {
        let recorder = TelegramCallRecorder(responses: [])
        let shower = TelegramShower(
            client: makeClient(recorder: recorder), maximumTextLength: 3,
            delivery: TelegramDeliveryConfiguration(minimumDraftInterval: .zero, minimumTypingActionInterval: .zero))
        let answer = AnswerID()
        await shower.showDrafts(true, in: 42)

        try await shower.show(.started(answer), in: 42)
        try await shower.show(.working(answer, .thinking), in: 42)
        try await shower.show(.phase(answer, .typing), in: 42)
        try await shower.show(.preview(answer, text: "ab"), in: 42)
        try await shower.show(.preview(answer, text: "abcdef"), in: 42)
        try await shower.show(.working(answer, .typing), in: 42)
        try await shower.show(.finished(answer, text: "abcdef"), in: 42)

        #expect(await recorder.sentActions == ["typing", "typing", "typing", "typing"])
        #expect(await recorder.sentDrafts == ["ab", "abc", "abc"])
        #expect(await recorder.sentDraftIDs.count == 3)
        #expect(await recorder.sentDraftIDs[0] == recorder.sentDraftIDs[1])
        #expect(await recorder.sentDraftIDs[1] == recorder.sentDraftIDs[2])
        #expect(await recorder.sentMessages == ["abc", "def"])
        #expect(await recorder.sentParseModes == [.html, .html])
    }

    @Test
    func aDraftsPrefixStaysStableAroundMarkdown() async throws {
        let recorder = TelegramCallRecorder(responses: [])
        let shower = TelegramShower(
            client: makeClient(recorder: recorder),
            delivery: TelegramDeliveryConfiguration(minimumDraftInterval: .zero, minimumTypingActionInterval: .zero))
        let answer = AnswerID()
        await shower.showDrafts(true, in: 42)

        try await shower.show(.preview(answer, text: "The **weather"), in: 42)
        try await shower.show(.preview(answer, text: "The **weather** is clear"), in: 42)

        #expect(await recorder.sentDrafts == ["The ", "The <b>weather</b> is clear"])
        #expect(await recorder.sentDraftIDs.count == 2)
        #expect(await recorder.sentDraftIDs[0] == recorder.sentDraftIDs[1])
    }

    @Test
    func anAnswerRepliesToTheMessageThatAskedForIt() async throws {
        let recorder = TelegramCallRecorder(responses: [])
        let shower = TelegramShower(
            client: makeClient(recorder: recorder),
            delivery: TelegramDeliveryConfiguration(minimumTypingActionInterval: .zero))
        let answer = AnswerID()

        try await shower.asked(answer, by: 123, in: 42, showingDrafts: true)
        // Seen as its conversation says the bot read it: the mark is on the message that asked.
        try await shower.show(.seen(answer), in: 42)
        try await shower.show(.started(answer), in: 42)
        try await shower.show(.phase(answer, .typing), in: 42)
        try await shower.show(.finished(answer, text: "done"), in: 42)

        #expect(await recorder.sentActions == ["typing", "typing"])
        #expect(await recorder.reactionMessageIDs == [123, 123, 123, 123])
        #expect(await recorder.sentReactions == [.seen, .thinking, .typing, nil])
        #expect(await recorder.sentMessages == ["done"])
        #expect(await recorder.sentReplyMessageIDs == [123])
    }

    /// A request is asked as one message, who asks and each thing asked for on its own line; once
    /// it's answered or closed, that message says how it ended, in place of its buttons.
    @Test
    func aRequestsMessageSaysHowItEnded() async throws {
        let recorder = TelegramCallRecorder(responses: [])
        let shower = TelegramShower(client: makeClient(recorder: recorder), delivery: TelegramDeliveryConfiguration())
        func request(_ urls: String...) -> Request.Asked {
            return Request.Asked(
                id: Request.ID(UUID()), actions: urls.map { Actions.http($0) }, by: .person(UserAddress("ann")),
                through: .bot("helper"), named: "Helper")
        }
        let (answered, closed) = (request("https://a.example/x", "https://b.example/y"), request("https://a.example/x"))
        try await shower.show(.asked(answered), in: 42)
        try await shower.show(.asked(closed), in: 42)
        #expect(
            await recorder.sentMessages == [
                "Helper asks to:\n• GET https://a.example/x\n• GET https://b.example/y",
                "Helper asks to:\n• GET https://a.example/x",
            ])

        try await shower.show(.answered(answered, .once), in: 42)
        try await shower.show(.closed(closed, .withdrawn), in: 42)
        #expect(
            await recorder.editedMessages == [
                "Helper asks to:\n• GET https://a.example/x\n• GET https://b.example/y\n\nAllowed once.",
                "Helper asks to:\n• GET https://a.example/x\n\nNo longer needed.",
            ])
        // Its message not known, as after a restart, how it ended is said by itself.
        try await shower.show(.answered(answered, .once), in: 42)
        #expect(await recorder.sentMessages.count == 3)
    }

    @Test
    func aRateLimitedDraftIsSurfaced() async throws {
        let recorder = TelegramCallRecorder(responses: [])
        await recorder.rateLimitNextDrafts(1)
        let shower = TelegramShower(
            client: makeClient(recorder: recorder),
            delivery: TelegramDeliveryConfiguration(minimumDraftInterval: .zero, fallbackRateLimitDelay: .milliseconds(1)))
        await shower.showDrafts(true, in: 42)

        await #expect(throws: TelegramAPIError.rateLimited(retryAfter: .milliseconds(1))) {
            try await shower.show(.preview(AnswerID(), text: "hello"), in: 42)
        }

        #expect(await recorder.draftAttempts == 1)
        #expect(await recorder.sentDrafts.isEmpty)
    }

    @Test
    func aFailureIsSentAsAMessage() async throws {
        let recorder = TelegramCallRecorder(responses: [])
        let shower = TelegramShower(client: makeClient(recorder: recorder))

        try await shower.show(.failed(AnswerID(), text: "Something went wrong."), in: 42)

        #expect(await recorder.sentMessages == ["Something went wrong."])
        #expect(await recorder.sentReplyMessageIDs == [nil])
    }

    @Test
    func apiClientRejectsEmptyToken() {
        #expect(throws: TelegramAPIConfigurationError.emptyToken) {
            try TelegramAPIClient.live(token: "")
        }
    }
}

/// Ann saying `text` in the private chat 42, as Telegram's update `id`: its message's id is ten
/// times that.
private func said(_ id: Int64, _ text: String) -> TelegramUpdate {
    TelegramUpdate(
        updateID: id,
        message: TelegramMessage(
            messageID: id * 10, from: TelegramUser(id: 7, firstName: "Ann"), chat: TelegramChat(id: 42), date: 100,
            text: text))
}

private actor HeardRecorder {
    private(set) var all: [Heard] = []

    func add(_ heard: Heard) {
        all.append(heard)
    }
}

private actor TelegramOffsetRecorder {
    private(set) var currentOffset: Int64?

    func checkpoint(_ value: Int64) {
        currentOffset = value
    }
}

private func makeClient(
    recorder: TelegramCallRecorder, administrators: [TelegramUser] = []
) -> TelegramAPIClient {
    TelegramAPIClient(
        getUpdates: { offset, timeout in
            try await recorder.getUpdates(offset: offset, timeout: timeout)
        },
        downloadFile: { fileID in
            await recorder.downloadFile(fileID: fileID)
        },
        sendChatAction: { _, action in
            await recorder.recordAction(action)
        },
        setMessageReaction: { chatID, messageID, reaction in
            await recorder.recordReaction(
                chatID: chatID,
                messageID: messageID,
                reaction: reaction
            )
        },
        sendMessageDraft: { _, draftID, text, parseMode in
            try await recorder.sendDraft(
                draftID: draftID,
                text: text,
                parseMode: parseMode
            )
        },
        sendMessage: { chatID, text, parseMode, replyParameters in
            try await recorder.sendMessage(
                chatID: chatID,
                text: text,
                parseMode: parseMode,
                replyParameters: replyParameters
            )
        },
        editMessageText: { _, _, text, parseMode in
            try await recorder.recordEdit(text, parseMode: parseMode)
        },
        getChatAdministrators: { _ in
            await recorder.askedForAdministrators()
            return administrators
        }
    )
}

private func eventually(
    timeout: Duration = .seconds(2),
    _ condition: @escaping @Sendable () async -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}

private actor TelegramCallRecorder {
    private var responses: [[TelegramUpdate]]
    private var getUpdatesError: TelegramAPIError?
    private var draftsSupported = true
    private var rateLimitedDrafts = 0
    private(set) var draftAttempts = 0
    private(set) var administratorRequests = 0
    private(set) var requestedOffsets: [Int64?] = []
    private(set) var requestedFileIDs: [String] = []
    private(set) var sentActions: [String] = []
    private(set) var sentReactions: [TelegramReaction?] = []
    private(set) var reactionMessageIDs: [Int64] = []
    private(set) var sentMessages: [String] = []
    private(set) var sentReplyMessageIDs: [Int64?] = []
    private(set) var editedMessages: [String] = []
    private(set) var sentDrafts: [String] = []
    private(set) var sentDraftIDs: [Int64] = []
    private(set) var sentParseModes: [TelegramParseMode?] = []
    private(set) var draftParseModes: [TelegramParseMode?] = []
    private(set) var editedParseModes: [TelegramParseMode?] = []

    init(responses: [[TelegramUpdate]]) {
        self.responses = responses
    }

    func failGetUpdates(with error: TelegramAPIError) {
        getUpdatesError = error
    }

    func setDraftsSupported(_ supported: Bool) {
        draftsSupported = supported
    }

    func rateLimitNextDrafts(_ count: Int) {
        rateLimitedDrafts = max(0, count)
    }

    func getUpdates(offset: Int64?, timeout: Int) async throws -> [TelegramUpdate] {
        requestedOffsets.append(offset)
        if let getUpdatesError {
            throw getUpdatesError
        }
        if !responses.isEmpty {
            return responses.removeFirst()
        }
        try await Task.sleep(for: .seconds(60))
        return []
    }

    func downloadFile(fileID: String) -> TelegramFileData {
        requestedFileIDs.append(fileID)
        return TelegramFileData(
            body: Data("file:\(fileID)".utf8),
            contentType: "application/octet-stream"
        )
    }

    func recordAction(_ action: String) {
        sentActions.append(action)
    }

    func recordReaction(chatID: Int64, messageID: Int64, reaction: TelegramReaction?) {
        #expect(chatID == 42)
        reactionMessageIDs.append(messageID)
        sentReactions.append(reaction)
    }

    func sendDraft(
        draftID: Int64,
        text: String,
        parseMode: TelegramParseMode?
    ) throws {
        draftAttempts += 1
        draftParseModes.append(parseMode)
        if rateLimitedDrafts > 0 {
            rateLimitedDrafts -= 1
            throw TelegramAPIError.rateLimited(retryAfter: .milliseconds(1))
        }
        guard draftsSupported else {
            throw TelegramAPIError.api(code: 400, message: "Bad Request: drafts are not supported")
        }
        sentDraftIDs.append(draftID)
        sentDrafts.append(text)
    }

    func askedForAdministrators() {
        administratorRequests += 1
    }

    private var sendsFail = false

    /// From now on, Telegram refuses every message.
    func failSends() {
        sendsFail = true
    }

    func sendMessage(
        chatID: Int64,
        text: String,
        parseMode: TelegramParseMode?,
        replyParameters: TelegramReplyParameters?
    ) throws -> TelegramMessage {
        if sendsFail { throw TelegramAPIError.api(code: 500, message: "Internal Server Error") }
        sentMessages.append(text)
        sentParseModes.append(parseMode)
        sentReplyMessageIDs.append(replyParameters?.messageID)
        return TelegramMessage(
            messageID: Int64(sentMessages.count),
            from: nil,
            chat: TelegramChat(id: chatID),
            date: 0,
            text: text
        )
    }

    /// The next N edits are applied (recorded) but report a failure, as if
    /// Telegram's response got lost in transit.
    private var lostEditResponses = 0

    func loseNextEditResponses(_ count: Int) {
        lostEditResponses = count
    }

    func recordEdit(_ text: String, parseMode: TelegramParseMode?) throws {
        editedMessages.append(text)
        editedParseModes.append(parseMode)
        if lostEditResponses > 0 {
            lostEditResponses -= 1
            throw TelegramAPIError.api(code: 500, message: "Internal Server Error")
        }
    }

    /// What the chat currently shows: the latest placeholder edit, or the
    /// initial placeholder send if it has never been edited.
    var visibleText: String? {
        editedMessages.last ?? sentMessages.last
    }
}
