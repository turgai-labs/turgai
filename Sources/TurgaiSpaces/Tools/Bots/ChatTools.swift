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
/// what it asks the chat's agent. Its code never names the chat; the call's chain says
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
            "Ask the agent that answers this chat one question: it answers as it does in the chat, with what it can do, and nothing is said in the chat."
    )
    public func ask(_ asking: ChatAsking) throws -> ChatAskEffect {
        try ChatAskEffect(asking)
    }

    /// What was said.
    public func render(_ said: ChatSaid) -> ToolOutput {
        .text("Said: \(said.text)")
    }

    /// What the chat's agent answered.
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

/// A question for the agent that answers the chat.
@Generable(description: "A question for the agent that answers the chat.")
@Describable
public struct ChatAsking: Sendable {
    /// The question, with all it's about.
    @Guide(description: "The question, with all it's about.")
    public var text: String
}

/// What the chat's agent answered.
@Describable
public struct ChatAnswer: Codable, Sendable {
    /// The answer, in the model's words.
    public var text: String
}

/// Asking the agent that answers the conversation the call's chain happens in one question: it
/// answers as an agent asked anywhere does, and nothing is said in the chat. Which chat is the
/// chain's own: it reaches no other chat's agent.
public struct ChatAskEffect: ScopedEffect, Sendable {
    public enum Error: Swift.Error, Equatable, Sendable, CustomStringConvertible {
        case nothingToAsk
        case inNoChat
        case unanswered

        public var description: String {
            switch self {
            case .nothingToAsk: "there's nothing to ask"
            case .inNoChat: "this happens in no chat"
            case .unanswered: "the chat's agent gave no answer"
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
