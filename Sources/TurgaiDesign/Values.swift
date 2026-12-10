import SwiftUI

// Turgai's design system as data: every colour, every part text plays and every step of space,
// each with what it's for. The app draws with them; the design book is written from them, so the
// two never differ.

/// A colour: what it's called, what it's for, and its value in the light theme and the dark one.
package struct Swatch: Sendable, Identifiable, Equatable {
    package let name: String
    package let use: String
    package let light: UInt32
    package let dark: UInt32

    package var id: String { name }
}

extension Color {
    package init(_ swatch: Swatch) {
        self.init(light: swatch.light, dark: swatch.dark)
    }
}

/// Every colour, as the book shows them.
package enum Palette {
    package static let accent = Swatch(
        name: "Accent", use: "What's tapped to go on: the send stamp, the mark, a notice that something's wrong.",
        light: 0xB83B30, dark: 0xC4473C)
    package static let canvas = Swatch(
        name: "Canvas", use: "The ground under everything: the field is drawn on it.", light: 0xFFFFFF, dark: 0x09151E)
    package static let coral = Swatch(
        name: "Coral", use: "A space's colour; someone else's bubble.", light: 0xEF5B4D, dark: 0xFF8175)
    package static let yellow = Swatch(
        name: "Yellow", use: "A space's colour; yours: your bubble, your stamp, the primary pill.",
        light: 0xF4C542, dark: 0xF7D66B)
    package static let blue = Swatch(
        name: "Blue", use: "A space's colour; the agent's.", light: 0x2864E8, dark: 0x79A7FF)
    package static let coralDeep = Swatch(
        name: "Coral, deep", use: "Coral's lines and letters on the ground: an outlined stamp.",
        light: 0xB8402F, dark: 0xFF8175)
    package static let yellowDeep = Swatch(
        name: "Yellow, deep", use: "Yellow's lines and letters on the ground.", light: 0x8C6A00, dark: 0xF7D66B)
    package static let blueDeep = Swatch(
        name: "Blue, deep", use: "Blue's lines and letters on the ground.", light: 0x1747AD, dark: 0x79A7FF)
    package static let bubbleYours = Swatch(
        name: "Your bubble", use: "What you said: yellow, 78% over the surface.", light: 0xF6D26C, dark: 0xC4AF5E)
    package static let bubbleAgent = Swatch(
        name: "The agent's bubble", use: "What the agent said: blue, 78% over the surface.",
        light: 0x5786ED, dark: 0x628AD2)
    package static let bubbleSomeoneElse = Swatch(
        name: "Someone else's bubble", use: "What another person said: coral, 78% over the surface.",
        light: 0xF37F74, dark: 0xCB6D66)
    package static let surface = Swatch(
        name: "Surface", use: "What a widget sits on: a shape of its own on the ground.", light: 0xFFFFFF,
        dark: 0x132330)
    package static let widgetYellow = Swatch(
        name: "Widget yellow", use: "An object's widget, yellow, in both themes.", light: 0xFFD340, dark: 0xFFD340)
    package static let widgetCobalt = Swatch(
        name: "Widget cobalt", use: "An object's widget, cobalt, in both themes.", light: 0x3155E7, dark: 0x3155E7)
    package static let widgetInk = Swatch(
        name: "Widget ink", use: "An object's widget, ink, in both themes.", light: 0x182C3B, dark: 0x182C3B)
    package static let widgetPaper = Swatch(
        name: "Widget paper", use: "An object's widget, paper, in both themes.", light: 0xF8F7F2, dark: 0xF8F7F2)
    package static let inkOnSignal = Swatch(
        name: "Ink on a signal", use: "Letters on yellow and coral, in both themes.", light: 0x20313D, dark: 0x20313D)

    // The conversation key's, in both themes, as the design's key has them.
    package static let keyListening = Swatch(
        name: "Key listening", use: "The conversation key's glass while it listens.", light: 0x3D5CF0, dark: 0x3D5CF0)
    package static let keyThinking = Swatch(
        name: "Key thinking", use: "The conversation key's dots while the agent works.", light: 0xFFB938, dark: 0xFFB938)
    package static let keySpeaking = Swatch(
        name: "Key speaking", use: "The conversation key's glass while the agent speaks.", light: 0x8B6CF6,
        dark: 0x8B6CF6)
    package static let keyCompleted = Swatch(
        name: "Key completed", use: "The conversation key's check as something's finished.", light: 0x4FD58C,
        dark: 0x4FD58C)
    package static let keyError = Swatch(
        name: "Key error", use: "The conversation key's cross as something's failed.", light: 0xFF5A4E, dark: 0xFF5A4E)

    package static let all: [Swatch] = [
        canvas, surface, accent, yellow, blue, coral, yellowDeep, blueDeep, coralDeep, bubbleYours, bubbleAgent,
        bubbleSomeoneElse, inkOnSignal, widgetYellow, widgetCobalt, widgetInk, widgetPaper, keyListening, keyThinking,
        keySpeaking, keyCompleted, keyError,
    ]
}

