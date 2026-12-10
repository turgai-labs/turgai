#if os(iOS)
    import ComposableArchitecture
    import SwiftUI
    import TurgaiDesign
    import TurgaiClient

    /// Turgai on an iPhone: a client of a server it's told the address of, then signed in to.
    public struct TurgaiPhoneScenes: Scene {
        @State private var store = Self.store()

        public init() {}

        public var body: some Scene {
            WindowGroup {
                PhoneRoot(store: store)
            }
        }

        /// The app's store, from its first state: the server chosen before, when one was, read before
        /// anything's shown; none until one's chosen.
        @MainActor
        private static func store() -> StoreOf<AppFeature> {
            let chosen = ServerChoice.liveValue.load().map(ServerFeature.Server.elsewhere)
            return Store(initialState: AppFeature.State(server: chosen)) {
                AppFeature()
            } withDependencies: {
                AppFeature.prepare(&$0)
            }
        }
    }
#endif
