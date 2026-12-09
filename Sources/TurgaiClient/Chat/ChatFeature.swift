import ComposableArchitecture
import Foundation
import OSLog
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The open conversation, over the app's one connection: its history, live turns, and sending; and
/// what the connection says about the person's other conversations, passed on.
/// What the chat does that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "chat")

@Reducer
package struct ChatFeature {
    package init() {}

    package enum Connection: Equatable, Sendable {
        case connecting
        /// Open, answered by its bot: none once the bot has left it.
        case connected(botID: BotID?)
        /// The socket closed, and why; the feature reconnects shortly.
        case disconnected(why: String)
    }

    /// The composer's one button.
    package enum ComposerButton: Equatable {
        case send
        case stop
    }

    /// A spoken conversation in the open one: not held, starting, held, or why it isn't.
    package enum Call: Equatable, Sendable {
        case off
        /// Asking for the microphone, and getting what hears ready.
        case starting
        /// Held: what's being said now, so far, or nothing while no one speaks.
        case on(hearing: String)
        /// It couldn't be held, or ended by itself, and why.
        case failed(String)

        /// Whether one is held, or being started.
        package var isHeld: Bool {
            switch self {
            case .starting, .on: true
            case .off, .failed: false
            }
        }
    }

    /// What the bot is doing in the current turn.
    package struct Turn: Equatable, Sendable {
        package var phase: ConversationPhase?
        /// Tool or provider narration, such as the tool being used.
        package var activity: String?
        /// The reply so far, while it's typed.
        package var partial: ReplySoFar?
    }

    /// What was said in a conversation, as it was told, and when that was: what its times are said
    /// against.
    package struct History: Equatable {
        package var messages: [Message]
        package var today: Date

        package init(messages: [Message], today: Date) {
            self.messages = messages
            self.today = today
        }
    }

    /// The conversation shown: what was said in it, once it's told, or why it couldn't be opened;
    /// who's in it, and what's going on in it now.
    package struct OpenConversation: Equatable {
        package let id: ConversationID
        package var history: Screen<History> = .loading
        /// Who's in it: its agent and its people.
        package var participants: [ParticipantSummary] = []
        /// The people in its space: who `@` can bring in.
        package var spacePeople: [SpacePerson] = []
        /// The id of the person this app is, as the conversation says: their own messages are theirs.
        package var you: String?
        /// Sent, but not yet accepted by the conversation.
        package var pending: [SendMessageRequest] = []
        package var turn: Turn?
        /// What went wrong in it last, as its banner says.
        package var error: ChatError?

        package init(id: ConversationID) {
            self.id = id
        }

        package var messages: [Message] { history.loaded?.messages ?? [] }
    }

    /// What the conversation's pane shows.
    package enum Pane: Equatable {
        /// No conversation is open.
        case nothingOpen
        /// One is opening: what was said in it isn't told yet.
        case opening
        /// It couldn't be opened, and why.
        case refused(ScreenFailure)
        /// Nothing's been said in it yet.
        case empty
        case messages
    }

    @ObservableState
    package struct State: Equatable {
        package var connection = Connection.connecting
        /// The space it's in, as it was when it was opened, and as it's changed since.
        package var space: SpaceSummary?
        /// The conversation it shows: none until the window opens one.
        package var open: OpenConversation?
        /// What the agent did for one of its replies, shown beside it: none while none is.
        @Presents package var turnDetails: TurnDetails.State?
        /// The spoken conversation in it, while one is held.
        package var call = Call.off
        /// The person's preferences: what speaking over the bot does in a call is among them.
        @SharedReader(.preferences) package var preferences
        /// The main language they talk with bots in, on this device: none for the device's own.
        @SharedReader(.mainLanguage) package var mainLanguage
        /// What's typed to say in it.
        package var draft = ""
        /// Whether the message field has the keyboard: it does as a conversation is brought up, ready
        /// to say something in it, and keeps it from one conversation to the next.
        package var composerFocused = false
        /// Where the cursor is in the draft, or what's selected: none until the field says, or
        /// after the draft is changed here.
        package var draftSelection: TextSelection?
        /// Who the draft is said to, as picked from `@`'s suggestions: none for no one in particular.
        package var to: [ParticipantSummary] = []
        /// The suggestion ↑ or ↓ last marked: none until one does.
        package var marked: ParticipantSummary?

        /// The conversation's pane: nothing, a moment while it opens, why it couldn't, that nothing's
        /// said in it yet, or what's said.
        package var pane: Pane {
            switch open?.history {
            case nil: .nothingOpen
            case .loading?: .opening
            case .failed(let failure)?: .refused(failure)
            case .loaded(let history)? where history.messages.isEmpty && typing == nil && sending.isEmpty: .empty
            case .loaded?: .messages
            }
        }

        private var messages: [Message] { open?.messages ?? [] }
        private var participants: [ParticipantSummary] { open?.participants ?? [] }
        private var you: String? { open?.you }
        private var turn: Turn? { open?.turn }
        /// When its messages last changed: what their times are said against.
        private var today: Date { open?.history.loaded?.today ?? .distantPast }

        /// What went wrong in the open conversation last.
        package var error: ChatError? { open?.error }

        // As seamless-llms' conversation keeps them: what was said, then the reply being typed on
        // its own, then what's still sending, each read by its own part of the list, so a word
        // typed redraws only the reply it's in.

        /// What was said, each saying when, and who said it while more than one person is in it, or
        /// has said something in it. What an object posted always says which object, and has no
        /// turn to open.
        package var said: [ShownMessage] {
            messages.map { message in
                let whose = whose(message)
                let posted = message.author?.kind == .object
                return shown(
                    message.id, whose: whose, text: message.text,
                    name: posted
                        ? message.author?.name : named ? (whose == .yours ? "You" : message.author?.name) : nil,
                    when: Self.when(message.at, today: today), at: message.at, delivery: .said,
                    hasTurn: whose == .agent && !posted)
            }
        }

        /// Everything shown, in runs, as people read a conversation: a message right after one from the
        /// same sender, said within a few minutes of it, continues that run, and isn't captioned again.
        package var listed: [ListedMessage] {
            let all = said + (typing.map { [$0] } ?? []) + sending
            return all.indices.map { index in
                ListedMessage(shown: all[index], startsRun: index == 0 || !all[index].continues(all[index - 1]))
            }
        }

        /// The reply being typed, until it's said.
        package var typing: ShownMessage? {
            turn?.partial.flatMap { typed in
                messages.contains { $0.id == typed.id }
                    ? nil
                    : shown(
                        typed.id, whose: .agent, text: typed.text, name: named ? typed.author?.name : nil,
                        when: "typing…", at: nil, delivery: .said)
            }
        }

        /// What you've sent that isn't taken yet.
        package var sending: [ShownMessage] {
            (open?.pending ?? []).filter { request in !messages.contains { $0.id == request.id } }.map { request in
                shown(
                    request.id, whose: .yours, text: request.text, name: named ? "You" : nil, when: "sending…",
                    at: nil, delivery: .sending)
            }
        }

        /// Whether a message says who said it: while more than one person is in it, or someone else
        /// has said something in it.
        private var named: Bool {
            participants.filter { $0.kind == .person }.count > 1 || messages.contains { whose($0) == .someoneElse }
        }

        /// Whose `message` is, as it's drawn.
        private func whose(_ message: Message) -> Whose {
            switch (message.role, message.author) {
            case (.assistant, _): .agent
            case (.user, let author?) where author.kind == .person && author.id != you: .someoneElse
            case (.user, _): .yours
            }
        }

        /// The message `id`: a reply of the agent's has the turn that made it, to open.
        private func shown(
            _ id: MessageID, whose: Whose, text: String, name: String?, when: String, at: Date?,
            delivery: Delivery, hasTurn: Bool? = nil
        ) -> ShownMessage {
            let caption = ((name.map { [$0] } ?? []) + [when]).joined(separator: " · ")
            return ShownMessage(
                id: id, whose: whose, name: name, at: at, text: text, caption: caption, delivery: delivery,
                hasTurn: hasTurn ?? (whose == .agent),
                showsTurn: turnDetails?.reply == id)
        }

        /// When `at` was, as a caption says it on `today`: its time that day, its weekday and time in
        /// the six days before, its date and time before that.
        package static func when(_ at: Date, today: Date) -> String {
            let calendar = Calendar.current
            let day = calendar.startOfDay(for: at)
            switch calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: today)).day {
            case 0:
                return at.formatted(date: .omitted, time: .shortened)
            case let days? where (1...6).contains(days):
                return at.formatted(.dateTime.weekday(.abbreviated).hour().minute())
            default:
                return at.formatted(.dateTime.day().month(.abbreviated).hour().minute())
            }
        }

        /// Whether a reply is being worked on now, which can be stopped.
        package var isReplying: Bool { turn != nil }

        /// What the composer's button does: stop the reply being worked on while nothing new is
        /// typed; otherwise send, a message sent meanwhile waiting its turn.
        package var composerButton: ComposerButton { isReplying && !canSend ? .stop : .send }

        /// What the agent is doing before its reply is typed: none while no turn runs, or once its
        /// reply shows.
        package var working: String? {
            guard let turn, turn.partial == nil else { return nil }
            return turn.activity ?? (turn.phase == .typing ? "Typing…" : "Thinking…")
        }

        /// Who's in it, as the line under its name says them: you first, as You, then the others.
        package var participantsLine: String {
            let others = participants.filter { $0.id != you }.map(\.name)
            return ((participants.contains { $0.id == you } ? ["You"] : []) + others).joined(separator: ", ")
        }

        /// What's wrong with the connection, while something is: none while it's connected.
        package var integrationNotice: String? {
            switch connection {
            case .connected: nil
            case .connecting: "Connecting…"
            case .disconnected: "Reconnecting…"
            }
        }

        /// What's under the messages: the composer, or, once its space is archived, that nothing new
        /// is said in it; nothing while no conversation is open, or the one asked for can't be.
        package var writing: Writing? {
            switch pane {
            case .nothingOpen, .refused: nil
            case .opening, .empty, .messages:
                space?.status == .archived
                    ? .closed("This space is archived: its conversations can be read, and nothing new is said in them.")
                    : .composer
            }
        }

        /// There's a connection to say something on, and a conversation that's open.
        package var canSay: Bool {
            guard case .connected = connection, open?.history.loaded != nil else { return false }
            return true
        }

        /// Something's typed, and it can be said.
        package var canSend: Bool {
            canSay && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        /// The suggestion Return or Tab picks: the one marked, while it's still suggested, or else
        /// the first; none while `@` suggests no one.
        package var picked: ParticipantSummary? {
            suggestions.first { $0 == marked } ?? suggestions.first
        }

        /// Whether the arrow keys and Tab go to the suggestions: while one's there to pick.
        package var keysPickSuggestions: Bool { picked != nil }

        /// Who the `@` being typed could be, whose name starts with what's typed after it: the
        /// participants but you, then the people in its space who aren't in it, whom mentioning
        /// brings in.
        package var suggestions: [ParticipantSummary] {
            guard let typed = typedMention?.dropFirst().lowercased() else { return [] }
            let inIt = Set(participants.map(\.id))
            let outside = (open?.spacePeople ?? []).filter { !inIt.contains($0.id) && $0.id != you }
                .map { ParticipantSummary(kind: .person, id: $0.id, name: $0.name) }
            return (participants.filter { $0.id != you } + outside).filter { $0.name.lowercased().hasPrefix(typed) }
        }

        /// The suggestions as they're shown: the one Return picks marked, and who'd join by it.
        package var shownSuggestions: [ShownSuggestion] {
            let inIt = Set(participants.map(\.id))
            return suggestions.map {
                ShownSuggestion(participant: $0, isPicked: $0 == picked, joins: !inIt.contains($0.id))
            }
        }

        /// The `@` the draft ends in, with what's typed after it: none when it doesn't end in one.
        fileprivate var typedMention: Substring? {
            guard let at = draft.lastIndex(of: "@"),
                at == draft.startIndex || draft[draft.index(before: at)].isWhitespace
            else { return nil }
            let typed = draft[at...]
            return typed.contains(where: \.isNewline) ? nil : typed
        }
    }

    package enum Action: BindableAction, ViewAction {
        case binding(BindingAction<State>)
        /// The app's one connection opened, as whoever's signed in.
        case connect
        /// Show `id`, a conversation of `space`, instead of the conversation shown before.
        case open(ConversationID, in: SpaceSummary)
        /// Show no conversation, in `space`, which has none to show.
        case close(in: SpaceSummary)
        /// A space is as `space` says now.
        case spaceChanged(SpaceSummary)
        /// Who's in the conversation, as it was read for it.
        case participantsLoaded(ConversationID, [ParticipantSummary])
        /// The people in its space, as they were read for the conversation.
        case spacePeopleLoaded(ConversationID, [SpacePerson])
        /// What the agent did for a reply, shown beside it.
        case turnDetails(PresentationAction<TurnDetails.Action>)
        case disconnect
        /// The conversation is on top now, as they asked for it: its field has the keyboard, in the
        /// same change, which is when SwiftUI moves focus along with it.
        case broughtUp
        /// The conversation is out of sight: its field has no keyboard.
        case putAway
        case received(LiveEvent)
        case closed(why: String)
        case sendFailed(SendMessageRequest)
        /// The call started: it hears.
        case callStarted
        /// Something happened in the call.
        case callEvent(CallEvent)
        /// The call is over: by itself, with why, when it failed.
        case callEnded(why: String?)
        /// Stopping wasn't done, and why.
        case stopFailed(Failure)
        case view(View)
        case delegate(Delegate)

        package enum Delegate: Equatable {
            /// A new conversation, asked for from the chat: the sidebar starts it.
            case newConversation
        }

        @CasePathable
        package enum View {
            /// ＋ in its toolbar: a new conversation.
            case newConversationTapped
            /// ⓘ beside a reply: its turn opens, and its steps are read.
            case turnTapped(MessageID)
            /// `participant` was picked from `@`'s suggestions: the draft is said to them.
            case mentioned(ParticipantSummary)
            /// Return in the message field: picks the suggestion marked while `@` suggests someone,
            /// sends the draft otherwise.
            case submitted
            /// Shift-Return in the message field: a new line where the cursor is, instead of what's
            /// selected.
            case newLineTyped
            /// ↑ or ↓ while `@` suggests someone: the mark moves `step` suggestions, round the list.
            case markMoved(by: Int)
            case sendTapped
            /// The call's button: it starts one, or ends the one held.
            case callTapped
            /// Stop the reply being worked on; what's been said stays.
            case stopTapped
        }
    }

    private enum CancelID {
        case socket
        case call
    }

    @Dependency(\.chat) package var chat
    @Dependency(\.server) package var server
    @Dependency(\.voice) package var voice
    @Dependency(\.continuousClock) package var clock
    @Dependency(\.date.now) package var now
    @Dependency(\.uuid) package var uuid

    package var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce(update)
            .ifLet(\.$turnDetails, action: \.turnDetails) { TurnDetails() }
    }

    /// What each action does to the chat, and the work it starts.
    /// What the person did in the conversation's view.
    private func viewed(_ action: Action.View, _ state: inout State) -> Effect<Action> {
        switch action {
        case .turnTapped(let id):
            guard let space = state.space?.id, let conversation = state.open?.id else { return .none }
            state.turnDetails = TurnDetails.State(space: space, conversation: conversation, reply: id)
            return .send(.turnDetails(.presented(.load)))

        case .newConversationTapped:
            return .send(.delegate(.newConversation))

        case .mentioned(let participant):
            mention(participant, in: &state)
            return .none

        case .submitted:
            guard let picked = state.picked else { return send(&state) }
            mention(picked, in: &state)
            return .none

        case .newLineTyped:
            let end = state.draft.endIndex
            let range =
                if case .selection(let range)? = state.draftSelection?.indices, range.upperBound <= end {
                    range
                } else {
                    end..<end
                }
            let before = state.draft.distance(from: state.draft.startIndex, to: range.lowerBound)
            state.draft.replaceSubrange(range, with: "\n")
            state.draftSelection = TextSelection(
                insertionPoint: state.draft.index(state.draft.startIndex, offsetBy: before + 1))
            return .none

        case .sendTapped:
            return send(&state)

        case .callTapped:
            guard !state.call.isHeld else { return endCall(&state) }
            guard state.canSay, let conversation = state.open?.id else { return .none }
            state.call = .starting
            // Cutting in, until they choose otherwise, and in their main language on this device.
            let settings = CallSettings(
                speakingOver: state.preferences.speakingOver ?? .interrupts, language: state.mainLanguage)
            return .run { send in
                do {
                    let events = try await voice.start(conversation, settings)
                    await send(.callStarted)
                    for try await event in events { await send(.callEvent(event)) }
                    await send(.callEnded(why: nil))
                } catch is CancellationError {
                    // Ended by whoever held it.
                } catch {
                    await send(.callEnded(why: String(describing: error)))
                }
            }
            .cancellable(id: CancelID.call, cancelInFlight: true)

        case .stopTapped:
            guard state.composerButton == .stop, let id = state.open?.id, let space = state.space?.id else {
                return .none
            }
            return .run { send in
                do {
                    try await chat.perform(.stopConversation(id, of: space))
                } catch {
                    await send(.stopFailed(Failure(error)))
                }
            }

        case .markMoved(let step):
            let suggestions = state.suggestions
            guard let picked = state.picked, let at = suggestions.firstIndex(of: picked) else { return .none }
            state.marked = suggestions[(at + step + suggestions.count) % suggestions.count]
            return .none
        }
    }

    private func update(_ state: inout State, _ action: Action) -> Effect<Action> {
        switch action {
        case .binding:
            return .none

        case .connect:
            state.connection = .connecting
            return .run { send in
                let why: String
                do {
                    // A connection made again shows what was shown before: the connection remembers it.
                    let events = await chat.connect()
                    for try await event in events {
                        await send(.received(event))
                    }
                    why = "The server closed the connection."
                } catch is SessionRefused {
                    // Not connected again: who's signed in let it go, and the app asks them to again.
                    return
                } catch is NotSignedIn {
                    return
                } catch {
                    why = error.localizedDescription
                }
                await send(.closed(why: why))
                // Reconnect after a pause, unless cancelled by `.disconnect`.
                try await clock.sleep(for: .seconds(2))
                await send(.connect)
            }
            .cancellable(id: CancelID.socket, cancelInFlight: true)

        case .disconnect:
            let call = endingCall(in: state)
            state = State()
            return .merge(
                .cancel(id: CancelID.socket),
                .run { _ in await chat.disconnect() },
                call
            )

        case .broughtUp:
            state.composerFocused = true
            return .none

        case .putAway:
            state.composerFocused = false
            return .none

        case .closed(let why):
            state.connection = .disconnected(why: why)
            state.open?.turn = nil
            return .none

        case .open(let id, let space):
            guard id != state.open?.id else { return .none }
            // A call is held in one conversation: it ends as another is opened.
            let call = endingCall(in: state)
            state = State(
                connection: state.connection, space: space, open: OpenConversation(id: id),
                composerFocused: state.composerFocused)
            return .merge(
                call,
                .run { _ in
                    // Sent as the connection opens, while it's opening; with none yet, the connection
                    // made next shows it.
                    do {
                        try await chat.send(.open(spaceID: space.id, conversationID: id))
                    } catch {
                        log.info("Opened once there's a connection: \(error, privacy: .public)")
                    }
                },
                loadParticipants(of: id, in: space.id),
                loadSpacePeople(of: space, for: id)
            )

        case .close(let space):
            let call = endingCall(in: state)
            state = State(connection: state.connection, space: space)
            return call

        case .spaceChanged(let space):
            guard state.space?.id == space.id else { return .none }
            state.space = space
            return .none

        case .participantsLoaded(let conversation, let participants):
            guard state.open?.id == conversation else { return .none }
            state.open?.participants = participants
            return .none

        case .spacePeopleLoaded(let conversation, let people):
            guard state.open?.id == conversation else { return .none }
            state.open?.spacePeople = people
            return .none

        case .view(let action):
            return viewed(action, &state)

        case .turnDetails, .delegate:
            return .none

        case .received(let event):
            switch event.payload {
            case .conversationJoined, .conversationSaid, .conversationTitled, .conversationLeft,
                .conversationDeleted, .spaces, .conversations, .spaceJoined, .spaceListed, .spaceLeft, .memory,
                .preferences, .objects, .pages,
                .page, .pageFailed, .pageRemoved, .tasks, .taskKept, .taskEnded, .requests:
                // What the sidebar, the profile, the objects, the pages and the preferences hear for
                // themselves.
                return .none
            case .reply:
                // The client hands replies to what pushed them: none comes here.
                return .none
            default:
                // Only the shown conversation's: one shown before may still be heard a moment.
                guard event.conversationID == nil || event.conversationID == state.open?.id else {
                    return .none
                }
                // A message of yours that brought someone in: who's in it is read again.
                let broughtIn = Self.bringsIn(event.payload, in: state)
                apply(event.payload, to: &state)
                guard broughtIn, let id = state.open?.id, let space = state.space?.id else { return .none }
                return loadParticipants(of: id, in: space)
            }

        case .stopFailed(let failure):
            state.open?.error = Self.notDone("It wasn't stopped", failure)
            return .none

        case .callStarted:
            if case .starting = state.call { state.call = .on(hearing: "") }
            return .none

        case .callEvent(let event):
            guard state.call.isHeld else { return .none }
            switch event {
            case .hearing(let text):
                state.call = .on(hearing: text)
                return .none
            }

        case .callEnded(let why):
            state.call = why.map(Call.failed) ?? .off
            return .merge(.cancel(id: CancelID.call), .run { _ in await voice.end() })

        case .sendFailed(let request):
            guard state.open?.pending.contains(where: { $0.id == request.id }) == true else { return .none }
            state.open?.pending.removeAll { $0.id == request.id }
            if state.draft.isEmpty {
                state.draft = request.text
                state.draftSelection = nil
            }
            state.open?.error = ChatError(
                code: "send_failed", message: "That message didn't go through. Try again.")
            return .none
        }
    }

    /// Why something asked of it wasn't done, as the window's banner says it.
    private static func notDone(_ what: String, _ failure: Failure) -> ChatError {
        switch failure {
        case .disconnected:
            ChatError(code: "disconnected", message: "\(what): the connection dropped. Try again once it's back.")
        case .screen(.refused(let refused)): refused
        case .screen(let failure): ChatError(code: "unreadable", message: "\(what): \(failure.words)")
        }
    }

    /// What's typed after `@` becomes `participant`'s name, and the draft is said to them.
    private func mention(_ participant: ParticipantSummary, in state: inout State) {
        if let typed = state.typedMention { state.draft.removeSubrange(typed.startIndex...) }
        state.draft += "@\(participant.name) "
        state.draftSelection = nil
        if !state.to.contains(participant) { state.to.append(participant) }
        state.marked = nil
    }

    /// The draft, sent to whoever was picked from `@`'s suggestions and whose name is still in it.
    private func send(_ state: inout State) -> Effect<Action> {
        guard state.canSend else { return .none }
        let text = state.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let to = state.to.filter { text.contains("@\($0.name)") }
            .map { ParticipantRef(kind: $0.kind, id: $0.id) }
        state.draft = ""
        state.draftSelection = nil
        state.to = []
        return say(text, to: to, &state)
    }

    /// The call held, ended as whoever holds it asks.
    private func endCall(_ state: inout State) -> Effect<Action> {
        state.call = .off
        return .merge(.cancel(id: CancelID.call), .run { _ in await voice.end() })
    }

    /// The call held in `state`, ended as its conversation is left: nothing when none is.
    private func endingCall(in state: State) -> Effect<Action> {
        guard state.call.isHeld else { return .none }
        return .merge(.cancel(id: CancelID.call), .run { _ in await voice.end() })
    }

    /// `text` said in the open conversation, to `to`, while it can be said in.
    private func say(_ text: String, to: [ParticipantRef], _ state: inout State) -> Effect<Action> {
        guard state.canSay else { return .none }
        // The client-generated ID lets the conversation reject a duplicated delivery.
        let request = SendMessageRequest(id: MessageID(rawValue: uuid()), text: text, to: to)
        state.open?.error = nil
        state.open?.pending.append(request)
        return .run { send in
            do {
                try await chat.send(.message(request))
            } catch {
                await send(.sendFailed(request))
            }
        }
    }

    /// Whether `payload` takes one of your pending messages that mentions someone not in it yet.
    private static func bringsIn(_ payload: LiveEvent.Payload, in state: State) -> Bool {
        guard case .messageAccepted(_, _, let message) = payload,
            let request = state.open?.pending.first(where: { $0.id == message.id })
        else { return false }
        let inIt = Set((state.open?.participants ?? []).map(\.id))
        return request.to.contains { $0.kind == .person && !inIt.contains($0.id) }
    }

    /// The people in `space`, as whoever's signed in sees them.
    private func loadSpacePeople(of space: SpaceSummary, for conversation: ConversationID) -> Effect<Action> {
        .run { send in
            // Unread, `@` suggests no one from the space until the conversation is opened again.
            do {
                await send(.spacePeopleLoaded(conversation, try await server.people(space.id)))
            } catch {
                log.info("The space's people not read: \(error, privacy: .public)")
            }
        }
    }

    /// Who's in the conversation `id` of `space`, as whoever's signed in sees them.
    private func loadParticipants(of id: ConversationID, in space: SpaceID) -> Effect<Action> {
        .run { send in
            // Unread, it names no one until it's opened again.
            do {
                await send(.participantsLoaded(id, try await server.participants(space, id)))
            } catch {
                log.info("Who's in it not read: \(error, privacy: .public)")
            }
        }
    }

    private func apply(_ payload: LiveEvent.Payload, to state: inout State) {
        guard var open = state.open else { return }
        switch payload {
        case .ready(_, let botID, let status, let you):
            state.connection = .connected(botID: botID)
            open.you = you
            open.turn = status == .running ? Turn() : nil
        case .history(_, let messages):
            open.history = .loaded(History(messages: messages, today: now))
            // Taken while the connection was away: it's said now.
            open.pending.removeAll { request in messages.contains { $0.id == request.id } }
        case .messageAccepted(_, _, let message):
            open.pending.removeAll { $0.id == message.id }
            append(message, to: &open)
        case .turnStarted:
            open.turn = Turn()
        case .turnPhase(_, _, let phase):
            open.turn = Turn(phase: phase, activity: open.turn?.activity, partial: open.turn?.partial)
        case .turnStatus(_, _, let activity):
            open.turn = Turn(phase: open.turn?.phase, activity: activity, partial: open.turn?.partial)
        case .turnPartial(_, _, let reply):
            open.turn = Turn(phase: .typing, activity: open.turn?.activity, partial: reply)
        case .turnCompleted(_, _, let message):
            open.turn = nil
            append(message, to: &open)
        case .turnFailed(_, _, let error):
            open.turn = nil
            open.error = error
        case .notice(_, _, let error):
            // Said while it's opening, it's why it isn't: it doesn't open.
            if case .loading = open.history {
                open.history = .failed(.refused(error))
            } else {
                open.error = error
            }
        case .conversationJoined, .conversationSaid, .conversationTitled, .conversationLeft, .conversationDeleted,
            .spaces, .conversations, .spaceJoined, .spaceListed, .spaceLeft, .memory, .preferences, .objects, .pages,
            .page,
            .pageFailed, .pageRemoved, .tasks, .taskKept,
            .taskEnded, .requests,
            .reply:
            // Not the conversation's.
            break
        }
        state.open = open
    }

    /// `message` added to what was said, once it's told what was: before, what's told then has it.
    private func append(_ message: Message, to open: inout OpenConversation) {
        guard case .loaded(var history) = open.history, !history.messages.contains(where: { $0.id == message.id })
        else { return }
        history.messages.append(message)
        history.today = now
        open.history = .loaded(history)
    }
}

