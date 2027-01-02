import DistributedCluster
import Hail
import TurgaiCalls
import TurgaiObjects

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What every effect made on this node may do, an agent's turn or an object's code alike. An exact
/// request reaching outside is decided at once, by the space of whoever it's for: it may run; it
/// may not; or neither yet, as whoever decides was asked, and it doesn't run. Nothing here waits
/// for their answer: the space's requests hold the wait, and tell whoever's work stopped for it.
/// What Turgai's own objects, schedules and memory are asked is theirs to check, so it's granted
/// here.
public struct TurgaiAuthority: Authority {
    /// Who decides exactly a request: what the call carries, for an app with no one else deciding,
    /// or the space of whoever it's on behalf of, asked as the effect is activated.
    public enum Deciding: Sendable {
        /// From the scope the call carries, as its chain started.
        case fromTheCall
        /// By the space, as things are now: its rules for whoever it's for and what the work went
        /// through, what it agrees to without asking, and what's allowed once, which it spends.
        /// With none of those, it asks whoever decides.
        case bySpace(ClusterSystem)
    }

    let deciding: Deciding

    public init(deciding: Deciding = .fromTheCall) {
        self.deciding = deciding
    }

    /// What a tool's command made is asked for as that command, whatever it's made of: where it
    /// goes, when it says, or nowhere in particular.
    public func decision<Effect: ScopedEffect>(on effect: Effect, called command: CommandName) async -> EffectDecision {
        guard !Self.checkedWhereTheyGo.contains(ObjectIdentifier(Effect.self)) else { return .granted }
        let place = (effect as? any PlacedEffect)?.place ?? EffectPlace(words: "\(command)")
        return await decision(on: [Action(command, at: place)])
    }

    public func decision<Effect: ScopedEffect>(on effect: Effect) async -> EffectDecision {
        if let request = Self.exactRequest(effect) { return await decision(on: [request]) }
        if let composite = effect as? any CompositeScopedEffect { return await composite.decision(using: self) }
        return Self.decisionWhereItGoes(on: effect)
    }

    /// Effects that run together, as the parts of one operation: what of them reaches outside is
    /// one request to the space, decided once, and asked of whoever decides as one question.
    public func decision(onAll effects: [any ScopedEffect]) async -> EffectDecision {
        var requests: [Action] = []
        // Named as the first of them is, as a refusal says which part refused.
        var named = ""
        var decisions: [(name: String, decision: EffectDecision)] = []
        for effect in Self.parts(of: effects) {
            if let request = Self.exactRequest(effect) {
                if requests.isEmpty { named = effect.name }
                if !requests.contains(request) { requests.append(request) }
            } else {
                decisions.append((effect.name, Self.decisionWhereItGoes(on: effect)))
            }
        }
        guard !requests.isEmpty else { return .all(decisions) }
        return .all(decisions + [(named, await decision(on: requests))])
    }

    /// The effects `effects` come to: each that says where it goes, as itself, and the parts of
    /// each that doesn't.
    private static func parts(of effects: [any ScopedEffect]) -> [any ScopedEffect] {
        effects.flatMap { effect in
            guard exactRequest(effect) == nil, let composite = effect as? any CompositeScopedEffect else {
                return [effect]
            }
            return parts(of: composite.childEffects)
        }
    }

    /// An effect that doesn't reach outside: granted when it's checked where it goes, as what
    /// Turgai's own objects, schedules and memory are asked is.
    private static func decisionWhereItGoes(on effect: any ScopedEffect) -> EffectDecision {
        guard checkedWhereTheyGo.contains(ObjectIdentifier(type(of: effect))) else {
            return .denied("the '\(effect.name)' effect is not granted by this authority")
        }
        return .granted
    }

    /// Exactly `requests`, which one piece of work asks for together.
    private func decision(on requests: [Action]) async -> EffectDecision {
        guard let chain = CallChain.current else { return .denied("it's on behalf of no one") }
        switch deciding {
        case .fromTheCall:
            return requests.first { !chain.scope.allows($0) }.map(Self.refused) ?? .granted
        case .bySpace(let system):
            do {
                let space = try await Space.identified(by: chain.scope.space, on: system)
                switch try await space.decide(requests, for: chain) {
                case .allowed: return .granted
                case .refused(let request): return Self.refused(request)
                case .asked(let open): return .asked(try open.question())
                }
            } catch {
                return .denied(EffectRefusal("its space couldn't decide: \(error)"))
            }
        }
    }

    /// `request` refused, with what it is written down.
    private static func refused(_ request: Action) -> EffectDecision {
        do {
            return .denied(try request.refusal())
        } catch {
            return .denied(EffectRefusal("not allowed: \(request)"))
        }
    }

    /// The exact request an effect no command made is, when it says where it goes: asked for by its
    /// own name, and what it does there. Nothing here knows what any effect is.
    static func exactRequest(_ effect: any ScopedEffect) -> Action? {
        (effect as? any PlacedEffect).map { Action($0) }
    }

    /// The effects whose own callee checks the call: objects, by what they allow; a conversation's
    /// attachments, and a person's memory, by whose they are; reading the clock, which reaches
    /// nothing; and saying something in the chat the call happens in, or asking its model, which
    /// reaches no other.
    private static let checkedWhereTheyGo: Set<ObjectIdentifier> = [
        ObjectIdentifier(FindObjectsEffect.self), ObjectIdentifier(ListObjectsEffect.self),
        ObjectIdentifier(MakeObjectEffect.self), ObjectIdentifier(EditObjectEffect.self),
        ObjectIdentifier(ObjectDeclarationEffect.self), ObjectIdentifier(WriteObjectCodeEffect.self),
        ObjectIdentifier(EditObjectCodeEffect.self),
        ObjectIdentifier(ShareObjectEffect.self), ObjectIdentifier(UseObjectEffect.self),
        ObjectIdentifier(RemoveObjectEffect.self), ObjectIdentifier(InvokeObjectEffect.self),
        ObjectIdentifier(ToolPageEffect.self), ObjectIdentifier(RecallEffect.self),
        ObjectIdentifier(UserWorkflowEffect.self),
        ObjectIdentifier(AttachmentEffect.self), ObjectIdentifier(CoordinationEffect.self),
        ObjectIdentifier(ClockEffect.self), ObjectIdentifier(ChatSayEffect.self),
        ObjectIdentifier(ChatAskEffect.self),
    ]
}
