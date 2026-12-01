import ComposableArchitecture
import SwiftUI
import TurgaiModels

/// The sidebar's dialogs, over the whole window, so they show whatever's hidden: renaming a
/// conversation or a space, adding a space, inviting people, or every space to pick one; and
/// asking before a space is archived or a conversation deleted.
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
        let choosing = inviting.sheet(
            item: $store.scope(\.$destination, action: \.destination).choosingSpace
        ) { SpacesSheet(store: $0, sections: store.spaceSections, pick: pick, submit: submit, done: dismiss) }
        let configuringBots = choosing.sheet(
            item: $store.scope(\.$destination, action: \.destination).bots
        ) { SpaceBotsSheet(store: $0, done: dismiss) }
        return configuringBots.sheet(
            item: $store.scope(\.$destination, action: \.destination).connections
        ) { SpaceConnectionsSheet(store: $0, done: dismiss) }
    }

    private func pick(_ space: SpaceID) {
        send(.spacePicked(space))
    }

    private func submit() {
        send(.spacesSubmitted)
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
            .navigationDestination(item: $store.scope(\.bot, action: \.bot)) { _ in AddSpaceBotStep(store: store) }
        }
        .presentationSizing(.form)
    }
}

/// A new space's first bot, and making the space with it: a page of its own, reading the space
/// being added, so Make Space follows the bot as it's written.
@ViewAction(for: SidebarFeature.AddSpace.self)
private struct AddSpaceBotStep: View {
    let store: StoreOf<SidebarFeature.AddSpace>

    var body: some View {
        Form {
            if let bot = store.scope(\.bot, action: \.bot.presented) { BotFields(store: bot) }
            if let error = store.error { ErrorMessage(error) }
        }
        .formStyle(.grouped)
        .navigationTitle("Its Bot")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Make Space") { send(.makeTapped) }.disabled(!store.canMake)
            }
        }
    }
}

/// An invite to a space: its link, to copy or share, while it's made a moment, or why it couldn't be.
@ViewAction(for: SidebarFeature.Inviting.self)
private struct InviteSheet: View {
    let store: StoreOf<SidebarFeature.Inviting>
    let done: () -> Void

    var body: some View {
        NavigationStack {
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
                Text(verbatim: link).font(.callout.monospaced()).textSelection(.enabled)
            case .failed:
                ErrorMessage("Couldn't make an invite. Try again.")
            }
        } footer: {
            Text("Whoever opens this link joins \(space). It works once.")
        }
    }
}

/// Every space the person is in, those in use, then those archived, to find one by its name and
/// show it.
private struct SpacesSheet: View {
    @Bindable var store: StoreOf<SidebarFeature.ChoosingSpace>
    let sections: [SidebarFeature.SpaceSection]
    let pick: (SpaceID) -> Void
    /// Return in the search: the first found is shown.
    let submit: () -> Void
    let done: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.small, pinnedViews: .sectionHeaders) {
                    ForEach(sections) { (section: SidebarFeature.SpaceSection) in
                        Section {
                            ForEach(section.choices) { (choice: SidebarFeature.SpaceChoice) in
                                SpaceListRow(choice: choice) { pick(choice.id) }
                            }
                        } header: {
                            Text(section.title).font(.headline).accessibilityAddTraits(.isHeader)
                        }
                    }
                }
                .padding(Spacing.large)
            }
            .overlay {
                if sections.isEmpty { ContentUnavailableView.search(text: store.search) }
            }
            .searchable(text: $store.search, prompt: "Find a space")
            .onSubmit(of: .search, submit)
            .navigationTitle("Spaces")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close, action: done) }
            }
        }
        .presentationSizing(.form)
    }
}

/// A space in the Spaces list: its mark and its name.
private struct SpaceListRow: View {
    let choice: SidebarFeature.SpaceChoice
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            Label {
                Text(choice.space.name).foregroundStyle(.primary)
            } icon: {
                SpaceMark(initial: choice.initial, hue: choice.hue, lean: choice.lean, fill: choice.fill)
            }
        }
        .buttonStyle(.plain)
    }
}
