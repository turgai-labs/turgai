import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// A new name for a conversation or a space.
package struct RenameSheet: View {
    @Bindable package var store: StoreOf<SpacesFeature.Renaming>
    let rename: () -> Void
    let cancel: () -> Void

    package init(
        store: StoreOf<SpacesFeature.Renaming>, rename: @escaping () -> Void, cancel: @escaping () -> Void
    ) {
        self.store = store
        self.rename = rename
        self.cancel = cancel
    }

    package var body: some View {
        NavigationStack {
            ScreenColumn {
                LabelledField("Name") { TextField("Name", text: $store.name, prompt: Text("")).onSubmit(rename) }
            }
            .navigationTitle(store.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel, action: cancel) }
                ToolbarItem(placement: .confirmationAction) { Button("Rename", action: rename) }
            }
        }
        .presentationSizing(.form)
    }
}

/// A space to add, from one field: a name, and the space is made with its first bot, pushed over
/// it; or an invite's link, and the space it's for is joined. The button says which.
@ViewAction(for: SpacesFeature.AddSpace.self)
package struct AddSpaceSheet: View {
    @Bindable package var store: StoreOf<SpacesFeature.AddSpace>
    let cancel: () -> Void

    package init(store: StoreOf<SpacesFeature.AddSpace>, cancel: @escaping () -> Void) {
        self.store = store
        self.cancel = cancel
    }

    package var body: some View {
        NavigationStack {
            ScreenColumn {
                Column(.items) {
                    LabelledField("Name or invite link", note: store.footer) {
                        TextField("Name or invite link", text: $store.text, prompt: Text(""))
                            .typedVerbatim()
                            .onSubmit { send(.confirmTapped) }
                    }
                    if let error = store.error { ProblemText(error) }
                }
            }
            .navigationTitle("Add Space")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel, action: cancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.confirmTitle) { send(.confirmTapped) }.disabled(!store.canConfirm)
                }
            }
            .navigationDestination(item: making) { (making: StoreOf<SpacesFeature.MakingSpace>) in
                MakingSpacePage(store: making)
            }
        }
        .presentationSizing(.form)
    }

    /// The new space's bot, pushed over its name.
    private var making: Binding<StoreOf<SpacesFeature.MakingSpace>?> { $store.scope(\.making, action: \.making) }
}

/// A new space's first bot, pushed over its name: the space made with it, while it can be, or left
/// with Back.
@ViewAction(for: SpacesFeature.MakingSpace.self)
private struct MakingSpacePage: View {
    let store: StoreOf<SpacesFeature.MakingSpace>

    var body: some View {
        FormStep(
            title: "Its Bot", error: store.error, confirm: "Make Space", readiness: store.readiness,
            save: { send(.makeTapped) }
        ) { BotFields(store: store.scope(\.bot, action: \.bot)) }
    }
}

/// An invite to a space: its link, to copy or share, while it's made a moment, or why it couldn't be.
@ViewAction(for: SpacesFeature.Inviting.self)
package struct InvitePage: View {
    package let store: StoreOf<SpacesFeature.Inviting>

    package init(store: StoreOf<SpacesFeature.Inviting>) {
        self.store = store
    }

    package var body: some View {
        ScreenColumn {
            Column(.groups) {
                Lede("Whoever opens this link joins \(store.space.name). It works once.")
                InviteLink(invite: store.invite)
                if let link = store.link {
                    Inline(.items) {
                        Button("Copy Link", systemImage: "doc.on.doc") { send(.copyTapped) }.buttonStyle(.glass)
                        ShareLink(item: link) { Label("Share Link…", systemImage: "square.and.arrow.up") }
                            .buttonStyle(.glass)
                    }
                }
            }
        }
        .navigationTitle("Invite People")
    }
}

/// An invite's link, as it's made: a moment while it is, the link, or that it couldn't be.
private struct InviteLink: View {
    let invite: SpacesFeature.Inviting.Invite

    var body: some View {
        switch invite {
        case .making:
            ProgressView()
        case .made(let link):
            Text(verbatim: link).font(.code).textSelection(.enabled)
        case .failed:
            ProblemText("Couldn't make an invite. Try again.")
        }
    }
}

/// Every space the person is in, those in use, then those archived, to find one by its name and
/// show it; ＋ makes or joins another.
package struct SpacesChooser: View {
    /// Where it zooms out of, where the app zooms it: the space's heading.
    package static let zoomSource = "spaces"
    @Bindable var store: StoreOf<SpacesFeature.ChoosingSpace>
    let sections: [SpacesFeature.SpaceSection]
    let pick: (SpaceID) -> Void
    /// Return in the search: the first found is shown.
    let submit: () -> Void
    /// ＋: a space to make or join.
    let add: () -> Void

    package init(
        store: StoreOf<SpacesFeature.ChoosingSpace>, sections: [SpacesFeature.SpaceSection],
        pick: @escaping (SpaceID) -> Void, submit: @escaping () -> Void, add: @escaping () -> Void
    ) {
        self.store = store
        self.sections = sections
        self.pick = pick
        self.submit = submit
        self.add = add
    }

    package var body: some View {
        // Only the spaces in view are built. Each section its title over its spaces.
        ScreenColumn {
            ForEach(sections) { (section: SpacesFeature.SpaceSection) in
                SectionTitle(section.title)
                RowList(section.choices, column: .afterMark) { (choice: SpacesFeature.SpaceChoice) in
                    SpaceListRow(choice: choice) { pick(choice.id) }
                }
            }
        }
        .overlay {
            if sections.isEmpty { EmptyScreen("No spaces called “\(store.search)”") }
        }
        .searchable(text: $store.search, prompt: "Find a space")
        .onSubmit(of: .search, submit)
        .navigationTitle("Spaces")
        // A new one, always in reach under the list.
        .safeAreaBar(edge: .bottom) {
            ScreenFoot {
                Button(action: add) { Label("New Space", systemImage: "plus") }.buttonStyle(PrimaryPill())
            }
        }
    }
}

/// A space in the Spaces list: its mark and its name.
private struct SpaceListRow: View {
    let choice: SpacesFeature.SpaceChoice
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            Row(
                choice.space.name,
                mark: { SpaceMark(initial: choice.initial, hue: choice.hue, lean: choice.lean, fill: choice.fill) },
                end: { EmptyView() })
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(choice.showing == .shown ? .isSelected : [])
    }
}
