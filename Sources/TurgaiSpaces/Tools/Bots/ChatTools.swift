import AnyLanguageModel
import AttributedCalls
import DiscoverableActors
import DistributedCluster
import Hail
import TurgaiAgents
import TurgaiCalls
import TurgaiConversations
import TurgaiEssentials
import TurgaiObjects

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// The chat a call happens in: what an object's code says there, as a timer's message is said, and
/// what it asks the chat's model on its own. Its code never names the chat; the call's chain says
/// where it happens.
@Tool("chat", description: "The chat this happens in.")
public struct Chat: Sendable {
    public init() {}

    @Command("say", description: "Say text in the chat this happens in.")
    public func say(_ saying: ChatSaying) throws -> ChatSayEffect {
        try ChatSayEffect(saying)
    }

    @Command(
        "ask",
        description:
            "Ask the chat's model one question on its own: its answer comes back, and nothing is said in the chat."
    )
    public func ask(_ asking: ChatAsking) throws -> ChatAskEffect {
        try ChatAskEffect(asking)
    }

    /// What was said.
    public func render(_ said: ChatSaid) -> ToolOutput {
        .text("Said: \(said.text)")
    }

    /// What the chat's model answered.
    public func render(_ answer: ChatAnswer) -> ToolOutput {
        .text(answer.text)
    }
}

/// Something to say in a chat.
@Generable(description: "Something to say in a chat.")
@Describable
public struct ChatSaying: Sendable {
    /// What to say.
    @Guide(description: "What to say.")
    public var text: String
}

/// What was said in a chat.
@Describable
public struct ChatSaid: Codable, Sendable {
    /// The words, as they were said.
    public var text: String
}

/// Saying text in the conversation the call's chain happens in. Where it goes is the chain's own:
/// it reaches no other chat.
public struct ChatSayEffect: ScopedEffect, Sendable {
    public enum Error: Swift.Error, Equatable, Sendable, CustomStringConvertible {
        case nothingToSay
        case inNoChat

        public var description: String {
            switch self {
            case .nothingToSay: "there's nothing to say"
            case .inNoChat: "this happens in no chat"
            }
        }
    }

    public let name = "chat.say"
    public let text: String

    init(_ saying: ChatSaying) throws {
        let text = saying.text.trimmed()
        guard !text.isEmpty else { throw Error.nothingToSay }
        self.text = text
    }

    public static func run(in token: borrowing EffectToken<ChatSayEffect>) async throws -> ChatSaid {
        let text = token.withConfiguration { $0.text }
        guard let chain = CallChain.current, let place = chain.place else { throw Error.inNoChat }
        let system = ActorSystemDependency<Self>.current
        let (space, conversation) = (try SpaceID(chain.scope.space), try ConversationID(place))
        // What an object's code says, it posts as itself, kept in the chat; anything else is told
        // to whoever follows the chat.
        if let running = Call.path.last, let object = running.spaceActor,
            let identity = DynamicObject.identity(of: running)
        {
            try await system.virtualActors.post(
                space, conversation, text, ObjectPoster(object, named: identity.rawValue))
        } else {
            try await system.virtualActors.notify(space, conversation, text)
        }
        return ChatSaid(text: text)
    }
}

/// A question for the chat's model, asked on its own.
@Generable(description: "A question for the chat's model, asked on its own.")
@Describable
public struct ChatAsking: Sendable {
    /// The question, with all it's about.
    @Guide(description: "The question, with all it's about.")
    public var text: String
}

/// What the chat's model answered.
@Describable
public struct ChatAnswer: Codable, Sendable {
    /// The answer, in the model's words.
    public var text: String
}

/// Asking the model of the agent that answers the conversation the call's chain happens in one
/// question, on its own: nothing comes before it, it's offered no tools, and nothing is said in the
/// chat. Which chat is the chain's own: it reaches no other chat's model.
public struct ChatAskEffect: ScopedEffect, Sendable {
    public enum Error: Swift.Error, Equatable, Sendable, CustomStringConvertible {
        case nothingToAsk
        case inNoChat
        case unanswered

        public var description: String {
            switch self {
            case .nothingToAsk: "there's nothing to ask"
            case .inNoChat: "this happens in no chat"
            case .unanswered: "the chat's model gave no answer"
            }
        }
    }

    public let name = "chat.request"
    public let text: String

    init(_ asking: ChatAsking) throws {
        let text = asking.text.trimmed()
        guard !text.isEmpty else { throw Error.nothingToAsk }
        self.text = text
    }

    public static func run(in token: borrowing EffectToken<ChatAskEffect>) async throws -> ChatAnswer {
        let text = token.withConfiguration { $0.text }
        guard let chain = CallChain.current, let place = chain.place else { throw Error.inNoChat }
        return ChatAnswer(
            text: try await ActorSystemDependency<Self>.current.virtualActors.ask(
                try SpaceID(chain.scope.space), try ConversationID(place), text))
    }
}

/// The models chats' bots answer with, each asked a question on its own: the model of the bot
/// that answers the chat, as its space has it now.
public struct ChatModels: Sendable {
    let endpoints: AgentModelEndpointFactory
    let temperature: Double
    let ollamaKeepAlive: String?

    public init(endpoints: AgentModelEndpointFactory, temperature: Double, ollamaKeepAlive: String?) {
        self.endpoints = endpoints
        self.temperature = temperature
        self.ollamaKeepAlive = ollamaKeepAlive
    }

    /// What the model of the space's main bot, who answers what's said to no one in particular,
    /// answers `question` with, asked on its own in `conversation`.
    func ask(_ question: String, in conversation: ConversationID, of space: SpaceID, on system: ClusterSystem)
        async throws -> String
    {
        let bot = try await Space.identified(by: space, on: system).mainBot()
        guard let model = bot.model(for: .text) else { throw ChatAskEffect.Error.unanswered }
        let endpoint = try await endpoints.endpoint(
            for: model, temperature: temperature, ollamaKeepAlive: ollamaKeepAlive)
        guard let answer = try await endpoint.answer([.prompt(try Content(question))])
        else { throw ChatAskEffect.Error.unanswered }
        return answer
    }
}