/// A message, as the conversation shows it.
package struct ShownMessage: Equatable, Identifiable {
    package let id: MessageID
    package let whose: Whose
    /// Who said it, when that's shown.
    package let name: String?
    /// When it was said; nothing while it's typed or sending.
    package let at: Date?
    package let text: String
    /// Who said it, when that's shown, and when: `Ann · 14:03`.
    package let caption: String
    package let delivery: Delivery
    /// It's a reply of the agent's: the turn that made it can be opened.
    package let hasTurn: Bool
    /// Its turn is open beside it.
    package let showsTurn: Bool
}

extension ShownMessage {
    /// How long after the one before a message from the same sender still continues its run.
    private static let runGap: TimeInterval = 5 * 60

    /// Whether it carries on from `previous`: the same sender, and said soon after it, or still on
    /// its way.
    func continues(_ previous: ShownMessage) -> Bool {
        guard whose == previous.whose, name == previous.name else { return false }
        guard let at, let before = previous.at else { return true }
        return at.timeIntervalSince(before) < Self.runGap
    }
}

/// A message as the conversation lists it: whether it starts a run, and is captioned, or carries
/// one on.
package struct ListedMessage: Equatable, Identifiable {
    package let shown: ShownMessage
    package let startsRun: Bool

    package var id: MessageID { shown.id }
    /// Who said it and when, over the first of a run; nothing over the rest.
    package var caption: String? { startsRun ? shown.caption : nil }
}

