import Distributed
import DistributedCluster
import DurableWorkflows
import Hail
import TurgaiAgents
import TurgaiBots
import TurgaiConversations
import TurgaiMemory
import TurgaiPeople

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// An exchange one of a space's conversations heard, read into its person's memory once they've
/// been quiet there: with the model of the bot that heard it, as the space has it then.
public struct HeardExchange: Codable, Sendable, Equatable {
    public let space: SpaceID
    public let conversation: ConversationID
    public let person: TurgaiPeople.UserID
    public let bot: TurgaiAgents.BotID
    /// The exchange: the latest in the conversation when it was heard.
    public let exchange: MemorySourceID
    /// Its message's id in the channel it came through: where it's marked once something's noted.
    public let channelMessageID: ChannelMessageID?
    /// When it's read, unless something's said after it: then the later one reads it with the rest.
    public let due: Date

    /// Long enough for a follow-up exchange to be read with the one before.
    static let quietPeriod: TimeInterval = 240

    /// The read of `heard`, `person`'s, heard by `bot` in the conversation `conversation` of `space`.
    init(
        _ heard: InboundMessage, of person: TurgaiPeople.UserID, by bot: TurgaiAgents.BotID, of space: SpaceID
    ) {
        self.space = space
        self.conversation = heard.conversationID
        self.person = person
        self.bot = bot
        self.exchange = MemorySourceID(rawValue: heard.id.rawValue)
        self.channelMessageID = heard.channelMessageID
        self.due = heard.receivedAt.addingTimeInterval(Self.quietPeriod)
    }

    /// One read for each exchange: heard again, it's the same read.
    var id: WorkflowID {
        WorkflowID(rawValue: "turgai-memory-read-\(person.key)-\(exchange.rawValue.uuidString)")
    }

    /// A failed read is tried again, a while longer each time.
    static let retryPolicy = RetryPolicy(
        initialInterval: .seconds(5), backoffCoefficient: 2, maximumInterval: .seconds(80), maximumAttempts: 6)
}

/// A heard exchange, read once its person has been quiet: a newer exchange in the conversation
/// makes it stale, and the newer one's read takes it in.
@Workflow
public struct MemoryReadWorkflow {
    public typealias Activities = MemoryReadActivities
    public typealias Input = HeardExchange
    public typealias Output = DurableVoid

    public init() {}

    public func run(input: Input, context: WorkflowContext) async throws -> Output {
        try await context.sleep(until: input.due, summary: "quiet")
        return try await context.executeActivity(MemoryReadActivities.Activities.Read.self, input: input)
    }
}

@ActivityContainer
public struct MemoryReadActivities {
    public init() {}

    /// Reads `input` into its person's memory with the model of the bot that heard it: the
    /// exchange is marked in its conversation when something was noted.
    @Activity
    public func read(input: HeardExchange, context: ActivityContext) async throws -> DurableVoid {
        let system = context.system
        let agentID = ConversationBot.agentID(of: Role(input.bot.role), in: input.conversation, of: input.space.address)
        let model = try await system.agentRuntime.modelConfiguration(for: agentID, on: system).model
        let endpoint = try await system.agentRuntime.endpoint(for: model.identifier, agentID: agentID)
        let outcome = try await MemoryExtractionService.extractAndCommit(
            endpoint: endpoint, actorSystem: system, user: try await User.identified(by: input.person, on: system),
            conversation: MemoryConversation(input.conversation), expectedLatestSourceID: input.exchange)
        guard case .committed(let changes, _) = outcome, !changes.isEmpty else { return DurableVoid() }
        try await Space.identified(by: input.space, on: system).noted(
            NotedMessage(id: MessageID(rawValue: input.exchange.rawValue), channelID: input.channelMessageID),
            in: input.conversation)
        return DurableVoid()
    }
}

extension Space {
    /// `message`, which its bot answered with `response` in one of its conversations: kept while
    /// its person remembers, and read into their memory once they've been quiet, durably.
    public distributed func heard(_ message: InboundMessage, answered response: String, by agent: Role)
        async throws
    {
        let person = try TurgaiPeople.UserID(message.person)
        guard let bot = TurgaiAgents.BotID(role: agent.rawValue) else {
            throw NotABotsAgent(
                agentID: ConversationBot.agentID(of: agent, in: message.conversationID, of: try made().id.address))
        }
        let user = try await User.identified(by: person, on: actorSystem)
        guard try await user.currentRemembering() == .on else { return }
        try await user.recordObservation(
            MemoryObservation(
                id: ObservationID(rawValue: message.id.rawValue),
                sourceID: MemorySourceID(rawValue: message.id.rawValue),
                conversation: MemoryConversation(message.conversationID),
                message: message.channelMessageID.map(MemoryMessage.init), text: message.text, response: response,
                observedAt: message.receivedAt))
        let read = HeardExchange(message, of: person, by: bot, of: try made().id)
        try await actorSystem.workflows.start(
            type: MemoryReadWorkflow.self,
            options: WorkflowOptions(id: read.id, retryPolicy: HeardExchange.retryPolicy),
            input: read)
    }
}

/// A conversation's memory is its space's to name: by the conversation's key; and the message it
/// marks, by the message's id in its channel.
extension MemoryConversation {
    init(_ conversation: ConversationID) {
        self.init(rawValue: conversation.stableKey)
    }
}

extension MemoryMessage {
    init(_ message: ChannelMessageID) {
        self.init(rawValue: message.rawValue)
    }
}

/// What's remembered about a person, as `/memory` shows it, and its buttons.
enum MemoryPresentation {
    /// How long a fact is on its button, at most.
    private static let maximumLabel = 48

    /// What's remembered, a line for each relation.
    static func text(_ remembered: Remembered, remembering: Remembering) -> String {
        let off = remembering == .off ? "Memory is off: nothing new is remembered.\n" : ""
        guard !remembered.isEmpty else { return off + "Nothing is remembered." }
        let lines = remembered.lines.map { "\($0.relation.words): \($0.said)" }
        return off + "Remembered:\n" + lines.joined(separator: "\n")
    }

    /// A button to forget each fact, one to turn remembering off or on, and one to forget everything.
    static func actions(for remembered: Remembered, remembering: Remembering) -> [OutboundAction] {
        let forgetting = remembered.facts.map { fact in
            OutboundAction(
                label: "Forget " + shortened(fact.line),
                command: "/forget-fact \(fact.id.rawValue.uuidString)")
        }
        let turning =
            switch remembering {
            case .on: OutboundAction(label: "Turn memory off", command: "/memory-off")
            case .off: OutboundAction(label: "Turn memory on", command: "/memory-on")
            }
        return forgetting + [turning]
            + (remembered.isEmpty ? [] : [OutboundAction(label: "Forget everything", command: "/forget")])
    }

    private static func shortened(_ text: String) -> String {
        text.count <= maximumLabel ? text : String(text.prefix(maximumLabel - 1)) + "…"
    }

    static func forgotten(factCount: Int) -> String {
        factCount == 0
            ? "There was no saved personal memory to forget."
            : "I forgot your saved personal memory."
    }
}

/// A fact's id that isn't one.
struct NotAFact: Error, CustomStringConvertible {
    let written: String

    var description: String { "`\(written)` isn't a remembered fact's id" }
}
