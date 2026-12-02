import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// The sidebar's dialogs, over the whole window, so they show whatever's hidden: renaming a
/// conversation or a space, adding a space, inviting people, its bots, connections and settings;
/// and asking before a space is archived or a conversation deleted. Every space, to pick one, each
/// app shows its own way.
@ViewAction(for: SidebarFeature.self)
package struct SidebarDialogs: ViewModifier {
    @Bindable package var store: StoreOf<SidebarFeature>

    package init(store: StoreOf<SidebarFeature>) {
        self.store = store
    }

    package func body(content: Content) -> some View {
        // A step each, so each is type-checked on its own.
        let asking = content.alert($store.scope(\.$destination, action: \.destination).asking)
        let renaming = asking.sheet(
            item: $store.scope(\.$destination, action: \.destination).renaming
        ) { RenameSheet(store: $0, rename: { send(.renameConfirmed) }, cancel: dismiss) }
        let adding = renaming.sheet(
            item: $store.scope(\.$destination, action: \.destination).addSpace
        ) { AddSpaceSheet(store: $0, cancel: dismiss) }
        let inviting = adding.sheet(
            item: $store.scope(\.$destination, action: \.destination).inviting
        ) { InviteSheet(store: $0, done: dismiss) }
        let configuringBots = inviting.sheet(
            item: $store.scope(\.$destination, action: \.destination).bots
        ) { SpaceBotsSheet(store: $0, done: dismiss) }
        let configuringConnections = configuringBots.sheet(
            item: $store.scope(\.$destination, action: \.destination).connections
        ) { SpaceConnectionsSheet(store: $0, done: dismiss) }
        return configuringConnections.sheet(
            item: $store.scope(\.$destination, action: \.destination).settings
        ) { settings in
            SpaceSettingsView(store: settings) {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close, action: dismiss) }
            }
        }
    }

    private func dismiss() {
        send(.dialogClosed)
    }
}

/// A new name for a conversation or a space.
private struct RenameSheet: View {
    @Bindable var store: StoreOf<SidebarFeature.Renaming>
    let rename: () -> Void
    let cancel: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $store.name).onSubmit(rename)
            }
            .formStyle(.grouped)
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
@ViewAction(for: SidebarFeature.AddSpace.self)
private struct AddSpaceSheet: View {
    @Bindable var store: StoreOf<SidebarFeature.AddSpace>
    let cancel: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name or invite link", text: $store.text)
                        .typedVerbatim()
                        .onSubmit { send(.confirmTapped) }
                } footer: {
                    Text(store.footer)
                }
                if store.bot == nil, let error = store.error { ErrorMessage(error) }
            }
            .formStyle(.grouped)
            .navigationTitle("Add Space")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel, action: cancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.confirmTitle) { send(.confirmTapped) }.disabled(!store.canConfirm)
                }
            }
            .navigationDestination(item: $store.scope(\.bot, action: \.bot)) { bot in
                FormStep(
                    title: "Its Bot", error: store.error, confirm: "Make Space", canConfirm: store.canMake,
                    save: { send(.makeTapped) }
                ) { BotFields(store: bot) }
            }
        }
        .presentationSizing(.form)
    }
}

/// An invite to a space: its link, to copy or share, while it's made a moment, or why it couldn't be.
@ViewAction(for: SidebarFeature.Inviting.self)
package struct InvitePage: View {
    package let store: StoreOf<SidebarFeature.Inviting>

    package init(store: StoreOf<SidebarFeature.Inviting>) {
        self.store = store
    }

    package var body: some View {
        Form {
            InviteLinkSection(invite: store.invite, space: store.space.name)
            if let link = store.link {
                Section {
                    Button("Copy Link", systemImage: "doc.on.doc") { send(.copyTapped) }
                    ShareLink(item: link) { Label("Share Link…", systemImage: "square.and.arrow.up") }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Invite People")
    }
}

/// Invite, as a sheet of its own: its page, with ✕.
struct InviteSheet: View {
    let store: StoreOf<SidebarFeature.Inviting>
    let done: () -> Void

    var body: some View {
        NavigationStack {
            InvitePage(store: store)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close, action: done) }
                }
        }
        .presentationSizing(.form)
    }
}

