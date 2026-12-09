import ComposableArchitecture
import SwiftUI
import TurgaiDesign

/// A space's settings, as Settings shows them: the space at their head; its people, its agent and
/// archiving it, each a row; a row with a page of its own pushes it over them. `closing` is what its
/// bar has to close it: ✕ on a sheet, nothing in a window, which closes itself.
@ViewAction(for: SidebarFeature.SpaceSettings.self)
package struct SpaceSettingsView<Closing: ToolbarContent>: View {
    @Bindable package var store: StoreOf<SidebarFeature.SpaceSettings>
    let closing: Closing

    package init(store: StoreOf<SidebarFeature.SpaceSettings>, @ToolbarContentBuilder closing: () -> Closing) {
        self.store = store
        self.closing = closing()
    }

    package var body: some View {
        NavigationStack(path: $store.scope(\.path, action: \.path)) {
            SpaceSettingsForm(settings: store.state) { send(.picked($0)) }
                .navigationTitle("Settings")
                .toolbar { closing }
        } destination: { page in
            switch page.case {
            case .rename(let renaming): NamePage(store: renaming) { send(.nameSaved) }
            case .invite(let invite): InvitePage(store: invite)
            case .bots(let bots): SpaceBotsPage(store: bots)
            case .integrations(let integrations): SpaceIntegrationsPage(store: integrations)
            }
        }
        .presentationSizing(.form)
    }
}

/// What a space's settings offer, as rows: its name; its people; its agent, its bots and its
/// integrations; archiving it, apart at the end.
private struct SpaceSettingsForm: View {
    let settings: SidebarFeature.SpaceSettings.State
    let pick: (SidebarFeature.SpaceMenuItem) -> Void

    var body: some View {
        ScreenColumn {
            Column(.items) {
                SpaceSettingsHead(mark: settings.mark, people: settings.people)
                if settings.offersRename {
                    SettingsRow("Rename", systemImage: "pencil", tint: .signalBlue) { pick(.rename) }
                }
            }
            if settings.offersInvite {
                SectionTitle("People")
                SettingsRow("Invite People", systemImage: "person.badge.plus", tint: .signalCoral) { pick(.invite) }
            }
            if settings.offersAgent {
                SectionTitle("Agent")
                if settings.offersBots {
                    SettingsRow("Bots", systemImage: "sparkles", tint: .signalBlue) { pick(.bots) }
                }
                if settings.offersIntegrations {
                    SettingsRow("Integrations", systemImage: "link", tint: .signalYellow) { pick(.integrations) }
                }
            }
            if settings.offersArchive {
                SectionTitle("Archive")
                Column(.labelled) {
                    Lede("Its conversations can still be read, and nothing new is said in them.")
                    Inline(.items) {
                        Button("Archive Space…", role: .destructive) { pick(.archive) }.buttonStyle(.glass)
                            .foregroundStyle(.red)
                    }
                }
            }
            if settings.offersUnarchive {
                SectionTitle("Archive")
                Inline(.items) { Button("Unarchive Space") { pick(.unarchive) }.buttonStyle(.glass) }
            }
        }
    }
}

/// A space's name, written on a page of its own in its settings: Save keeps it and goes back.
private struct NamePage: View {
    @Bindable var store: StoreOf<SidebarFeature.Renaming>
    let save: () -> Void

    var body: some View {
        ScreenColumn {
            LabelledField("Name") { TextField("Name", text: $store.name, prompt: Text("")).onSubmit(save) }
        }
        .navigationTitle("Name")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(!store.canSave)
            }
        }
    }
}

/// The space the settings are of: its stamp, its name, who's in it.
private struct SpaceSettingsHead: View {
    let mark: SidebarFeature.SpaceChoice
    let people: Int?

    var body: some View {
        Inline(.items) {
            SpaceMark(initial: mark.initial, hue: mark.hue, lean: mark.lean, fill: .filled, scale: .heading)
            Column(.oneItem) {
                Text(mark.space.name).font(.heading)
                SpaceDetail(archived: mark.space.status == .archived, people: people)
            }
        }
    }
}

/// A row of settings: its glyph on a small tile of `tint`, its title, and › for the page it opens.
package struct SettingsRow: View {
    let title: String
    let systemImage: String
    let tint: Color
    let open: () -> Void

    package init(_ title: String, systemImage: String, tint: Color, open: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.open = open
    }

    package var body: some View {
        Button(action: open) { SettingsRowLabel(title, systemImage: systemImage, tint: tint) }
            .buttonStyle(.plain)
    }
}
