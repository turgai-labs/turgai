import Testing
import TurgaiCalls
import TurgaiPeople
import TurgaiSpaces

@testable import TurgaiObjects

@Suite("Who may read and write an object")
struct AccessTests {
    private let family = SpaceID()
    private var dad: CallScope { CallScope.admin(UserID.dad, in: family) }
    private var mom: CallScope { CallScope.admin(UserID.mom, in: family) }
    private var kid: CallScope { CallScope.member(UserID.kid, in: family) }

    @Test
    func aNewObjectIsItsMakersAlone() {
        let access = Access(madeBy: dad.asker)

        #expect(access.allows(dad, .write))
        #expect(!access.allows(mom, .read))
        #expect(!access.allows(kid, .read))
        // In another chat, still his.
        #expect(
            access.allows(CallScope.member(UserID.dad, in: SpaceID()), .write))
    }

    @Test
    func sharedWithTheMembersTheyReadAndItsDecidersWrite() {
        let access = Access(madeBy: dad.asker)
            .sharing(with: .group(family.address, .members), .read)
            .sharing(with: .deciders(of: family.address), .write)

        #expect(access.allows(kid, .read))
        #expect(!access.allows(kid, .write))
        #expect(access.allows(mom, .write))
        // Someone not in the family's chat, for that call, isn't in it.
        #expect(
            !access.allows(CallScope.member(UserID.kid, in: SpaceID()), .read))
    }

    /// A call for `scope` that no actor made, as an object it reaches sees it.
    private func reached(_ scope: CallScope) -> Reached {
        Reached(chain: .start(scope, in: nil), asker: scope.asker, caller: nil)
    }

    @Test
    func onlyWhoMayWriteItShares() throws {
        var object = DynamicObjectState.unmade
        object = object.applying(
            try object.adopting(
                BehaviorID(rawValue: "List"), try Script(code: "actor List {}", type: "List"), starts: [:],
                by: reached(dad)))

        #expect(throws: NotAllowed(.write)) {
            try object.live.sharing(with: .group(family.address, .members), .read, by: reached(kid))
        }
        object = object.applying(
            try object.live.sharing(with: .group(family.address, .members), .read, by: reached(dad)))
        #expect(try object.live.access.allows(kid, .read))
    }

    @Test
    func anObjectNotMadeYetIsTheCallersToMake() throws {
        let object = DynamicObjectState.unmade

        #expect(object.access(for: .start(kid, in: nil)).allows(kid, .write))
        #expect(!object.access(for: .start(kid, in: nil)).allows(dad, .read))
        // Whoever gives it code first is its maker.
        let made = object.applying(
            try object.adopting(
                BehaviorID(rawValue: "List"), try Script(code: "actor List {}", type: "List"), starts: [:],
                by: reached(kid)))
        #expect(try made.live.access == Access(madeBy: kid.asker))
        #expect(!made.access(for: .start(dad, in: nil)).allows(dad, .read))
    }
}
