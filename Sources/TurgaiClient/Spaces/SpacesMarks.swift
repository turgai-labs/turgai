import SwiftUI
import TurgaiDesign

/// A conversation's row: its name, bolder while it stands out, and who's in it under it; a dot at its
/// end while something's new in it; while it's open, on its own stamp of its space's colour.
package struct ConversationLine: View {
    let entry: SpacesFeature.Entry
    /// Its space's color.
    let hue: SpaceHue
    let open: () -> Void

    package init(entry: SpacesFeature.Entry, hue: SpaceHue, open: @escaping () -> Void) {
        self.entry = entry
        self.hue = hue
        self.open = open
    }

    package var body: some View {
        Button(action: open) {
            Row(
                entry.title, detail: entry.detail, titleWeight: entry.standsOut ? .semibold : nil,
                end: {
                    if entry.standing == .new { UnreadDot().accessibilityLabel("New messages") }
                })
        }
        .buttonStyle(.plain)
        // Open, it's on its own stamp of its space's colour, in its ink, the stamp reaching a little
        // into the margin so its text stays on it.
        .foregroundStyle(entry.standing == .open ? hue.ink : Color.primary)
        .background(RowStamp(color: entry.standing == .open ? hue.color : .clear, lean: entry.lean))
        .accessibilityAddTraits(entry.standing == .open ? .isSelected : [])
    }
}