/// An invite's link, as it's made, and what it does.
private struct InviteLinkSection: View {
    let invite: SidebarFeature.Inviting.Invite
    let space: String

    var body: some View {
        Section {
            switch invite {
            case .making:
                ProgressView()
            case .made(let link):
                Text(verbatim: link).font(.code).textSelection(.enabled)
            case .failed:
                ErrorMessage("Couldn't make an invite. Try again.")
            }
        } footer: {
            Text("Whoever opens this link joins \(space). It works once.")
        }
    }
}

/// Every space the person is in, those in use, then those archived, to find one by its name and
/// show it; ＋ makes or joins another.
package struct SpacesChooser<Closing: ToolbarContent>: View {
    @Bindable var store: StoreOf<SidebarFeature.ChoosingSpace>
    let sections: [SidebarFeature.SpaceSection]
    let pick: (SpaceID) -> Void
    /// Return in the search: the first found is shown.
    let submit: () -> Void
    /// ＋: a space to make or join.
    let add: () -> Void
    /// What its bar has to close it: ✕ on a sheet, nothing in a window, which closes itself.
    let closing: Closing

    package init(
        store: StoreOf<SidebarFeature.ChoosingSpace>, sections: [SidebarFeature.SpaceSection],
        pick: @escaping (SpaceID) -> Void, submit: @escaping () -> Void, add: @escaping () -> Void,
        @ToolbarContentBuilder closing: () -> Closing
    ) {
        self.store = store
        self.sections = sections
        self.pick = pick
        self.submit = submit
        self.add = add
        self.closing = closing()
    }

    package var body: some View {
        NavigationStack {
            // Only the spaces in view are built. Each section its title over its spaces.
            ScreenColumn {
                ForEach(sections) { (section: SidebarFeature.SpaceSection) in
                    SectionTitle(section.title)
                    RowList(section.choices, column: .afterMark) { (choice: SidebarFeature.SpaceChoice) in
                        SpaceListRow(choice: choice) { pick(choice.id) }
                    }
                }
            }
            .overlay {
                if sections.isEmpty { ContentUnavailableView.search(text: store.search) }
            }
            .searchable(text: $store.search, prompt: "Find a space")
            .onSubmit(of: .search, submit)
            .navigationTitle("Spaces")
            .toolbar { closing }
            // A new one, always in reach under the list.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ScreenFoot {
                    Button(action: add) { Label("New Space", systemImage: "plus") }.buttonStyle(PrimaryPill())
                }
            }
        }
        .presentationSizing(.form)
        .presentationDetents([.medium, .large])
    }
}

/// A space in the Spaces list: its mark and its name.
private struct SpaceListRow: View {
    let choice: SidebarFeature.SpaceChoice
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            Row(
                choice.space.name,
                mark: { SpaceMark(initial: choice.initial, hue: choice.hue, lean: choice.lean, fill: choice.fill) },
                end: { EmptyView() })
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(choice.isShown ? .isSelected : [])
    }
}

/// Every space, as a sheet over the window, zooming out of where it was asked for, where the
/// platform zooms: one presentation, for every app that shows every space.
@ViewAction(for: SidebarFeature.self)
package struct SpacesSheet: ViewModifier {
    /// Where it zooms out of, in `namespace`: the space's heading.
    package static let source = "spaces"
    @Bindable package var store: StoreOf<SidebarFeature>
    let namespace: Namespace.ID

    package init(store: StoreOf<SidebarFeature>, namespace: Namespace.ID) {
        self.store = store
        self.namespace = namespace
    }

    package func body(content: Content) -> some View {
        content.sheet(item: $store.scope(\.$destination, action: \.destination).choosingSpace) { choosing in
            SpacesChooser(
                store: choosing, sections: store.spaceSections, pick: { send(.spacePicked($0)) },
                submit: { send(.spacesSubmitted) }, add: { send(.addSpaceTapped) }
            ) {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { send(.dialogClosed) } }
            }
            .zooming(from: Self.source, in: namespace)
        }
    }
}
