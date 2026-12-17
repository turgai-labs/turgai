public import DistributedCluster
public import TurgaiBots
public import TurgaiCalls
public import TurgaiConversations
public import TurgaiObjects
public import VirtualActors

extension Spaces {
    /// A node's spaces, reached where they run: what each thing a space owns is given, as it's
    /// made, to reach its own.
    public static let onThisCluster = Spaces { address, system in
        try await SpaceID(address).reference(on: system)
    }
}

extension VirtualActorMakers {
    /// How a node makes what a space owns that reaches its space: a conversation, a bot in one, an
    /// object, and the objects made there. Each knows which it is, and which space is its own, from
    /// its id; how a space is reached is the node's to give. Every node that runs Turgai's actors is
    /// told this as its plugin is made.
    public mutating func registerSpaceActors(reaching spaces: Spaces = .onThisCluster) {
        register(Conversation.self) { actorSystem, id in
            try await Conversation(actorSystem: actorSystem, id: id, spaces: spaces)
        }
        register(ConversationBot.self) { actorSystem, id in
            try await ConversationBot(actorSystem: actorSystem, id: id, spaces: spaces)
        }
        register(DynamicObject.self) { actorSystem, id in
            try await DynamicObject(actorSystem: actorSystem, id: id, spaces: spaces)
        }
        register(DynamicObjects.self) { actorSystem, id in
            try await DynamicObjects(actorSystem: actorSystem, id: id, spaces: spaces)
        }
    }
}
