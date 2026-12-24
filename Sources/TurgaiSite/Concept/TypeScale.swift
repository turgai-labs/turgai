/// The type Turgai's screens are set in: Geist in five sizes and two weights, kept "for now", plus the display size
/// for the one thing that leads on a screen you glance at, and a code face not chosen yet. A maker picks a step,
/// never a size.
enum TypeStep {
    /// 128, only for the one thing that leads on a screen you glance at.
    case display
    /// 68, the brand size.
    case hero
    /// 34, a page's title.
    case headline
    /// 24, a section's title.
    case title
    /// 17, words and values.
    case text
    /// 14 in capitals, a label.
    case sign
    /// 14, helpers and metadata.
    case small
    /// The system's monospace, until one is chosen.
    case code

    /// How the concept names it: "Hero · 68 pt · bold".
    var name: String {
        switch self {
        case .display: "Display"
        case .hero: "Hero"
        case .headline: "Headline"
        case .title: "Title"
        case .text: "Text"
        case .sign: "Sign"
        case .small: "Small"
        case .code: "Code"
        }
    }

    var size: Double {
        switch self {
        case .display: 128
        case .hero: 68
        case .headline: 34
        case .title: 24
        case .text: 17
        case .sign, .small: 14
        case .code: 15
        }
    }

    var lineHeight: Double {
        switch self {
        case .display: 128
        case .hero: 68
        case .headline: 40
        case .title: 28
        case .text: 24
        case .sign, .small: 20
        case .code: 22
        }
    }

    var bold: Bool {
        switch self {
        case .display, .hero, .headline, .sign: true
        case .title, .text, .small, .code: false
        }
    }

    /// Letter-spacing, in ems: tight for the big sizes, open for the capitals.
    var tracking: Double {
        switch self {
        case .display, .hero: -0.04
        case .headline: -0.03
        case .title: -0.02
        case .text: -0.01
        case .sign: 0.06
        case .small, .code: 0
        }
    }

    /// The step as CSS declarations, figures tabular.
    var css: String {
        switch self {
        case .code:
            "font: 400 15px/22px ui-monospace, 'SF Mono', Menlo, monospace"
        default:
            "font: \(bold ? 700 : 400) \(size.cssNumber)px/\(lineHeight.cssNumber)px 'Geist B'; letter-spacing: \(tracking.cssNumber)em; font-feature-settings: 'tnum'"
        }
    }
}
