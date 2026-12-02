import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The shown space, heading the screen as its large title: its stamp, its name and ⌄, who's in
/// it; pressed, every space, to show another or add one. Scrolled away, the bar's small title says
/// its name.
package struct SpaceHeader: View {
    package struct Presentation: Equatable {
        /// Its stamp, once it's listed.
        let mark: SidebarFeature.SpaceChoice?
        let name: String
        let archived: Bool
        /// How many people are in it, when it's more than one.
        let people: Int?
    }

    let presentation: Presentation
    let open: () -> Void

    package init(presentation: Presentation, open: @escaping () -> Void) {
        self.presentation = presentation
        self.open = open
    }

    package var body: some View {
        Button(action: open) {
            Inline(.items) {
                if let mark = presentation.mark {
                    SpaceMark(initial: mark.initial, hue: mark.hue, lean: mark.lean, fill: .filled, scale: .heading)
                }
                Column(.oneItem) {
                    MenuHeadingTitle(presentation.name)
                    SpaceDetail(archived: presentation.archived, people: presentation.people)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows every space")
    }
}

/// The spaces as a menu, under a bar's small title: every space in use, the shown one checked;
/// adding one; and every space, to find one.
package struct SpaceTitleMenu: View {
    package struct Actions {
        let switchTo: (SpaceID) -> Void
        let add: () -> Void
        let all: () -> Void

        package init(
            switchTo: @escaping (SpaceID) -> Void, add: @escaping () -> Void, all: @escaping () -> Void
        ) {
            self.switchTo = switchTo
            self.add = add
            self.all = all
        }
    }

    let choices: [SidebarFeature.SpaceChoice]
    let actions: Actions

    package init(choices: [SidebarFeature.SpaceChoice], actions: Actions) {
        self.choices = choices
        self.actions = actions
    }

    package var body: some View {
        ForEach(choices) { (choice: SidebarFeature.SpaceChoice) in
            Button {
                actions.switchTo(choice.id)
            } label: {
                if choice.isShown {
                    Label(choice.space.name, systemImage: "checkmark")
                } else {
                    Text(choice.space.name)
                }
            }
        }
        Divider()
        Button("New Space…", systemImage: "plus", action: actions.add)
        Button("All Spaces…", systemImage: "square.grid.2x2", action: actions.all)
    }
}

/// ⚙: the shown space's settings, while its person may open them.
package struct SpaceSettingsButton: View {
    let available: Bool
    let open: () -> Void

    package init(available: Bool, open: @escaping () -> Void) {
        self.available = available
        self.open = open
    }

    package var body: some View {
        Button("Space Settings", systemImage: "gearshape", action: open)
            .disabled(!available)
    }
}

// What the shown space's heading shows, as the sidebar's state has it.
extension SidebarFeature.State {
    package var header: SpaceHeader.Presentation {
        SpaceHeader.Presentation(
            mark: spaceChoices.first(where: \.isShown), name: shownSpaceName, archived: shownSpaceIsArchived,
            people: shownSpacePeople)
    }
}
