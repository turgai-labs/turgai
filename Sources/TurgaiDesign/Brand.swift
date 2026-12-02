import SwiftUI

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// Turgai's colors, each its palette swatch.
extension Color {
    package static let turgaiAccent = Color(Palette.accent)
    package static let turgaiCanvas = Color(Palette.canvas)
    package static let signalCoral = Color(Palette.coral)
    package static let signalYellow = Color(Palette.yellow)
    package static let signalBlue = Color(Palette.blue)
    /// Each signal's deep shade, for its lines and text on the surface: dark enough to read in the
    /// light theme, the signal itself in the dark one.
    package static let signalCoralDeep = Color(Palette.coralDeep)
    package static let signalYellowDeep = Color(Palette.yellowDeep)
    package static let signalBlueDeep = Color(Palette.blueDeep)

    /// A message's background, as the web's: its signal color, 78% of it over the surface.
    package static let bubbleYours = Color(Palette.bubbleYours)
    package static let bubbleAgent = Color(Palette.bubbleAgent)
    package static let bubbleSomeoneElse = Color(Palette.bubbleSomeoneElse)
    /// Text on yellow and coral: the light theme's ink in both, which the dark one's isn't readable on.
    package static let inkOnSignal = Color(Palette.inkOnSignal)

    package init(light: UInt32, dark: UInt32) {
        #if os(macOS)
            self.init(
                nsColor: NSColor(name: nil) { appearance in
                    let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                    return NSColor(
                        srgbRed: Self.red(isDark ? dark : light), green: Self.green(isDark ? dark : light),
                        blue: Self.blue(isDark ? dark : light), alpha: 1)
                })
        #else
            self.init(
                uiColor: UIColor { traits in
                    let hex = traits.userInterfaceStyle == .dark ? dark : light
                    return UIColor(red: Self.red(hex), green: Self.green(hex), blue: Self.blue(hex), alpha: 1)
                })
        #endif
    }

    private static func red(_ hex: UInt32) -> CGFloat { CGFloat((hex >> 16) & 0xFF) / 255 }
    private static func green(_ hex: UInt32) -> CGFloat { CGFloat((hex >> 8) & 0xFF) / 255 }
    private static func blue(_ hex: UInt32) -> CGFloat { CGFloat(hex & 0xFF) / 255 }
}

/// Turgai's spacing: each step one relationship, the same everywhere, so how near two things are
/// says how much they belong together. Inside a group is always clearly less than around it.
/// Margins aren't here: a screen's content sits on the platform's own (`scenePadding`).
package enum Spacing {
    /// Inside one item: a title and the line under it; an icon and its word.
    package static let tight: CGFloat = 4
    /// A label to what it labels; things packed in a row, like chips or a field and its button.
    package static let small: CGFloat = 8
    /// Between the items of a group: rows, messages from different people.
    package static let medium: CGFloat = 12
    /// Inside a surface, between its edge and what it holds: a card, a tile, a bubble.
    package static let large: CGFloat = 16
    /// Between groups: a screen's sections.
    package static let section: CGFloat = 24
    /// Air: a screen's opening and closing, and around what stands alone, like a card or a hero.
    package static let page: CGFloat = 32
}

/// Turgai's corners: a stamp's, barely rounded; a panel's, which what's inset in it follows,
/// concentric, its corner less its inset; a well of text inside a card; a card's.
package enum Corner {
    package static let stamp: CGFloat = 3
    package static let panel: CGFloat = 16
    /// A tile's: a widget's card, rounder than a panel's.
    package static let tile: CGFloat = 22
    package static let well: CGFloat = 8
    package static let card: CGFloat = 32
}

/// Turgai's sizes at the default text size. Each sits beside text, so a view scales it with that
/// text's style (`@ScaledMetric`): with larger text, it grows with it.
package enum Size {
    /// A glyph beside a name.
    package static let glyph: CGFloat = 16
    /// A dot saying something's new.
    package static let dot: CGFloat = 8
    /// A space's mark, a person's in a toolbar, and a glyph button beside them.
    package static let mark: CGFloat = 30
    /// What a finger presses: a control's height and the send button's side.
    package static let control: CGFloat = 44
    /// A stamp at the head of a card or a profile, and an empty screen's mark.
    package static let avatar: CGFloat = 56
    /// How wide a message runs before it wraps.
    package static let readable: CGFloat = 520
    /// How wide a card, or details beside what they're about, run.
    package static let card: CGFloat = 420
    /// How wide a short note beside what it's about runs.
    package static let note: CGFloat = 280
    /// How wide the conversations panel is.
    package static let panel: CGFloat = 300
}

