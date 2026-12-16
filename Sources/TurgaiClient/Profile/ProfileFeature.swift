import ComposableArchitecture
import Foundation
import OSLog
import TurgaiModels

/// What the profile does that no one sees, as Console shows it.
private let log = Logger(subsystem: "Turgai", category: "profile")

/// The signed-in person's profile: who they are, what's remembered about them, whether what they
/// say is remembered, forgetting all of it once they say so again, and signing out. While it's
/// shown, it's joined to their memory on the app's connection, and reads it again as it changes.
@Reducer
package struct ProfileFeature {
    package init() {}

    /// What's remembered about them, as it's read.
    package enum Memory: Equatable {
        case reading
        case read(MemorySummary)
        /// It couldn't be read, and why.
        case failed(ScreenFailure)
    }

    /// Something remembered, as the profile shows it: the names down to it, and what was said for
    /// it.
    package struct MemoryLine: Equatable, Identifiable {
        /// The names down to it.
        package let path: [String]
        package let said: String

        package var id: [String] { path }
        /// The names down to it, as one label.
        package var label: String { path.joined(separator: " · ") }
    }

    /// What the memory section shows.
    package enum MemoryShown: Equatable {
        case reading
        case lines([MemoryLine])
        /// Words instead: that nothing's remembered, or why it couldn't be read.
        case note(String)
    }

    @ObservableState
    package struct State: Equatable {
        /// Who's signed in: none while no one is.
        @SharedReader(.currentUser) package var currentUser
        package var memory = Memory.reading
        /// Their preferences, the same wherever they're signed in: what speaking over a bot does
        /// while they talk with it is among them.
        @Shared(.preferences) package var preferences

        /// What speaking over a bot does: cutting in, until they choose otherwise.
        package var speakingOver: SpeakingOver { preferences.speakingOver ?? .joins }

        /// The main language they talk with bots in, kept on this device: none for the device's own.
        package var mainLanguage: String? { preferences.mainLanguage }
        /// The languages this device can hold a call in, once it says.
        package var languages: [CallLanguage] = []
        /// Whether this device can hold a call in their main language now: none until it says.
        package var languageReadiness: LanguageReadiness?
        /// Why what hears their main language wasn't downloaded, when it wasn't.
        package var languageProblem: String?
        /// Why the last change to what's remembered didn't work, when it didn't: it's as it was.
        package var problem: String?
        /// Asking whether to forget everything, while it asks.
        @Presents package var alert: AlertState<Action.Alert>?

        /// Someone's signed in: the profile is theirs.
        package var isSignedIn: Bool { currentUser != nil }
        /// What the account button and the profile show: the first letter of the name.
        package var initial: String { currentUser.map { $0.name.prefix(1).uppercased() } ?? "" }
        package var name: String { currentUser?.name ?? "" }

        package var memoryShown: MemoryShown {
            switch memory {
            case .reading: .reading
            case .read(let summary) where summary.nodes.isEmpty: .note("Nothing is remembered about you yet.")
            case .read(let summary): .lines(Self.lines(of: summary.nodes, under: []))
            case .failed(let failure): .note(failure.words)
            }
        }

        /// There's something remembered to forget.
        package var canForget: Bool {
            if case .lines = memoryShown { true } else { false }
        }

        /// Whether what they say is remembered, as the switch shows it: off until it's read.
        package var remembers: Bool {
            if case .read(let summary) = memory { summary.remembering == .on } else { false }
        }

        /// The switch can be used: once whether they're remembered is read.
        package var canSwitchRemembering: Bool {
            if case .read = memory { true } else { false }
        }

        /// What was said for each name under `path`, and under those: a name that only groups others
        /// is in their labels, not a line of its own.
        private static func lines(of nodes: [MemorySummary.Node], under path: [String]) -> [MemoryLine] {
            nodes.flatMap { node in
                let here = path + [node.name]
                let own = node.said.map { [MemoryLine(path: here, said: $0)] } ?? []
                return own + lines(of: node.children, under: here)
            }
        }
    }

    package enum Action: ViewAction {
        /// The profile is shown: it joins their memory and reads it, and reads it again as it
        /// changes, until it's closed.
        case shown
        /// The profile is closed.
        case hidden
        case memoryLoaded(MemorySummary)
        case memoryFailed(Failure)
        case alert(PresentationAction<Alert>)
        case forgotten
        /// Forgetting didn't work: it's as it was.
        case forgetFailed(Failure)
        /// Turning it on or off didn't work: it's as it was.
        case rememberingFailed(MemorySummary.Remembering, Failure)
        /// The languages this device can hold a call in.
        case languagesListed([CallLanguage])
        /// Whether it can hold one in their main language now.
        case languageReadinessRead(LanguageReadiness)
        /// What hears their main language wasn't downloaded, and why.
        case languageDownloadFailed(String)

        package enum Alert: Equatable {
            case forgetConfirmed
        }
        case delegate(Delegate)
        case view(View)

        @CasePathable
        package enum Delegate: Equatable {
            /// They asked to sign out.
            case signOut
        }

        @CasePathable
        package enum View {
            /// Forget Everything…: it's asked again.
            case forgetTapped
            /// The remembering switch, turned on or off.
            case rememberingSwitched(MemorySummary.Remembering)
            /// What speaking over the bot does in a call, as they pick it.
            case speakingOverPicked(SpeakingOver)
            /// How they talk with bots is shown: what this device can hear is read.
            case talkingShown
            /// Their main language on this device, as they pick it: none for the device's own.
            case mainLanguagePicked(String?)
            /// Download: what hears their main language is fetched onto this device.
            case downloadLanguageTapped
            /// Sign Out: they ask the app to sign them out.
            case signOutTapped
        }
    }

    private enum CancelID { case memory }

    /// Whether this device can hold a call in `language` now, read.
    private func readReadiness(of language: String?) -> Effect<Action> {
        .run { send in await send(.languageReadinessRead(await voice.readiness(language))) }
    }

    @Dependency(\.webSocketClient) package var webSocketClient
    @Dependency(\.voice) package var voice

    package var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .shown:
                state.memory = .reading
                return followMemory()

            case .hidden:
                return .cancel(id: CancelID.memory)

            case .memoryLoaded(let summary):
                state.memory = .read(summary)
                return .none

            case .memoryFailed(.screen(let failure)):
                state.memory = .failed(failure)
                return .none

            case .memoryFailed(.disconnected):
                // Joined again as the connection is back, which tells what's remembered then.
                return .none

            case .view(.forgetTapped):
                state.alert = .forgetEverything
                return .none

            case .alert(.presented(.forgetConfirmed)):
                state.problem = nil
                return .run { send in
                    do {
                        try await webSocketClient.perform(.forgetMemory)
                        await send(.forgotten)
                    } catch {
                        await send(.forgetFailed(Failure(error)))
                    }
                }

            case .alert:
                return .none

            case .forgotten:
                guard case .read(let summary) = state.memory else { return .none }
                state.memory = .read(MemorySummary(nodes: [], remembering: summary.remembering))
                return .none

            case .forgetFailed(let failure):
                state.problem = Self.notChanged(failure)
                return .none

            case .view(.rememberingSwitched(let remembering)):
                guard case .read(let summary) = state.memory, summary.remembering != remembering else { return .none }
                state.memory = .read(MemorySummary(nodes: summary.nodes, remembering: remembering))
                state.problem = nil
                return .run { send in
                    do {
                        try await webSocketClient.perform(.setRemembering(remembering))
                    } catch {
                        await send(.rememberingFailed(summary.remembering, Failure(error)))
                    }
                }

            case .rememberingFailed(let was, let failure):
                guard case .read(let summary) = state.memory else { return .none }
                state.memory = .read(MemorySummary(nodes: summary.nodes, remembering: was))
                state.problem = Self.notChanged(failure)
                return .none

            case .view(.speakingOverPicked(let picked)):
                state.$preferences.withLock { $0.speakingOver = picked }
                return .none

            case .view(.talkingShown):
                return .merge(
                    .run { send in await send(.languagesListed(await voice.languages())) },
                    readReadiness(of: state.mainLanguage))

            case .view(.mainLanguagePicked(let picked)):
                state.$preferences.withLock { $0.mainLanguage = picked }
                state.languageReadiness = nil
                state.languageProblem = nil
                return readReadiness(of: picked)

            case .view(.downloadLanguageTapped):
                state.languageReadiness = .downloading
                state.languageProblem = nil
                return .run { [language = state.mainLanguage] send in
                    do {
                        try await voice.download(language)
                        await send(.languageReadinessRead(await voice.readiness(language)))
                    } catch {
                        await send(.languageDownloadFailed(String(describing: error)))
                    }
                }

            case .languagesListed(let languages):
                state.languages = languages
                return .none

            case .languageReadinessRead(let readiness):
                state.languageReadiness = readiness
                return .none

            case .languageDownloadFailed(let why):
                state.languageReadiness = .needsDownload
                state.languageProblem = why
                return .none

            case .view(.signOutTapped):
                return .send(.delegate(.signOut))

            case .delegate:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }

    /// Why a change to what's remembered didn't happen, in words: it's as it was.
    private static func notChanged(_ failure: Failure) -> String {
        switch failure {
        case .disconnected: "It wasn't changed: the connection dropped. Try again once it's back."
        case .screen(let failure): "It wasn't changed: \(failure.words)"
        }
    }

    /// Their memory followed while the profile is shown: joined, and read again as it changes.
    private func followMemory() -> Effect<Action> {
        .run { send in
            let heard = await webSocketClient.events()
            do {
                guard let now = try await webSocketClient.join(.memory), case .memory(let summary) = now.payload else {
                    throw LiveSocketError.refused
                }
                await send(.memoryLoaded(summary))
            } catch {
                await send(.memoryFailed(Failure(error)))
            }
            for await event in heard {
                if case .memory(let summary) = event.payload { await send(.memoryLoaded(summary)) }
            }
            await Task {
                do {
                    try await webSocketClient.perform(.leave(.memory))
                } catch {
                    log.info("Memory not left: \(error, privacy: .public)")
                }
            }.value
        }
        .cancellable(id: CancelID.memory, cancelInFlight: true)
    }
}

extension AlertState where Action == ProfileFeature.Action.Alert {
    package static let forgetEverything = AlertState {
        TextState("Forget everything remembered about you?")
    } actions: {
        ButtonState(role: .destructive, action: .forgetConfirmed) { TextState("Forget Everything") }
        ButtonState(role: .cancel) { TextState("Cancel") }
    } message: {
        TextState("Your conversations stay; only what was remembered from them goes.")
    }
}
