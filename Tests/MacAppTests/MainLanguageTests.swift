import ComposableArchitecture
import Foundation
import Testing
import TurgaiModels

@testable import TurgaiClient

/// The main language they talk with bots in is this device's to keep: the profile lists what the
/// device can hear, says whether it can hear the one picked now, and downloads what it needs.
@MainActor
struct MainLanguageTests {
    private let english = CallLanguage(id: "en-US", name: "English (United States)")
    private let russian = CallLanguage(id: "ru-RU", name: "Russian (Russia)")

    /// Shown, it lists what this device can hear, and says whether it can hear the device's own
    /// language, which is theirs until they pick one.
    @Test
    func shownItListsWhatTheDeviceCanHear() async {
        let asked = LockIsolated<[String?]>([])
        let store = TestStore(initialState: ProfileFeature.State()) {
            ProfileFeature()
        } withDependencies: {
            $0.voice.languages = { [english, russian] }
            $0.voice.readiness = { language in
                asked.withValue { $0.append(language) }
                return .ready
            }
        }

        await store.send(.view(.talkingShown))
        await store.receive(\.languagesListed) { $0.languages = [english, russian] }
        await store.receive(\.languageReadinessRead) { $0.languageReadiness = .ready }
        #expect(asked.value == [nil])
    }

    /// Picked, a language is kept on this device, and the device says whether it can hear it:
    /// one it can't yet is downloaded when they ask, and then it can.
    @Test
    func aLanguageItCantHearYetIsDownloaded() async {
        let downloaded = LockIsolated<[String?]>([])
        let store = TestStore(initialState: ProfileFeature.State()) {
            ProfileFeature()
        } withDependencies: {
            $0.voice.readiness = { language in downloaded.value.contains(language) ? .ready : .needsDownload }
            $0.voice.download = { language in downloaded.withValue { $0.append(language) } }
        }

        await store.send(.view(.mainLanguagePicked("ru-RU"))) { $0.$preferences.withLock { $0.mainLanguage = "ru-RU" } }
        await store.receive(\.languageReadinessRead) { $0.languageReadiness = .needsDownload }

        await store.send(.view(.downloadLanguageTapped)) { $0.languageReadiness = .downloading }
        await store.receive(\.languageReadinessRead) { $0.languageReadiness = .ready }
        #expect(downloaded.value == ["ru-RU"])
    }

    /// A download that fails says why, and can be asked for again.
    @Test
    func aDownloadThatFailsSaysWhy() async {
        struct Offline: Error, CustomStringConvertible {
            var description: String { "No connection." }
        }
        var state = ProfileFeature.State()
        state.languageReadiness = .needsDownload
        let store = TestStore(initialState: state) {
            ProfileFeature()
        } withDependencies: {
            $0.voice.download = { _ in throw Offline() }
        }

        await store.send(.view(.downloadLanguageTapped)) { $0.languageReadiness = .downloading }
        await store.receive(\.languageDownloadFailed) {
            $0.languageReadiness = .needsDownload
            $0.languageProblem = "No connection."
        }
    }
}