/// A part text plays: its name, what it's for, and how it's set, on a platform text style.
package struct TypeRole: Sendable, Identifiable {
    package let name: String
    package let use: String
    /// The platform's text style it's set on, as the book names it.
    package let styleName: String
    /// Its weight, as the book names it.
    package let weightName: String
    package let font: Font
    /// Whether it's set in capitals.
    package let capitals: Bool

    package var id: String { name }
}

extension TypeRole {
    package static let display = TypeRole(
        name: "Display", use: "The one name a screen is about: a space, the person, the sign-in's statement.",
        styleName: "Large Title", weightName: "Heavy", font: .largeTitle.weight(.heavy), capitals: false)
    package static let heading = TypeRole(
        name: "Heading", use: "A sheet's or a card's subject: a space in its settings, an object, a step's heading.",
        styleName: "Title 2", weightName: "Bold", font: .title2.bold(), capitals: false)
    package static let title = TypeRole(
        name: "Title", use: "A section's title, over its group.", styleName: "Title 3", weightName: "Bold",
        font: .title3.bold(), capitals: false)
    package static let value = TypeRole(
        name: "Value", use: "A widget's number, big, its unit beside it.", styleName: "Title", weightName: "Heavy",
        font: .title.weight(.heavy).monospacedDigit(), capitals: false)
    package static let strong = TypeRole(
        name: "Strong", use: "The lead line of an item with more under it; what a button says.",
        styleName: "Headline", weightName: "Semibold", font: .headline, capitals: false)
    package static let text = TypeRole(
        name: "Text", use: "What's read: messages, rows, values.", styleName: "Body", weightName: "Regular",
        font: .body, capitals: false)
    package static let support = TypeRole(
        name: "Support", use: "What's said about something: a line under a statement, notices, descriptions.",
        styleName: "Subheadline", weightName: "Regular", font: .subheadline, capitals: false)
    package static let meta = TypeRole(
        name: "Meta", use: "Small facts: times, counts, who said it. Its digits keep their width.",
        styleName: "Footnote", weightName: "Regular", font: .footnote.monospacedDigit(), capitals: false)
    package static let code = TypeRole(
        name: "Code", use: "Code, links and ids, as typed.", styleName: "Footnote", weightName: "Monospaced",
        font: .footnote.monospaced(), capitals: false)
    package static let label = TypeRole(
        name: "Label", use: "A signpost over what it labels, in small capitals.", styleName: "Caption",
        weightName: "Semibold", font: .caption.weight(.semibold), capitals: true)

    package static let all: [TypeRole] = [display, value, heading, title, strong, text, support, meta, code, label]
}

/// A step of space: what it's called, how far, and the relationship it means.
package struct SpaceStep: Sendable, Identifiable {
    package let name: String
    package let points: CGFloat
    package let use: String

    package var id: String { name }
}

extension Spacing {
    package static let steps: [SpaceStep] = [
        SpaceStep(
            name: "Tight", points: tight, use: "Inside one item: a title and the line under it; an icon and its word."),
        SpaceStep(name: "Small", points: small, use: "A label to what it labels; things packed in a row."),
        SpaceStep(name: "Medium", points: medium, use: "Between the items of a group."),
        SpaceStep(name: "Large", points: large, use: "Inside a surface, between its edge and what it holds."),
        SpaceStep(name: "Section", points: section, use: "Between groups: a screen's sections."),
        SpaceStep(name: "Page", points: page, use: "Air: a screen's opening and closing; around what stands alone."),
    ]
}
