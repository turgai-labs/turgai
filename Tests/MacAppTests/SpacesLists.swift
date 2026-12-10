import IdentifiedCollections
import TurgaiClient
import TurgaiDesign
import TurgaiModels

/// The sidebar's lists as the tests set them: either part set makes them read, with the other as
/// it is, none until it's set.
extension LoadingState where Loaded == SpacesFeature.Lists {
    var spaces: [SpaceSummary] {
        get { loaded?.spaces ?? [] }
        set { self = .loaded(SpacesFeature.Lists(spaces: newValue, conversations: conversations)) }
    }

    var conversations: IdentifiedArrayOf<SpacesFeature.Row> {
        get { loaded?.conversations ?? [] }
        set { self = .loaded(SpacesFeature.Lists(spaces: spaces, conversations: newValue)) }
    }
}
