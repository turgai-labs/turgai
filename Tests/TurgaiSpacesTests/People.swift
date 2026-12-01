import TurgaiCalls
import TurgaiPeople
import TurgaiSpaces

/// The people the tests are about, each a Telegram user of their own.
extension UserID {
    static let ann = UserID.telegram(1)
    static let bob = UserID.telegram(2)
}

/// Whom a test's calls are on behalf of, as a space settles it.
extension CallScope {
    /// `person` in `space` as one of its members: in its members group, with what that may.
    static func member(_ person: UserID, in space: SpaceID, granted: Set<Grant> = []) -> CallScope {
        CallScope(person.actor, in: space.address, may: .members, groups: [.members], granted: granted, allowedOnce: [])
    }

    /// `person` in `space` as one of its admins: they may everything, and are in every group.
    static func admin(_ person: UserID, in space: SpaceID, granted: Set<Grant> = []) -> CallScope {
        CallScope(person.actor, in: space.address, may: .all, groups: [.members], granted: granted, allowedOnce: [])
    }
}