/// Whether a message is said, or still on its way.
package enum Delivery: Equatable {
    case said
    /// Sent, but not yet taken by the conversation.
    case sending
}

/// What's under a conversation's messages: the composer, or why nothing new is said in it.
package enum Writing: Equatable {
    case composer
    case closed(String)
}

/// Whose a message is, as it's drawn.
package enum Whose: Equatable {
    case yours
    /// A person's other than you.
    case someoneElse
    case agent
}

/// A suggestion for the `@` being typed, as it's shown: whether Return picks it, and whether
/// mentioning them brings them into the conversation.
package struct ShownSuggestion: Equatable, Identifiable {
    package let participant: ParticipantSummary
    package let isPicked: Bool
    package let joins: Bool

    package var id: String { participant.id }
}

extension MessageID {
    /// How its bubble leans, as the web works it out: the same for the same message.
    package var lean: Lean { Lean(seed: rawValue.uuidString) }
}

extension TurnRecord {
    /// What it's shown under: the message it answered.
    package var heading: String { message.isEmpty ? "Turn" : message }

    /// How many tools it called, and how it went: `2 calls · 4.2 s`.
    package var summary: String {
        let steps = steps.filter { if case .toolCalled = $0.kind { true } else { false } }.count
        let calls = steps == 1 ? "1 call" : "\(steps) calls"
        switch outcome {
        case .running: return "\(calls) · running"
        case .replied(_, let at): return "\(calls) · \(duration(from: startedAt, to: at))"
        case .failed(_, let at): return "\(calls) · failed after \(duration(from: startedAt, to: at))"
        case .cancelled(let at): return "\(calls) · cancelled after \(duration(from: startedAt, to: at))"
        case .interrupted(let at): return "\(calls) · interrupted after \(duration(from: startedAt, to: at))"
        }
    }

