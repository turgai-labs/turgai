import Testing
import TurgaiCalls

@testable import TurgaiPeople

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

struct UserTests {
    /// A new person remembers what they say; a guest, whom no one signed in as, doesn't.
    /// A change sets only what it holds: a space's page order replaces that space's alone, and what
    /// it leaves unset stays.
    @Test
    func preferencesChangeOnlyWhatsSet() {
        let home = SpaceAddress("home")
        let work = SpaceAddress("work")
        let (menu, clock, notes) = (
            PreferredPage(rawValue: "menu"), PreferredPage(rawValue: "clock"), PreferredPage(rawValue: "notes")
        )
        let had = Preferences(pageOrder: [home: [menu, clock], work: [notes]])
        #expect(
            had.merging(Preferences(pageOrder: [home: [clock, menu]]))
                == Preferences(pageOrder: [home: [clock, menu], work: [notes]]))
        #expect(had.merging(Preferences()) == had)
        #expect(
            Preferences().merging(Preferences(pageOrder: [work: [notes]])) == Preferences(pageOrder: [work: [notes]]))
    }

    @Test
    func aGuestRemembersNothing() {
        #expect(UserRecord(userID: .ann).memory.remembering == .on)
        #expect(UserRecord(userID: .guest(UUID())).memory.remembering == .off)
    }
}
