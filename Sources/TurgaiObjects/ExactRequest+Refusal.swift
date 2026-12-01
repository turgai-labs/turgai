import ScopedEffect
import TurgaiCalls

extension ExactRequest {
    /// Its refusal where the scope it ran in doesn't allow it: why, and exactly what was refused,
    /// with the request that waits for whoever decides, when one does.
    public func refusal(waitingOn id: AccessRequestID?) throws -> EffectRefusal {
        EffectRefusal(
            "not allowed in this scope, so this space's admins are asked to allow it: \(self)",
            refused: try refused(waitingOn: id))
    }

    /// What `refusal` refused: none when it refused nothing written down, as a refusal that isn't
    /// an exact request's; refused when what it carries doesn't read as one.
    public init?(refusal: EffectRefusal) throws {
        guard !refusal.refused.isEmpty else { return nil }
        try self.init(refused: refusal.refused)
    }
}

extension PendingRequest {
    /// The request `refusal` waits on, when it refused an exact request while whoever decides is
    /// asked.
    public init?(refusal: EffectRefusal) throws {
        guard !refusal.refused.isEmpty else { return nil }
        try self.init(refused: refusal.refused)
    }
}