    /// Why it failed, when it did.
    package var failure: String? {
        if case .failed(let reason, _) = outcome { reason } else { nil }
    }
}

extension TurnStep {
    package var title: String {
        switch kind {
        case .toolCalled(let name, _): name
        case .toolFinished(let name, _, let failure?): "\(name) failed (\(failure))"
        case .toolFinished(let name, _, nil): "\(name) answered"
        case .noticed: "Turgai told the model"
        }
    }

    /// What the tool was given, what it answered, or what the model was told.
    package var detail: String {
        switch kind {
        case .toolCalled(_, let arguments): arguments
        case .toolFinished(_, let output, _): output
        case .noticed(let words): words
        }
    }

    /// The symbol it's shown with.
    package var symbol: String {
        switch kind {
        case .toolCalled: "arrow.right.circle"
        case .toolFinished(_, _, .some): "exclamationmark.triangle"
        case .toolFinished(_, _, nil): "checkmark.circle"
        case .noticed: "info.circle"
        }
    }

    /// A tool it called failed.
    package var failed: Bool {
        if case .toolFinished(_, _, .some) = kind { true } else { false }
    }

    /// How long after its turn started it happened: `+850 ms`.
    package func offset(from start: Date) -> String {
        "+\(duration(from: start, to: at))"
    }
}

