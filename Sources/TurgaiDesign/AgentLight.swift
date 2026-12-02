import SwiftUI

extension Color {
    /// The agent's light: the conversation key's listening blue, soft, and its deeper blue moving
    /// with it.
    package static let agentLight = Color(light: 0x7E9BFF, dark: 0x7E9BFF)
    package static let agentLightDeep = Color(light: 0x3D5CF0, dark: 0x3D5CF0)
}

/// The agent, as light: a faint warmth wandering slowly inside the listening blue that holds it,
/// never a word, a face or a mark. With Reduce Motion on, it holds still.
package struct AgentLight: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    package init() {}

    package var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            AgentLightAt(time: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate)
        }
        .accessibilityHidden(true)
    }
}

/// The agent's light at `time`: a white glow and a pale blue one, each where its drift has it then.
package struct AgentLightAt: View {
    let time: TimeInterval

    package init(time: TimeInterval) {
        self.time = time
    }

    package var body: some View {
        ZStack {
            Glow(
                color: .white, share: 0.55,
                drift: Drift(
                    time: time, period: 7, from: UnitPoint(x: -0.1, y: -0.07), to: UnitPoint(x: 0.1, y: 0.09)))
            Glow(
                color: .agentLight, share: 0.4,
                drift: Drift(
                    time: time, period: 9, from: UnitPoint(x: 0.12, y: 0.05), to: UnitPoint(x: -0.09, y: -0.1)))
        }
        .clipShape(.circle)
    }
}

/// Where a glow is at a moment: easing back and forth between two places, a period each way, as
/// shares of what holds it.
private struct Drift: Sendable {
    let time: TimeInterval
    let period: TimeInterval
    let from: UnitPoint
    let to: UnitPoint

    /// How far along, from 0 to 1 and back, slowing at each end.
    var progress: Double { (1 - cos(time / period * .pi)) / 2 }
    var x: Double { from.x + (to.x - from.x) * progress }
    var y: Double { from.y + (to.y - from.y) * progress }
}

/// One soft glow: `share` of what holds it across, blurred to a warmth, brightening a little as it
/// moves.
private struct Glow: View {
    let color: Color
    let share: Double
    let drift: Drift

    var body: some View {
        let drift = drift
        let share = share
        Circle()
            .fill(EllipticalGradient(colors: [color.opacity(0.9), color.opacity(0.5), color.opacity(0)]))
            .opacity(0.6 + 0.2 * drift.progress)
            .visualEffect { content, proxy in
                content
                    .scaleEffect(share)
                    .offset(x: drift.x * proxy.size.width, y: drift.y * proxy.size.height)
                    .blur(radius: proxy.size.width * 0.15)
            }
    }
}
