import Testing

@testable import TurgaiPeople

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

struct UserTests {
    /// A new person remembers what they say; a guest, whom no one signed in as, doesn't.
    @Test
    func aGuestRemembersNothing() {
        #expect(UserRecord(userID: .ann).memory.remembering == .on)
        #expect(UserRecord(userID: .guest(UUID())).memory.remembering == .off)
    }
}