/// A short duration, such as `850 ms`, `4.2 s` or `3 min 5 s`.
private func duration(from start: Date, to end: Date) -> String {
    let seconds = max(end.timeIntervalSince(start), 0)
    if seconds < 1 { return "\(Int(seconds * 1000)) ms" }
    if seconds < 60 { return String(format: "%.1f s", seconds) }
    return "\(Int(seconds) / 60) min \(Int(seconds) % 60) s"
}

extension LiveEvent {
    /// The conversation it's about, when it's about one.
    package var conversationID: ConversationID? {
        switch payload {
        case .ready(let id, _, _, _), .history(let id, _), .messageAccepted(let id, _, _), .turnStarted(let id, _),
            .turnPhase(let id, _, _), .turnStatus(let id, _, _), .turnPartial(let id, _, _),
            .turnCompleted(let id, _, _),
            .conversationLeft(let id), .conversationDeleted(let id),
            .turnFailed(let id, _, _):
            id
        case .notice(let id, _, _):
            id
        case .reply, .spaces, .conversations, .spaceJoined, .spaceListed, .spaceLeft, .memory, .preferences, .objects,
            .pages, .page,
            .pageFailed, .pageRemoved, .tasks,
            .taskKept,
            .taskEnded, .requests:
            nil
        case .conversationJoined(let conversation), .conversationSaid(let conversation),
            .conversationTitled(let conversation):
            conversation.id
        }
    }
}
