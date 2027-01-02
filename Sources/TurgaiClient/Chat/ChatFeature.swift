import ComposableArchitecture
import Foundation
import OSLog
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// One conversation, for as long as it's open: its history, live turns, and sending, followed as a
/// topic of the app's one connection. Another conversation opened is another state of it.
/// What the chat does that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "chat")

@Reducer
package struct ChatFeature {
    package init() {}

    package enum Connection: Equatable, Sendable {
        case connecting
        case connected
        /// The socket closed, and why; the feature reconnects shortly.
        case disconnected(why: String)
    }

    /// The field's button: Stop while a reply's worked on and nothing new is typed; Send while
    /// something is; Send, quiet, while there's nothing to send.
    package enum FieldButton: Equatable {
        case stop
        case send
        case nothingToSend
    }

    /// Where the conversation is shown: in its column, or in the conversation key's sheet. Its
    /// field there is the one with the keyboard.
    package enum Place: Hashable, Sendable {
        case column
        case popup
    }

    /// Who the `@` being typed could be: no one, while none's typed or none matches; or these, the one
    /// Return picks named.
    package enum Suggesting: Equatable {
        case nobody
        case some([ShownSuggestion], picked: ParticipantSummary)
    }

    package enum Turn {
        /// A message's link to the turn that made it: none, for what wasn't an agent's reply; or one,
        /// open beside it or not.
        package enum Link: Equatable, Sendable {
            case none
            case closed
            case shown
        }
    }

    /// What was said in a conversation, as it was told, and when that was: what its times are said
    /// against.
    package struct History: Equatable {
        package var messages: [Message]
        package var today: Date
        /// What was said before its first message, which it doesn't have.
        package var earlier: Earlier

        package init(messages: [Message], today: Date, earlier: Earlier = .none) {
            self.messages = messages
            self.today = today
            self.earlier = earlier
        }

        /// A conversation as it's told when it's opened: its last messages. Opened again once the
        /// connection is back, what was read back before them stays, while they follow on from it.
        func opened(with page: MessagePage, today: Date) -> History {
            guard let first = page.messages.first, let index = messages.firstIndex(where: { $0.id == first.id })
            else {
                return History(messages: page.messages, today: today, earlier: page.hasEarlier ? .unread : .none)
            }
            return History(messages: messages[..<index] + page.messages, today: today, earlier: earlier)
        }
    }

    /// What was said in a conversation before the messages it has.
    package enum Earlier: Equatable {
        /// Nothing: it has them all.
        case none
        /// Something, not read yet.
        case unread
        /// Something, being read now.
        case reading
    }

    /// The conversation shown: what was said in it, once it's told, or why it couldn't be opened;
    /// who's in it, and what's going on in it now.
    package struct OpenConversation: Equatable {
        package let id: ConversationID
        package var history: LoadingState<History> = .loading
        /// Who's in it: its agent and its people.
        package var participants: [ParticipantSummary] = []
        /// The people in its space: who `@` can bring in.
        package var spacePeople: [SpacePerson] = []
        /// The bots of its space: whom `@` can bring in too.
        package var spaceBots: [SpaceBot] = []
        /// Sent, but not yet accepted by the conversation.
        package var pending: [SendMessageRequest] = []
        /// The messages being written in it, each as far as it's written, in the order they began.
        package var writing: [Message] = []
        /// What each message being made in it is, as its first part said when it started.
        package var making: [MessageID: About] = [:]
        /// What each of its bots is doing, as the bot says, by its id: none for one that's idle. Its
        /// own thing: nothing said or written in the conversation changes it.
        package var working: [String: ParticipantStatus] = [:]
        /// What one of its bots is doing: one of them, when several are at something.
        package var botWorking: ParticipantStatus? { working.min { $0.key < $1.key }?.value }
        /// The people in it who are typing now, by id.
        package var typingPeople: Set<String> = []
        /// What went wrong in it last, as its banner says.
        package var error: ChatError?

        package init(id: ConversationID) {
            self.id = id
        }

        package var messages: [Message] { history.loaded?.messages ?? [] }
    }

    /// How the person's having the conversation: reading it; writing in it, its field in `Place`
    /// with the keyboard; or speaking in it.
    package enum Mode: Equatable, Sendable {
        case reading
        case writing(Place)
        case speaking
    }

    /// The call held in the conversation, as the chat shows it: none; getting ready to hear; hearing,
    /// what's heard so far; the bot's reply read aloud; just ended; or ended, and why it couldn't go
    /// on.
    package enum Call: Equatable, Sendable {
        case none
        case gettingReady
        case hearing(String)
        case speaking
        case ended
        case failed(why: String)
    }

    @ObservableState
    package struct State: Equatable, Identifiable {
        /// Who's signed in.
        @SharedReader(.currentUser) package var currentUser
        /// Which conversation it is: another one is another state, with its own work and its own view.
        package var id: ConversationID { open.id }
        package var connection = Connection.connecting
        /// The space it's in, as it was when it was opened, and as it's changed since.
        package var space: SpaceSummary
        /// The conversation it is: what was said in it, who's in it, and what's going on in it now.
        package var open: OpenConversation
        /// What the agent did for one of its replies, shown beside it: none while none is.
        @Presents package var turnDetails: TurnDetails.State?
        /// What's typed to say in it.
        package var draft = ""
        /// Whether it told the conversation the person is typing, and hasn't said they stopped.
        package var toldTyping = false
        /// How they're having it.
        package var mode = Mode.reading
        /// The call held in it, as it's told.
        package var call = Call.none
        /// Where the cursor is in the draft, or what's selected: none until the field says, or
        /// after the draft is changed here.
        package var draftSelection: TextSelection?
        /// Who the draft is said to, as picked from `@`'s suggestions: none for no one in particular.
        package var to: [ParticipantSummary] = []
        /// The suggestion ↑ or ↓ last marked: none until one does.
        package var marked: ParticipantSummary?

        /// The conversation `id` of `space`, had as `mode` says: not yet told what was said in it.
        package init(id: ConversationID, in space: SpaceSummary, mode: Mode = .reading) {
            self.space = space
            self.open = OpenConversation(id: id)
            self.mode = mode
        }

        /// What was said in it, as far as it's loaded: what's listed once it is, empty while nothing's
        /// said, typed or sent yet, or why it couldn't be opened.
        package var messageList: LoadingState<[ListedMessage]> {
            switch open.history {
            case .loading: .loading
            case .failed(let failure): .failed(failure)
            case .empty: .empty
            case .loaded(let history) where history.messages.isEmpty && typing == nil && sending.isEmpty: .empty
            case .loaded: .loaded(listed)
            }
        }

        /// What was said before the messages listed, while there is something.
        package var earlier: Earlier { open.history.loaded?.earlier ?? .none }

        private var messages: [Message] { open.messages }
        private var participants: [ParticipantSummary] { open.participants }
        /// The id of the person signed in: their own messages are theirs.
        package var you: String? { currentUser?.id }
        /// When its messages last changed: what their times are said against.
        private var today: Date { open.history.loaded?.today ?? .distantPast }

        /// What went wrong in the open conversation last.
        package var error: ChatError? { open.error }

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
                    name: posted ? message.author?.name : naming.name(whose == .yours ? "You" : message.author?.name),
                    when: Self.when(message.at, today: today), at: message.at, delivery: .said,
                    // What an object posted, or a request asked, has no turn behind it.
                    turn: posted || message.asking != nil ? Turn.Link.none : nil,
                    // What it asks waits while it has its buttons.
                    asks: message.buttons.isEmpty ? nil : message.asking?.id,
                    // How what it asked ended: answered, or closed with no answer.
                    answered: message.answered.map(words) ?? message.closed?.words)
            }
        }

        /// Everything shown, in runs, as people read a conversation: a message right after one from the
        /// same sender, said within a few minutes of it, continues that run, and isn't captioned again.
        package var listed: [ListedMessage] {
            let all = said + (typing.map { [$0] } ?? []) + sending
            return all.indices.map { index in
                ListedMessage(shown: all[index], position: index == 0 ? .starts : all[index].position(after: all[index - 1]))
            }
        }

        /// The message someone else is writing, until it's said: the one begun last.
        package var typing: ShownMessage? {
            open.writing.last { typed in whose(typed) != .yours && !messages.contains { $0.id == typed.id } }
                .map { typed in
                    shown(
                        typed.id, whose: whose(typed), text: typed.text, name: naming.name(typed.author?.name),
                        when: "typing…", at: nil, delivery: .said)
                }
        }

        /// What you've sent that isn't taken yet.
        package var sending: [ShownMessage] {
            open.pending.filter { request in !messages.contains { $0.id == request.id } }.map { request in
                shown(
                    request.id, whose: .yours, text: request.text, name: naming.name("You"), when: "sending…",
                    at: nil, delivery: .sending)
            }
        }

        /// Whether a message says who said it: while more than two are in it, people and bots alike.
        /// With two, each knows who the other is.
        private var naming: Naming {
            participants.count > 2 ? .named : .unnamed
        }

        /// How a request was answered, and by whom, as it's said under the message that asked it.
        private func words(_ answered: RequestAnswer) -> String {
            let how =
                switch answered.answer {
                case .once: "Allowed once"
                case .always: "Always allowed"
                case .everyone: "Allowed for everyone"
                case .no: "Denied"
                case .never: "Never allowed"
                }
            let who =
                answered.by.id == you
                ? "you" : participants.first { $0.kind == answered.by.kind && $0.id == answered.by.id }?.name
            return who.map { "\(how) by \($0)" } ?? how
        }

        /// Whose `message` is, as it's drawn.
        private func whose(_ message: Message) -> Whose {
            switch message.author {
            case let author? where author.kind == .person: author.id == you ? .yours : .someoneElse
            // A bot's, an object's, or the space's own.
            case _: .agent
            }
        }

        /// The message `id`: a reply of the agent's has the turn that made it, to open, shown or not,
        /// unless `turn` says otherwise.
        private func shown(
            _ id: MessageID, whose: Whose, text: String, name: String?, when: String, at: Date?,
            delivery: Delivery, turn: Turn.Link? = nil, asks: UUID? = nil, answered: String? = nil
        ) -> ShownMessage {
            let caption = ((name.map { [$0] } ?? []) + [when]).joined(separator: " · ")
            let link: Turn.Link =
                switch whose {
                case .agent: turnDetails?.reply == id ? .shown : .closed
                case .yours, .someoneElse: .none
                }
            return ShownMessage(
                id: id, whose: whose, name: name, at: at, text: text, caption: caption, delivery: delivery,
                turn: turn ?? link, asks: asks, answered: answered)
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

        /// What the field's button does: stop the reply being worked on while nothing new is typed;
        /// otherwise send, a message sent meanwhile waiting its turn; quiet while there's nothing to.
        package var fieldButton: FieldButton {
            switch (!open.working.isEmpty || typing != nil, sendable) {
            case (true, nil): .stop
            case (_, .some): .send
            case (false, nil): .nothingToSend
            }
        }

        /// What a bot is doing, in the chat's words, while one is doing something; else who of its
        /// people is typing.
        package var working: String? {
            switch open.botWorking {
            case .thinking: return "Thinking…"
            case .working(let what): return what
            case .typing: return "Typing…"
            case .idle, nil: break
            }
            let typing = open.typingPeople.compactMap { id in participants.first { $0.id == id }?.name }.sorted()
            switch typing.count {
            case 0: return nil
            case 1: return "\(typing[0]) is typing…"
            default: return "\(typing.joined(separator: ", ")) are typing…"
            }
        }

        /// What a bot is doing, in a call's words, while one is doing something: writing its
        /// answer, it's answering.
        package var voiceWorking: String? {
            switch open.botWorking {
            case .thinking: "Thinking…"
            case .working(let what): what
            case .typing: "Answering…"
            case .idle, nil: nil
            }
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
            switch messageList {
            case .failed: nil
            case .loading, .empty, .loaded:
                space.status == .archived
                    ? .closed("This space is archived: its conversations can be read, and nothing new is said in them.")
                    : .composer
            }
        }

        /// The conversation a call can be held in: the one open on the connection, its messages read
        /// yet or not, as what's heard goes to the conversation the connection has open; none while
        /// there's no connection, or nothing's open.
        /// Where the field with the keyboard is, while they write: as the field takes the keyboard,
        /// they write there; as it lets it go, they only read, unless they speak.
        package var writingIn: Place? {
            get {
                guard case .writing(let place) = mode else { return nil }
                return place
            }
            set {
                switch (newValue, mode) {
                case (let place?, _): mode = .writing(place)
                case (nil, .writing): mode = .reading
                case (nil, .reading), (nil, .speaking): break
                }
            }
        }

        package var talkingIn: ConversationID? {
            guard case .connected = connection else { return nil }
            return open.id
        }

        /// The conversation something can be said in: the one open, once what was said in it is read,
        /// on a connection; none otherwise.
        package var sayingIn: ConversationID? {
            guard case .connected = connection, open.history.loaded != nil else { return nil }
            return open.id
        }

        /// What's typed, to be sent, while it can be said: none while nothing is, or it can't.
        package var sendable: String? {
            let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard sayingIn != nil, !text.isEmpty else { return nil }
            return text
        }

        /// The suggestion Return or Tab picks: the one marked, while it's still suggested, or else
        /// the first; none while `@` suggests no one.
        package var picked: ParticipantSummary? {
            suggestions.first { $0 == marked } ?? suggestions.first
        }

        /// Who the `@` being typed could be, whose name starts with what's typed after it: the
        /// participants but you, then the people and bots of its space who aren't in it, whom
        /// mentioning brings in.
        package var suggestions: [ParticipantSummary] {
            guard let typed = typedMention?.dropFirst().lowercased() else { return [] }
            let inIt = Set(participants.map(\.id))
            let people = open.spacePeople.filter { !inIt.contains($0.id) && $0.id != you }
                .map { ParticipantSummary(kind: .person, id: $0.id, name: $0.name) }
            let bots = open.spaceBots.filter { !inIt.contains($0.id.rawValue) }
                .map { ParticipantSummary(kind: .agent, id: $0.id.rawValue, name: $0.name) }
            return (participants.filter { $0.id != you } + people + bots).filter {
                $0.name.lowercased().hasPrefix(typed)
            }
        }

        /// Who `@` could be, as they're shown: who'd join by being mentioned, and the one Return picks.
        package var suggesting: Suggesting {
            guard let picked else { return .nobody }
            let inIt = Set(participants.map(\.id))
            return .some(
                suggestions.map { ShownSuggestion(participant: $0, membership: inIt.contains($0.id) ? .member : .joins) },
                picked: picked)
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
        /// Opened: its conversation followed, and how the connection stands heard, for as long as it's
        /// open.
        case start
        /// How the connection stands now.
        case connectionIs(LiveStatus)
        /// It couldn't be followed, and why.
        case openFailed(ScreenFailure)
        /// A space is as `space` says now.
        case spaceChanged(SpaceSummary)
        /// Who's in the conversation, as it was read for it.
        /// The people in its space, as they were read for the conversation.
        /// What the agent did for a reply, shown beside it.
        case turnDetails(PresentationAction<TurnDetails.Action>)
        /// The conversation is on top now in `place`, as they asked for it: its field there has the
        /// keyboard, in the same change, which is when SwiftUI moves focus along with it.
        case broughtUp(Place)
        /// The conversation is out of sight: its field has no keyboard.
        case putAway
        /// How the call held in it stands now, as it's told.
        case callIs(Call)
        case received(LiveEvent)
        /// What was said before the messages it has, a page of it, as it was read.
        case earlierRead(MessagePage)
        /// It couldn't be read.
        case earlierUnread
        case closed(why: String)
        case sendFailed(SendMessageRequest)
        /// Stopping wasn't done, and why.
        case stopFailed(Failure)
        /// What a message asked wasn't answered, and why.
        case answerFailed(Failure)
        case view(View)
        case delegate(Delegate)

        package enum Delegate: Equatable {
            /// A new conversation, asked for from the chat: the sidebar starts it.
            case newConversation
            /// They speak in it now: a call in it.
            case startSpeaking
            /// They no longer speak in it: the call held ends.
            case stopSpeaking
        }

        @CasePathable
        package enum View {
            /// ＋ in its toolbar: a new conversation.
            case newConversationTapped
            /// ⓘ beside a reply: its turn opens, and its steps are read.
            case turnTapped(MessageID)
            /// The top of the messages it has came into view: the page before them is read.
            case earlierReached
            /// An answer picked under the message that asks the request: the space is told it.
            case requestAnswered(UUID, AccessAnswer)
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
            /// They speak in it: the call button, the key tapped, or slid down to its voice.
            case speak
            /// They write in it, its field in `place`: slid up to it.
            case write(Place)
            /// They only read it: ✕, a tap around the key's sheet, or the call button or the key while
            /// speaking.
            case read
            /// Stop the reply being worked on; what's been said stays.
            case stopTapped
        }
    }



    @Dependency(\.webSocketClient) package var webSocketClient
    @Dependency(\.httpClient) package var httpClient
    @Dependency(\.date.now) package var now
    @Dependency(\.uuid) package var uuid

    package var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce(update)
            .ifLet(\.$turnDetails, action: \.turnDetails) { TurnDetails() }
            // What's written isn't heard: speaking starts the call, anything else ends it.
            .onChange(of: \.mode) { was, state in
                switch (was, state.mode) {
                case (.speaking, .speaking), (.reading, .reading), (.reading, .writing), (.writing, .reading),
                    (.writing, .writing):
                    .none
                case (_, .speaking): .send(.delegate(.startSpeaking))
                case (.speaking, _): .send(.delegate(.stopSpeaking))
                }
            }
    }

    /// What each action does to the chat, and the work it starts.
    /// What the person did in the conversation's view.
    private func viewed(_ action: Action.View, _ state: inout State) -> Effect<Action> {
        switch action {
        case .turnTapped(let id):
            state.turnDetails = TurnDetails.State(space: state.space.id, conversation: state.open.id, reply: id)
            return .send(.turnDetails(.presented(.load)))

        case .earlierReached:
            guard case .loaded(var history) = state.open.history, history.earlier == .unread,
                let first = history.messages.first
            else { return .none }
            history.earlier = .reading
            state.open.history = .loaded(history)
            let (id, space) = (state.open.id, state.space.id)
            return .run { send in
                do {
                    await send(.earlierRead(try await webSocketClient.messages(in: id, of: space, before: first.id)))
                } catch {
                    log.info("Earlier messages weren't read: \(String(describing: error), privacy: .public)")
                    await send(.earlierUnread)
                }
            }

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

        case .speak:
            state.mode = .speaking
            return .none

        case .write(let place):
            state.mode = .writing(place)
            return .none

        case .read:
            state.mode = .reading
            return .none

        case .stopTapped:
            guard state.fieldButton == .stop else { return .none }
            let id = state.open.id
            let space = state.space.id
            return .run { send in
                do {
                    try await webSocketClient.perform(.stopConversation(id, of: space))
                } catch {
                    await send(.stopFailed(Failure(error)))
                }
            }

        case .requestAnswered(let request, let answer):
            let space = state.space.id
            return .run { send in
                do {
                    try await webSocketClient.perform(.answerRequest(space: space, id: request, answer: answer))
                } catch {
                    await send(.answerFailed(Failure(error)))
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
        case .binding(\.draft):
            // Told only as they start or stop: not on every key.
            let typing = !state.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard typing != state.toldTyping, let conversation = state.sayingIn else { return .none }
            state.toldTyping = typing
            return tell(typing ? .typing : .idle, in: conversation)

        case .binding:
            return .none

        case .start:
            let id = state.open.id
            let space = state.space
            return .merge(
                // Followed as a topic of the connection for as long as it's open: that it's ready and
                // what was said in it, as it's joined, then what happens in it.
                .run { send in
                    do throws(ScreenFailure) {
                        try await webSocketClient.following(.conversation(space: space.id, id: id)) { told in
                            for await event in told { await send(.received(event)) }
                        }
                    } catch {
                        await send(.openFailed(error))
                    }
                },
                // How the connection stands, for what it says while it's away.
                .run { send in
                    for await status in await webSocketClient.status() { await send(.connectionIs(status)) }
                },
                // Who `@` can bring in: the space's people and bots, as they are and as they change.
                follow(.people(space: space.id)),
                follow(.bots(space: space.id))
            )

        case .connectionIs(let status):
            switch status {
            case .connecting:
                state.connection = .connecting
                return .none
            // Open: who answers on it, the connection says as it's ready.
            case .open:
                return .none
            case .closed(let why):
                return .send(.closed(why: why))
            }

        case .broughtUp(let place):
            state.mode = .writing(place)
            return .none

        case .putAway:
            guard case .writing = state.mode else { return .none }
            state.mode = .reading
            return .none

        case .callIs(let call):
            state.call = call
            return .none

        case .earlierRead(let page):
            // In front of what it has, apart from what it has already.
            guard case .loaded(var history) = state.open.history else { return .none }
            history.messages.insert(
                contentsOf: page.messages.filter { read in !history.messages.contains { $0.id == read.id } }, at: 0)
            history.earlier = page.hasEarlier ? .unread : .none
            state.open.history = .loaded(history)
            return .none

        case .earlierUnread:
            guard case .loaded(var history) = state.open.history, history.earlier == .reading else { return .none }
            history.earlier = .unread
            state.open.history = .loaded(history)
            return .none

        case .closed(let why):
            state.connection = .disconnected(why: why)
            state.open.writing = []
            state.open.making = [:]
            state.open.working = [:]
            return .none

        case .openFailed(let failure):
            state.open.history = .failed(failure)
            return .none

        case .spaceChanged(let space):
            guard state.space.id == space.id else { return .none }
            state.space = space
            return .none

        case .view(let action):
            return viewed(action, &state)

        case .turnDetails, .delegate:
            return .none

        case .received(let event):
            switch event.payload {
            case .people(let space, let people):
                if space == state.space.id { state.open.spacePeople = people }
                return .none
            case .bots(let space, let bots):
                if space == state.space.id { state.open.spaceBots = bots }
                return .none
            case .conversationJoined, .conversationSaid, .conversationTitled, .conversationLeft,
                .conversationDeleted, .spaces, .conversations, .spaceJoined, .spaceListed, .spaceLeft, .memory,
                .preferences, .objects, .pages,
                .page, .pageFailed, .pageRemoved, .tasks, .taskKept, .taskEnded, .requests, .integrations:
                // What the sidebar, the profile, the objects, the pages and the preferences hear for
                // themselves.
                return .none
            case .response:
                // The client hands replies to what pushed them: none comes here.
                return .none
            default:
                // Only the shown conversation's: one shown before may still be heard a moment.
                guard event.conversationID == nil || event.conversationID == state.open.id else {
                    return .none
                }
                apply(event.payload, to: &state)
                return .none
            }

        case .stopFailed(let failure):
            state.open.error = Self.notDone("It wasn't stopped", failure)
            return .none

        case .answerFailed(let failure):
            state.open.error = Self.notDone("It wasn't answered", failure)
            return .none

        case .sendFailed(let request):
            guard state.open.pending.contains(where: { $0.id == request.id }) == true else { return .none }
            state.open.pending.removeAll { $0.id == request.id }
            if state.draft.isEmpty {
                state.draft = request.text
                state.draftSelection = nil
            }
            state.open.error = ChatError(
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
        guard let text = state.sendable else { return .none }
        let to = state.to.filter { text.contains("@\($0.name)") }
            .map { ParticipantRef(kind: $0.kind, id: $0.id) }
        state.draft = ""
        state.draftSelection = nil
        state.to = []
        return say(text, to: to, &state)
    }

    /// `text` said in the open conversation, to `to`, while it can be said in.
    private func say(_ text: String, to: [ParticipantRef], _ state: inout State) -> Effect<Action> {
        guard let conversation = state.sayingIn else { return .none }
        // The client-generated ID lets the conversation reject a duplicated delivery.
        let request = SendMessageRequest(id: MessageID(rawValue: uuid()), text: text, to: to)
        state.open.error = nil
        state.open.pending.append(request)
        // Said, then they're no longer typing it.
        let stopped = state.toldTyping
        state.toldTyping = false
        return .concatenate(
            .run { send in
                do {
                    try await webSocketClient.send(.message(request, in: conversation))
                } catch {
                    await send(.sendFailed(request))
                }
            },
            stopped ? tell(.idle, in: conversation) : .none)
    }

    /// The conversation told what its person is doing now. One that isn't told is shown nowhere else.
    private func tell(_ status: ParticipantStatus, in conversation: ConversationID) -> Effect<Action> {
        .run { _ in
            do {
                try await webSocketClient.send(.status(status, in: conversation))
            } catch {
                log.info("What the person is doing wasn't told: \(error, privacy: .public)")
            }
        }
    }

    /// `topic` followed while the conversation is open: what it is as it's joined, then each change.
    /// One that can't be followed leaves what it shows as it is.
    private func follow(_ topic: LiveTopic) -> Effect<Action> {
        .run { send in
            do throws(ScreenFailure) {
                try await webSocketClient.following(topic) { told in
                    for await event in told { await send(.received(event)) }
                }
            } catch {
                log.info(
                    "\(String(describing: topic), privacy: .public) wasn't followed: \(String(describing: error), privacy: .public)"
                )
            }
        }
    }

    private func apply(_ payload: LiveEvent.Payload, to state: inout State) {
        var open = state.open
        switch payload {
        case .conversation(let shown):
            // What it is now, as it's opened, or opened again once the connection is back.
            state.connection = .connected
            let before = open.history.loaded ?? History(messages: [], today: now)
            open.history = .loaded(before.opened(with: shown.messages, today: now))
            open.participants = shown.participants
            // Taken while the connection was away: it's said now.
            open.pending.removeAll { request in shown.messages.messages.contains { $0.id == request.id } }
        case .participantJoined(_, let participant):
            if !open.participants.contains(participant) { open.participants.append(participant) }
        case .participantLeft(_, let participant):
            open.participants.removeAll { $0.kind == participant.kind && $0.id == participant.id }
        case .message(_, let message):
            // Said, it's no longer sending, or being written, and its writer no longer typing it.
            open.pending.removeAll { $0.id == message.id }
            open.writing.removeAll { $0.id == message.id }
            open.making[message.id] = nil
            if let author = message.author { open.typingPeople.remove(author.id) }
            append(message, to: &open)
        case .frame(_, .start(let header), let id, _):
            // What the message is, said once, with its first part.
            if let about = header.about { open.making[id] = about }
        case .frame(_, .chunk(let text), let id, 0):
            // Its text as it stands is what's shown of it: what else it has is whoever plays it's.
            guard let about = open.making[id] else { break }
            let message = Message(
                id: id, text: String(decoding: text, as: UTF8.self), author: about.author, to: about.to,
                replyingTo: about.replyingTo, at: now)
            if let index = open.writing.firstIndex(where: { $0.id == message.id }) {
                open.writing[index] = message
            } else {
                open.writing.append(message)
            }
        case .frame:
            break
        case .withdrawn(_, let messageID):
            open.writing.removeAll { $0.id == messageID }
            open.making[messageID] = nil
        case .status(_, let by, let status) where by.kind == .agent:
            // What a bot is doing, as it says: its own, so another bot's doesn't end it, and kept
            // until it's idle.
            open.working[by.id] = status == .idle ? nil : status
        case .status(_, let by, let status) where by.kind == .person && by.id != state.you:
            if status == .typing { open.typingPeople.insert(by.id) } else { open.typingPeople.remove(by.id) }
        case .settled(_, let request, let answer, let by):
            // Answered, here or anywhere else: the message that asked it has no buttons any more,
            // and says how it was answered.
            guard case .loaded(var history) = open.history,
                let index = history.messages.firstIndex(where: { $0.asking?.id == request })
            else { break }
            let asked = history.messages[index]
            history.messages[index] = Message(
                id: asked.id, text: asked.text, author: asked.author, to: asked.to, replyingTo: asked.replyingTo,
                asking: asked.asking, answered: RequestAnswer(answer, by: by), seenBy: asked.seenBy, at: asked.at)
            open.history = .loaded(history)
        case .closed(_, let request, let closing):
            // Closed with no answer, as when what it was for is gone: the message that asked it has
            // no buttons any more, and says why.
            guard case .loaded(var history) = open.history,
                let index = history.messages.firstIndex(where: { $0.asking?.id == request })
            else { break }
            let asked = history.messages[index]
            history.messages[index] = Message(
                id: asked.id, text: asked.text, author: asked.author, to: asked.to, replyingTo: asked.replyingTo,
                asking: asked.asking, closed: closing, seenBy: asked.seenBy, at: asked.at)
            open.history = .loaded(history)
        case .status, .seen:
            break
        case .notice(_, let error):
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
            .taskEnded, .requests, .people, .bots, .integrations,
            .response:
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
    /// The turn that made it: none but for an agent's reply, which has one, shown beside it or not.
    package let turn: ChatFeature.Turn.Link
    /// The request it asks the space's admins, while it waits for an answer: answered under it.
    package let asks: UUID?
    /// How what it asked was answered, and by whom, once it was.
    package let answered: String?
}

extension ShownMessage {
    /// How long after the one before a message from the same sender still continues its run.
    private static let runGap: TimeInterval = 5 * 60

    /// Where it stands in its run after `previous`: carrying it on, from the same sender and said soon
    /// after it, or still on its way; or starting another.
    func position(after previous: ShownMessage) -> RunPosition {
        guard whose == previous.whose, name == previous.name else { return .starts }
        guard let at, let before = previous.at else { return .continues }
        return at.timeIntervalSince(before) < Self.runGap ? .continues : .starts
    }
}

/// A message as the conversation lists it: whether it starts a run, and is captioned, or carries
/// one on.
package struct ListedMessage: Equatable, Identifiable {
    package let shown: ShownMessage
    package let position: RunPosition

    package var id: MessageID { shown.id }
    /// Who said it and when, over the first of a run; nothing over the rest.
    package var caption: String? {
        switch position {
        case .starts: shown.caption
        case .continues: nil
        }
    }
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

/// Whether a conversation's messages say who said them.
enum Naming: Equatable {
    case named
    case unnamed

    /// `name`, as a message says it: none while they don't say who.
    func name(_ name: String?) -> String? {
        switch self {
        case .named: name
        case .unnamed: nil
        }
    }
}

/// Whose a message is, as it's drawn.
package enum Whose: Equatable {
    case yours
    /// A person's other than you.
    case someoneElse
    case agent
}

/// A suggestion for the `@` being typed, as it's shown: whether mentioning them brings them into the
/// conversation.
package struct ShownSuggestion: Equatable, Identifiable {
    package let participant: ParticipantSummary
    package let membership: Membership

    package var id: String { participant.id }

    /// Whether someone suggested is in the conversation already, or joins it by being mentioned.
    package enum Membership: Equatable {
        case member
        case joins
    }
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

/// How long from `start` to `end`, short, as the system says it: `850ms`, `4s 200ms`, `3m 5s`.
private func duration(from start: Date, to end: Date) -> String {
    Duration.seconds(max(end.timeIntervalSince(start), 0))
        .formatted(.units(allowed: [.hours, .minutes, .seconds, .milliseconds], width: .narrow, maximumUnitCount: 2))
}

extension LiveEvent {
    /// The conversation it's about, when it's about one.
    package var conversationID: ConversationID? {
        switch payload {
        case .message(let id, _), .frame(let id, _, _, _), .status(let id, _, _),
            .withdrawn(let id, _), .seen(let id, _, _), .settled(let id, _, _, _), .closed(let id, _, _),
            .conversationLeft(let id), .conversationDeleted(let id):
            id
        case .notice(let id, _):
            id
        case .conversation(let shown):
            shown.conversationID
        case .participantJoined(let id, _), .participantLeft(let id, _):
            id
        case .response, .spaces, .conversations, .spaceJoined, .spaceListed, .spaceLeft, .memory, .preferences, .objects,
            .pages, .page,
            .pageFailed, .pageRemoved, .tasks,
            .taskKept,
            .taskEnded, .requests, .people, .bots, .integrations:
            nil
        case .conversationJoined(let conversation), .conversationSaid(let conversation),
            .conversationTitled(let conversation):
            conversation.id
        }
    }
}