extension Image {
    /// The skylark, Turgai's mark: a template image, tinted by its foreground style.
    package static let skylark = Image("Skylark", bundle: .module)
}

#if os(macOS)
    extension NSImage {
        /// The skylark, as AppKit draws it, such as in the menu bar.
        package static var skylark: NSImage { Bundle.module.image(forResource: "Skylark") ?? NSImage() }
    }
#endif

/// How a stamp leans, as the web's do: up to 2.4° either way, the same for the same seed. A long
/// stamp leans less, so its ends lift no further apart than a short one's.
package struct Lean: Equatable {
    /// How far its ends may lift apart, in points.
    private static let mostLift: CGFloat = 6

    /// Its angle, for a stamp short enough to take it whole.
    package let degrees: Double

    package init(degrees: Double) {
        self.degrees = degrees
    }

    /// The lean the web works out for `seed`: between −2.4° and 2.4°.
    package init(seed: String) {
        let hash = seed.utf16.reduce(Int32(0)) { hash, unit in (hash &<< 5) &- hash &+ Int32(unit) }
        degrees = Double(Int(hash.magnitude % 49) - 24) / 10
    }

    /// Its angle across `width`: its own, or less, so its ends lift no more than `mostLift` apart.
    package func angle(across width: CGFloat) -> Angle {
        let most = Angle.radians(asin(min(1, Self.mostLift / max(width, 1))))
        return .degrees(min(abs(degrees), most.degrees) * (degrees < 0 ? -1 : 1))
    }
}

/// Turgai's stamp, behind what it marks: a nearly square block of `color`, leaning by `lean`.
package struct StampBackground: View {
    package let color: Color
    package let lean: Lean

    package init(color: Color, lean: Lean) {
        self.color = color
        self.lean = lean
    }

    package var body: some View {
        GeometryReader { geometry in
            RoundedRectangle(cornerRadius: Corner.stamp).fill(color).rotationEffect(
                lean.angle(across: geometry.size.width))
        }
    }
}

extension SpaceHue {
    /// Its signal color.
    package var color: Color {
        switch self {
        case .coral: .signalCoral
        case .yellow: .signalYellow
        case .blue: .signalBlue
        }
    }

    /// Its lines and text on the surface: its deep shade.
    package var deep: Color {
        switch self {
        case .coral: .signalCoralDeep
        case .yellow: .signalYellowDeep
        case .blue: .signalBlueDeep
        }
    }

    /// Text on a stamp of it: the light theme's ink on coral and yellow, white on blue.
    package var ink: Color {
        switch self {
        case .coral, .yellow: .inkOnSignal
        case .blue: .white
        }
    }
}

/// A stamp's outline, leaning by `lean`, in `color`: a stamp not filled in.
package struct StampOutline: View {
    package let color: Color
    package let lean: Lean

    package init(color: Color, lean: Lean) {
        self.color = color
        self.lean = lean
    }

    package var body: some View {
        GeometryReader { geometry in
            RoundedRectangle(cornerRadius: Corner.stamp)
                .strokeBorder(color, lineWidth: 1.5)
                .rotationEffect(lean.angle(across: geometry.size.width))
        }
    }
}

/// Turgai's geometry for working screens: a block in the shown space's color, tilted into the top
/// right corner and cut off by it; a yellow square and a blue bar on the left, which the panel's
/// glass blurs into itself.
package struct WorkingField: View {
    package let hue: SpaceHue

    package init(hue: SpaceHue) {
        self.hue = hue
    }

    package var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            // Each block in proportion to the screen's shorter side, so a small screen and a large
            // one show the same picture.
            let unit = min(size.width, size.height)
            ZStack {
                Color.turgaiCanvas
                Rectangle()
                    .fill(hue.color)
                    .frame(width: unit * 0.44, height: unit * 0.21)
                    .rotationEffect(.degrees(-9))
                    .position(x: size.width - unit * 0.08, y: unit * 0.03)
                Rectangle()
                    .fill(Color.signalYellow.opacity(0.55))
                    .frame(width: unit * 0.16, height: unit * 0.16)
                    .rotationEffect(.degrees(14))
                    .position(x: unit * 0.08, y: unit * 0.34)
                Rectangle()
                    .fill(Color.signalBlue.opacity(0.22))
                    .frame(width: unit * 0.39, height: unit * 0.11)
                    .rotationEffect(.degrees(7))
                    .position(x: unit * 0.19, y: size.height - unit * 0.21)
            }
            .animation(.easeInOut(duration: 0.3), value: hue)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// A field for what's typed exactly as it's meant: a username, an address, a model's name, an
    /// id. Nothing in it is corrected, nor, on a phone, capitalized.
    package func typedVerbatim() -> some View {
        #if os(iOS)
            textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
            autocorrectionDisabled()
        #endif
    }
}

