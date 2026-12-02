import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiDesign
import TurgaiModels

/// The left panel and the button it shrinks into, as one glass shape: shown, the panel of `size`;
/// hidden, a glass circle beside the window's traffic lights. Its frame is what animates, so the
/// panel's content, kept at its full size and clipped by the glass, is drawn into the button as it
/// fades, and out of it again. The button that shows and hides it is one, just after the traffic
/// lights either way: it stays where it is while the glass changes around it.
struct SidebarGlass<Panel: View>: View {
    let isShown: Bool
    /// The panel's size, shown.
    let size: CGSize
    let toggle: () -> Void
    /// What it shows, under a row for the window's traffic lights and the button that hides it.
    @ViewBuilder let panel: Panel

    /// How much of the window's top left the traffic lights take, with room after them.
    private static var trafficLightsWidth: CGFloat { 86 }
    @ScaledMetric(relativeTo: .title3) private var buttonSize = Size.mark
    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Corner.panel) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isShown {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: buttonSize)
                    panel
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .transition(.opacity)
            }
            Button(action: toggle) {
                Image(systemName: "sidebar.left")
                    .font(.panelGlyph)
                    .frame(width: buttonSize, height: buttonSize)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(isShown ? Color.secondary : Color.primary)
            .help(isShown ? "Hide conversations" : "Show conversations")
            // Where the traffic lights end, inside the panel or as the glass itself: the same place.
            .padding(.leading, isShown ? Self.trafficLightsWidth : 0)
        }
        .frame(
            width: isShown ? size.width : buttonSize, height: isShown ? size.height : buttonSize,
            alignment: .topLeading
        )
        .clipShape(Self.shape)
        .glassEffect(.regular, in: Self.shape)
        .padding(.leading, isShown ? 0 : Self.trafficLightsWidth)
    }
}
