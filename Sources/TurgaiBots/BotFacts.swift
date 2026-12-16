public import TurgaiCalls

// What a bot keeps: where it is, what it was given and hasn't answered, and what it asked its space's
// admins for. Brought back, it goes on
// with what it owes; its agent doesn't answer the same round twice, and its room doesn't keep the
// same reply twice.

/// Something that happened to a bot.
public enum BotFact: Codable, Sendable, Equatable {
    /// It's in `Room` from now on.
    case joined(Room)
    /// It's out of its room, and owes nothing.
    case left
    /// It was given a round to answer.
    case given(Round)
    /// Rounds ended: with its reply, or with none.
    case answered(Rounds)
    /// Its room was emptied: it owes nothing.
    case emptied
    /// It asked its space's admins for what its scope didn't allow: it goes on once they answer.
    case asked(AccessRequestID)
}

/// What a bot's facts come to.
public struct BotState: Hashable, Codable, Sendable {
    /// The room it's in: none before it joins one, or once it has left.
    public internal(set) var room: Room?
    /// The rounds it was given and hasn't answered, in the order given.
    public internal(set) var owed: [Round] = []
    /// What it asked its space's admins for, and they haven't answered yet.
    public internal(set) var asked: Set<AccessRequestID> = []

    public init() {}

    public mutating func apply(_ fact: BotFact) {
        switch fact {
        case .joined(let room): self.room = room
        case .left:
            room = nil
            owed.removeAll()
        case .given(let round):
            if !owed.contains(where: { $0.id == round.id }) { owed.append(round) }
            if case .answered(let request, _) = round.opening { asked.remove(request.id) }
        case .answered(let rounds):
            owed.removeAll { rounds.all.contains($0.id) }
        case .emptied:
            owed.removeAll()
        case .asked(let request):
            asked.insert(request)
        }
    }

    /// It after `facts`, in order.
    public func applying(_ facts: [BotFact]) -> BotState {
        var next = self
        for fact in facts { next.apply(fact) }
        return next
    }

    /// It joining `room`: nothing new when it's there already.
    public func joining(_ room: Room) -> [BotFact] {
        self.room == room ? [] : [.joined(room)]
    }

    /// It given `round`: nothing new when it owes it already.
    public func given(_ round: Round) -> [BotFact] {
        owed.contains { $0.id == round.id } ? [] : [.given(round)]
    }

    /// `rounds` ended: nothing new when it owes none of them.
    public func answering(_ rounds: Rounds) -> [BotFact] {
        owed.contains { rounds.all.contains($0.id) } ? [.answered(rounds)] : []
    }
}