/// A small control made a finger's worth to press: its tappable area at least `Size.control`
/// square around what's drawn, `side` points across, without changing its size or layout.
package struct TapArea: ViewModifier {
    let side: CGFloat
    @ScaledMetric(relativeTo: .body) private var control = Size.control

    package func body(content: Content) -> some View {
        content.contentShape(.rect.inset(by: min(0, (side - control) / 2)))
    }
}

extension View {
    /// Its tappable area at least a finger's worth around it, `side` points across as drawn.
    package func tapArea(around side: CGFloat) -> some View {
        modifier(TapArea(side: side))
    }
}

extension EnvironmentValues {
    /// Above and below a row's text: a pointer's worth by default; a finger's where people touch,
    /// as a touch screen's app sets it.
    @Entry package var rowInset: CGFloat = Spacing.tight
}

/// Turgai's type: the parts text plays, each set once on a platform text style, so it reads at
/// the platform's sizes and grows with the person's text size. Views say which part their text
/// plays, never a size or a weight; a screen uses a few, far enough apart to tell.
extension Font {
    /// The one name a screen is about: a space, the person, the sign-in's statement.
    package static let display = TypeRole.display.font
    /// A sheet's or a card's subject: a space in its settings, an object, a step's heading.
    package static let heading = TypeRole.heading.font
    /// The lead line of an item with more under it: a task in its info, a turn's summary; and what a
    /// button says.
    package static let sectionTitle = TypeRole.title.font
    package static let value = TypeRole.value.font
    package static let strong = TypeRole.strong.font
    /// What's read: messages, rows, values.
    package static let text = TypeRole.text.font
    /// What's said about something: a line under a statement, notices, descriptions, errors.
    package static let support = TypeRole.support.font
    /// Small facts: times, counts, who said it. Its digits keep their width, so changing numbers
    /// don't jump.
    package static let meta = TypeRole.meta.font
    /// Code, links and ids, as typed.
    package static let code = TypeRole.code.font
    /// A label's letters; `asLabel()` sets them as one.
    package static let label = TypeRole.label.font
    /// A stamp's letter, as Turgai stamps them, heavy and condensed: on a tile's stamp, and on a
    /// heading's.
    package static let mark = Font.title3.weight(.heavy).width(.condensed)
    package static let markLarge = Font.title.weight(.heavy).width(.condensed)
    /// A glyph that's a button of its own on the panel, as big as a space's stamp beside it: the
    /// sidebar's, a space made or joined, and every space.
    package static let panelGlyph = Font.title3
}

/// A label: small capitals, spaced 6% of their size apart so they don't clump, and muted, so they
/// signpost what's under them without competing with it.
private struct LabelType: ViewModifier {
    @ScaledMetric(relativeTo: .caption) private var tracking: CGFloat = 0.72

    func body(content: Content) -> some View {
        content
            .font(.label)
            .textCase(.uppercase)
            .tracking(tracking)
            .foregroundStyle(.secondary)
    }
}

extension View {
    /// Set as a label, over what it signposts.
    package func asLabel() -> some View { modifier(LabelType()) }
}

/// The primary action, as the design system draws it: a yellow pill, ink words, as wide as it's
/// let be; pressed, it gives a little.
package struct PrimaryPill: ButtonStyle {
    @ScaledMetric(relativeTo: .body) private var height = Size.control
    @Environment(\.isEnabled) private var isEnabled

    package init() {}

    package func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.strong)
            .foregroundStyle(Color.inkOnSignal)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(Color.signalYellow.opacity(isEnabled ? 1 : 0.4), in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(.capsule)
    }
}
