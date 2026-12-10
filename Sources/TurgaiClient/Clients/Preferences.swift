import TurgaiModels

/// The person's preferences, as the app holds them: each kept where it belongs. Most are kept with
/// their account, the same on each device they sign in on; some are kept on this device, as what
/// they need is on it.
package struct Preferences: Equatable, Sendable {
    /// Kept with their account: each space's pages in the order they put them.
    package var pageOrder: [SpaceID: [MadeObjectID]]?
    /// Kept with their account: what speaking over a bot does while they talk with it, none until
    /// they choose.
    package var speakingOver: SpeakingOver?
    /// Kept on this device: the main language they talk with bots in, as what hears it is downloaded
    /// to each device. None for the device's own.
    package var mainLanguage: String?
    /// Kept on this device: the space shown last, shown again as the app opens. None until one's
    /// shown.
    package var lastSpace: SpaceID?

    package init(
        pageOrder: [SpaceID: [MadeObjectID]]? = nil, speakingOver: SpeakingOver? = nil, mainLanguage: String? = nil,
        lastSpace: SpaceID? = nil
    ) {
        self.pageOrder = pageOrder
        self.speakingOver = speakingOver
        self.mainLanguage = mainLanguage
        self.lastSpace = lastSpace
    }
}

extension Preferences {
    /// What's kept with their account, as `account` says, and the main language and the last space
    /// kept on this device.
    init(account: TurgaiModels.Preferences, mainLanguage: String?, lastSpace: SpaceID?) {
        self.init(
            pageOrder: account.pageOrder, speakingOver: account.speakingOver, mainLanguage: mainLanguage,
            lastSpace: lastSpace)
    }

    /// What's kept with their account, that differs from what it was, `was`: nothing where nothing
    /// does.
    func accountChange(from was: TurgaiModels.Preferences) -> TurgaiModels.Preferences {
        let orders = pageOrder?.filter { was.pageOrder?[$0.key] != $0.value } ?? [:]
        return TurgaiModels.Preferences(
            pageOrder: orders.isEmpty ? nil : orders, speakingOver: speakingOver == was.speakingOver ? nil : speakingOver)
    }
}
