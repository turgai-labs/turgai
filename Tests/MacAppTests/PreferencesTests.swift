import Testing
import TurgaiModels

@testable import TurgaiClient

/// The person's preferences are one, each kept where it belongs: with their account, sent to the
/// server; or on this device, never sent.
struct PreferencesTests {
    private let home = SpaceID(rawValue: "home")
    private let clock = MadeObjectID(rawValue: "clock")

    @Test("what's kept with the account and what's kept on the device read as one")
    func readAsOne() {
        let work = SpaceID(rawValue: "work")
        let preferences = TurgaiClient.Preferences(
            account: TurgaiModels.Preferences(speakingOver: .waits), mainLanguage: "ru-RU", lastSpace: work)
        #expect(preferences == TurgaiClient.Preferences(speakingOver: .waits, mainLanguage: "ru-RU", lastSpace: work))
    }

    @Test("only what's kept with the account, and changed, is sent: the main language never is")
    func onlyTheAccountsChangesAreSent() {
        let was = TurgaiModels.Preferences(pageOrder: [home: [clock]], speakingOver: .interrupts)
        var now = TurgaiClient.Preferences(account: was, mainLanguage: nil, lastSpace: nil)

        now.mainLanguage = "ru-RU"
        #expect(now.accountChange(from: was) == TurgaiModels.Preferences())

        now.speakingOver = .waits
        #expect(now.accountChange(from: was) == TurgaiModels.Preferences(speakingOver: .waits))
    }
}
