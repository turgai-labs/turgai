import Hail
import TurgaiEssentials

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A bot, by the id it's given as it's added: it stays the same whatever it's called.

/// What a bot is called, as people see and mention it.
public struct BotName: Hashable, Codable, Sendable, CustomStringConvertible {
    public static let maximumLength = 80

    public let rawValue: String

    /// The name `written`, without the space around it: none when there's nothing, or too much.
    public init?(_ written: String) {
        let name = written.trimmed()
        guard !name.isEmpty, name.count <= Self.maximumLength else { return nil }
        self.rawValue = name
    }

    public var description: String { rawValue }
}

/// A model, by the name where it runs knows it by.
public struct ModelName: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String

    /// The name `written`, without the space around it: none when there's nothing.
    public init?(_ written: String) {
        let name = written.trimmed()
        guard !name.isEmpty else { return nil }
        self.rawValue = name
    }

    public var description: String { rawValue }
}

/// A model of a bot: where it runs and how it's reached, which of the models there, and what it
/// can do.
public struct BotModel: Hashable, Codable, Sendable {
    public var location: AgentProviderConfiguration
    public var name: ModelName
    public var abilities: Set<Ability>

    public init(location: AgentProviderConfiguration, name: ModelName, abilities: Set<Ability>) {
        self.location = location
        self.name = name
        self.abilities = abilities
    }
}

/// A bot of a space: who it is, how it behaves, and its models, in the order they're preferred:
/// the first that can does each thing.
public struct Bot: Hashable, Codable, Sendable, Identifiable {
    public let id: BotID
    public var name: BotName
    public var instructions: String
    public var models: NonEmpty<[BotModel]>

    public init(id: BotID = BotID(), name: BotName, instructions: String, models: NonEmpty<[BotModel]>) {
        self.id = id
        self.name = name
        self.instructions = instructions
        self.models = models
    }

    /// Its model that's named `model`: none when it has no such model.
    public func model(named model: AgentModel) throws -> BotModel? {
        try models.first(where: { try $0.agentModel == model })
    }

    /// Its model for `ability`: the first of its models that has it; none when none can.
    public func model(for ability: Ability) -> BotModel? {
        models.first(where: { $0.abilities.contains(ability) })
    }

    /// Its models, as its agent uses them.
    public var agentModels: NonEmpty<[Model]> {
        get throws { try models.map { Model(id: try $0.agentModel, abilities: $0.abilities) } }
    }
}
