import Foundation
import ScopedEffect
import TurgaiCalls

extension Action {
    /// Its refusal where what decides doesn't allow it: why, and exactly what was refused.
    public func refusal(_ why: String = "not allowed") throws -> EffectRefusal {
        EffectRefusal("\(why): \(self)", refused: try JSONEncoder().encode(self))
    }

    /// What `refusal` refused: none when it refused nothing written down, as a refusal that isn't
    /// an action's; refused when what it carries doesn't read as one.
    public init?(refusal: EffectRefusal) throws {
        guard !refusal.refused.isEmpty else { return nil }
        self = try JSONDecoder().decode(Action.self, from: refusal.refused)
    }
}

extension Request.Asked {
    /// It, as whoever's work asked for it is told at once: that whoever decides was asked, and
    /// what to do meanwhile, in words an agent acts on; with the request that waits for them.
    public func question() throws -> EffectQuestion {
        EffectQuestion(
            """
            Not run yet: whoever decides was asked "\(words)" and hasn't answered. Nothing failed, so \
            don't retry it or work around it. Say that you're waiting for their answer, and stop \
            here: you'll be told their answer, and go on then.
            """,
            asked: try JSONEncoder().encode(id))
    }
}

extension Request.ID {
    /// The request a question says waits for whoever decides: none when it says only its words.
    public init?(asked question: EffectQuestion) {
        guard let id = try? JSONDecoder().decode(Request.ID.self, from: question.asked) else { return nil }
        self = id
    }
}
