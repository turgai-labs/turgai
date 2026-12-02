import SwiftUI
import TurgaiDesign

/// A conversation's row: its name, bolder while it stands out, and who's in it under it; a dot at its
/// end while something's new in it; while it's open, on its own stamp of its space's colour.
package struct ConversationLine: View {
    let entry: SidebarFeature.Entry
    /// Its space's color.
    let hue: SpaceHue
    let open: () -> Void

    package init(entry: SidebarFeature.Entry, hue: SpaceHue, open: @escaping () -> Void) {
        self.entry = entry
        self.hue = hue
        self.open = open
    }

    package var body: some View {
        Button(action: open) {
            Row(
                entry.title, detail: entry.detail, titleWeight: entry.standsOut ? .semibold : nil,
                end: {
                    if entry.unread { UnreadDot().accessibilityLabel("New messages") }
                })
        }
        .buttonStyle(.plain)
        // Open, it's on its own stamp of its space's colour, in its ink, the stamp reaching a little
        // into the margin so its text stays on it.
        .foregroundStyle(entry.isOpen ? hue.ink : Color.primary)
        .background(RowStamp(color: entry.isOpen ? hue.color : .clear, lean: entry.lean))
        .accessibilityAddTraits(entry.isOpen ? .isSelected : [])
        .modifier(ConversationZoomSource(source: .conversation(entry.id)))
    }
}

/// Where a conversation coming over the spaces zooms out of, `source`, while the screen zooms
/// conversations.
package struct ConversationZoomSource: ViewModifier {
    @Environment(\.conversationZoom) private var namespace
    let source: ConversationZoom

    package init(source: ConversationZoom) {
        self.source = source
    }

    package func body(content: Content) -> some View {
        if let namespace {
            content.matchedTransitionSource(id: source, in: namespace)
        } else {
            content
        }
    }
}

extension EnvironmentValues {
    /// Where conversations zoom out of as they come over the spaces: none where they don't.
    @Entry package var conversationZoom: Namespace.ID?
}
