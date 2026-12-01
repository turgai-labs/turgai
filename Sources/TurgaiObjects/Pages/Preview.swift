import DiscoverableActors

/// A page's preview: its size, and what it shows drawn at that size, only what's read at a glance.
@Describable
public enum Preview: Codable, Sendable, Equatable {
    /// A square, 160 by 160 points.
    case small(PreviewLayout)
    /// A rectangle as wide as two small ones side by side, 340 by 160 points.
    case medium(PreviewLayout)

    /// What it shows, whatever its size.
    public var layout: PreviewLayout {
        switch self {
        case .small(let layout), .medium(let layout): layout
        }
    }
}
