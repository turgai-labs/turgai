import SwiftUI
import Testing
import TurgaiDesign

/// The design system's elements, each drawn as the apps draw it and checked against its recorded
/// picture; the design book shows these pictures.
@MainActor
@Suite(.snapshots(record: .missing))
struct DesignSystemPictures {
    /// Each part text plays, set as it is: its own name, in it.
    @Test
    func types() {
        for role in TypeRole.all {
            Picture.assertElement(TypeSample(role: role), named: role.id)
        }
    }

    /// The field behind every screen, in each space's colour.
    @Test
    func fields() {
        for hue in SpaceHue.allCases {
            Picture.assertElement(WorkingField(hue: hue).frame(width: 390, height: 260), named: "\(hue)")
        }
    }

    /// The stamps: a space's, in each colour, filled and outlined, at a tile's size and a heading's; a
    /// person's.
    @Test
    func stamps() {
        Picture.assertElement(StampsSheet(), named: "all")
    }

    /// A widget of each size, with the parts it has at that size: plain, and its measures shown.
    @Test
    func widgets() {
        for size in WidgetSize.allCases {
            let sample = WidgetSample(size: size).frame(width: 375)
            Picture.assertElement(sample, named: size.rawValue)
            Picture.assertElement(sample, named: "\(size.rawValue)-measured", measured: true)
        }
    }

    /// The primary pill, and the agent's light where it starts, in the listening blue that holds it.
    @Test
    func elements() {
        let pill = Button("New Space", systemImage: "plus") {}.buttonStyle(PrimaryPill()).frame(width: 300)
        Picture.assertElement(pill, named: "pill")
        Picture.assertElement(
            AgentLightAt(time: 0).frame(width: 30, height: 30).padding(Spacing.small)
                .background(Color.agentLightDeep, in: .circle),
            named: "agent")
    }
}

/// A part text plays, set as it is: its own name, in it.
private struct TypeSample: View {
    let role: TypeRole

    var body: some View {
        Text(role.capitals ? role.name.uppercased() : "\(role.name): the space's name")
            .font(role.font)
            .tracking(role.capitals ? 0.72 : 0)
            .foregroundStyle(Color(Palette.inkOnSignal))
            .fixedSize()
    }
}

/// The stamps: a space's, in each colour, filled and outlined, at a tile's size and a heading's; a
/// person's.
private struct StampsSheet: View {
    var body: some View {
        HStack(spacing: Spacing.large) {
            ForEach(SpaceHue.allCases, id: \.self) { hue in
                SpaceMark(initial: "I", hue: hue, lean: Lean(degrees: -2.4), fill: .filled)
                SpaceMark(initial: "I", hue: hue, lean: Lean(degrees: 1.8), fill: .outlined)
            }
            SpaceMark(initial: "H", hue: .yellow, lean: Lean(degrees: -2), fill: .filled, scale: .heading)
            PersonMark(initial: "J")
        }
        .padding(Spacing.large)
    }
}

/// One widget of `size` on its grid, on a screen's margins, in each part it has at that size.
private struct WidgetSample: View {
    let size: WidgetSize

    var body: some View {
        WidgetGrid {
            switch size {
            case .small:
                Widget("Battery", icon: "battery.75", size: .small, tone: .paper) {
                    WidgetValue("~11h", unit: "left")
                    WidgetLine("Charged at 07:10")
                }
            case .slim:
                Widget("Mood", icon: "heart", size: .slim, tone: .cobalt) { WidgetHeadline("Feeling unwell.") }
            case .medium:
                Widget("Workout", icon: "figure.run", size: .medium, tone: .yellow) {
                    WidgetHeadline("Rest for 3 days.")
                    WidgetLine("Plan adjusted from your mood.")
                }
            case .large:
                Widget("Trains", icon: "tram", size: .large, tone: .yellow) {
                    WidgetHeadline("Trains you can catch")
                    WidgetRow("17:02  Central", end: "12 min")
                    WidgetRow("17:17  Central", end: "27 min")
                    WidgetRow("17:32  Central", end: "42 min")
                    WidgetFoot("Updated a minute ago")
                }
            }
        }
        .onScreenMargins()
        .padding(.vertical, Spacing.large)
        .background(Color(white: 0.95))
    }
}
