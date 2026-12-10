import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The person's account, as the spaces' bar has it: their initial, and what opens it.
package struct AccountEntry {
    let initial: String
    let open: () -> Void

    package init(initial: String, open: @escaping () -> Void) {
        self.initial = initial
        self.open = open
    }
}

/// What the spaces' bar shows: the space heading it, every space in use for its small title's menu,
/// whether its settings open, and the person's initial.
struct SpacesBar: Equatable {
    struct Actions {
        let openSpaces: () -> Void
        let switchTo: (SpaceID) -> Void
        let addSpace: () -> Void
        let openSettings: () -> Void
        let openAccount: () -> Void
    }

    let header: SpaceHeader.Presentation
    let choices: [SpacesFeature.SpaceChoice]
    /// What the shown space's settings offer its person.
    let settings: [SpacesFeature.SpaceMenuItem]
    let initial: String
}

/// The shown space's side: `list`, its pages, conversations and tasks, under its name, which drops
/// every space down; its bar.
struct SpacesSide<List: View>: View {
    let title: String
    let bar: SpacesBar
    let actions: SpacesBar.Actions
    let spaces: Namespace.ID
    @ViewBuilder let list: List

    var body: some View {
        list
            // The space heads the screen, its own way; scrolled away, the bar says its name small, and
            // drops every space down as a menu.
            .navigationTitle(title)
            .largeTitle()
            .toolbarTitleMenu {
                SpaceTitleMenu(
                    choices: bar.choices,
                    actions: .init(switchTo: actions.switchTo, add: actions.addSpace, all: actions.openSpaces))
            }
            .toolbar { SpacesToolbar(bar: bar, actions: actions, spaces: spaces) }
            // A ground of its own, apart from the conversation, its cards standing out on it: light,
            // and the space's field showing through.
            .sideGround()
    }
}

/// The spaces' bar: the space heading it, zooming every space out of it; its settings and the
/// account.
private struct SpacesToolbar: ToolbarContent {
    let bar: SpacesBar
    let actions: SpacesBar.Actions
    let spaces: Namespace.ID

    var body: some ToolbarContent {
        ToolbarItem(placement: .screenHead) {
            SpaceHeader(presentation: bar.header, open: actions.openSpaces)
                .matchedTransitionSource(id: SpacesChooser.zoomSource, in: spaces)
        }
        ToolbarItem(placement: .primaryAction) {
            SpaceSettingsButton(offers: bar.settings, open: actions.openSettings)
        }
        ToolbarItem(placement: .primaryAction) { AccountButton(initial: bar.initial, open: actions.openAccount) }
            // A person's picture, as the system has it: not on the bar's glass.
            .sharedBackgroundVisibility(.hidden)
    }
}

/// The account: the person's initial on a stamp of their messages' yellow.
private struct AccountButton: View {
    let initial: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            PersonMark(initial: initial).mark()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Account")
    }
}
