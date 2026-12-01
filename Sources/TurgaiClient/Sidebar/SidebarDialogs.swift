import ComposableArchitecture
import SwiftUI
import TurgaiModels

/// The sidebar's dialogs, over the whole window, so they show whatever's hidden: renaming a
/// conversation or a space, adding a space, inviting people, or every space to pick one; and
/// asking before a space is archived or a conversation deleted.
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
        ) { RenameSheet(store: $0, rename: { store.send(.renameConfirmed) }, cancel: dismiss) }
        let adding = renaming.sheet(
            item: $store.scope(\.$destination, action: \.destination).addingSpace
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
        store.send(.spacePicked(space))
    }

    private func submit() {
        store.send(.spacesSubmitted)
    }

    private func dismiss() {
        store.send(.destination(.dismiss))
    }
}

/// A new name for a conversation or a space.
private struct RenameSheet: View {
    @Bindable package var store: StoreOf<SidebarFeature.Renaming>
    package let rename: () -> Void
    package let cancel: () -> Void

    package var body: some View {
        SheetFrame(store.title, width: 340, close: cancel) {
            TextField("Name", text: $store.name).onSubmit(rename)
        } buttons: {
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Rename", action: rename).keyboardShortcut(.defaultAction)
            }
        } actions: {
            Button("Rename", action: rename)
        }
    }
}

/// A space to add: a new one, by its name and then its first bot, or one joined, by an invite's
/// link; why it didn't work when it didn't.
private struct AddSpaceSheet: View {
    @Bindable package var store: StoreOf<SidebarFeature.AddingSpace>
    package let cancel: () -> Void

    package var body: some View {
        let step = AddSpaceStep.Presentation(naming: store.bot == nil, canNext: store.canNext, canMake: store.canMake)
        let actions = AddSpaceStep.Actions(
            next: { store.send(.nextTapped) }, back: { store.send(.backTapped) }, make: { store.send(.makeTapped) })
        #if os(iOS)
            // The name, then the bot pushed over it: back comes back to the name.
            SheetFrame(
                "New space", width: 420, close: cancel,
                content: {
                    naming(next: actions.next)
                    if store.bot == nil, let problem = store.problem {
                        Text(problem).font(.callout).foregroundStyle(Color.turgaiAccent)
                    }
                },
                buttons: { EmptyView() },
                actions: { Button("Next", action: actions.next).disabled(!step.canNext) },
                step: SheetStep(
                    "Its bot", isShown: Binding(get: { store.bot != nil }, set: { if !$0 { actions.back() } })
                ) {
                    Form {
                        if let bot = store.scope(\.bot, action: \.bot) { BotFields(store: bot) }
                        if let problem = store.problem {
                            Text(problem).font(.callout).foregroundStyle(Color.turgaiAccent)
                        }
                        Section { Button("Make Space", action: actions.make).disabled(!step.canMake) }
                    }
                })
        #else
            SheetFrame(store.title, width: 420, close: cancel) {
                if let bot = store.scope(\.bot, action: \.bot) {
                    BotFields(store: bot)
                } else {
                    naming(next: actions.next)
                }
                if let problem = store.problem {
                    Text(problem).font(.callout).foregroundStyle(Color.turgaiAccent)
                }
            } buttons: {
                AddSpaceStep.Buttons(presentation: step, actions: actions, cancel: cancel)
            } actions: {
                EmptyView()
            }
        #endif
    }

    private func naming(next: @escaping () -> Void) -> NamingStep {
        NamingStep(
            name: $store.name, link: $store.link, canJoin: store.canJoin, next: next,
            join: { store.send(.joinTapped) })
    }
}

/// A new space's name, or an invite's link to join one.
private struct NamingStep: View {
    @Binding var name: String
    @Binding var link: String
    let canJoin: Bool
    let next: () -> Void
    let join: () -> Void

    var body: some View {
        TextField("Name", text: $name).onSubmit(next)
        Divider()
        Text("Join a space").font(.headline)
        HStack {
            TextField("turgai://join/…", text: $link).typedVerbatim().onSubmit(join)
            Button("Join", action: join).disabled(!canJoin)
        }
    }
}

/// What adding a space's step can do: go on to the bot, back to the name, or make the space.
private enum AddSpaceStep {
    struct Presentation: Equatable {
        /// Its name is being written: the bot comes next.
        let naming: Bool
        let canNext: Bool
        let canMake: Bool
    }

    struct Actions {
        let next: () -> Void
        let back: () -> Void
        let make: () -> Void
    }

    /// Its buttons under it, on a Mac, with cancel.
    struct Buttons: View {
        let presentation: Presentation
        let actions: Actions
        let cancel: () -> Void

        var body: some View {
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                if presentation.naming {
                    Button("Next", action: actions.next).keyboardShortcut(.defaultAction)
                        .disabled(!presentation.canNext)
                } else {
                    Button("Back", action: actions.back)
                    Button("Make Space", action: actions.make)
                        .keyboardShortcut(.defaultAction).disabled(!presentation.canMake)
                }
            }
        }
    }
}

/// An invite to a space: its link, to copy and give someone, while it's made a moment, or why it
/// couldn't be.
private struct InviteSheet: View {
    package let store: StoreOf<SidebarFeature.Inviting>
    package let done: () -> Void

    package var body: some View {
        SheetFrame("Invite people to \(store.space.name)", width: 400, close: done) {
            Text("Whoever opens this link joins. It works once.")
                .foregroundStyle(Color.turgaiMuted)
            switch store.invite {
            case .making:
                ProgressView().controlSize(.small)
            case .made(let link):
                Text(link)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.turgaiInk.opacity(0.05), in: .rect(cornerRadius: 8))
            case .failed:
                Text("Couldn't make an invite. Try again.").font(.callout).foregroundStyle(Color.turgaiAccent)
            }
        } buttons: {
            HStack {
                Spacer()
                Button("Copy Link") { store.send(.copyTapped) }.disabled(!store.canCopy)
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
        } actions: {
            Button("Copy Link") { store.send(.copyTapped) }.disabled(!store.canCopy)
        }
    }
}

/// Every space the person is in, those in use, then those archived, to find one by its name and
/// show it.
private struct SpacesSheet: View {
    @Bindable package var store: StoreOf<SidebarFeature.ChoosingSpace>
    package let sections: [SidebarFeature.SpaceSection]
    package let pick: (SpaceID) -> Void
    /// Return in the search: the first found is shown.
    package let submit: () -> Void
    package let done: () -> Void

    package var body: some View {
        SheetFrame("Spaces", width: 360, close: done) {
            TextField("Find a space", text: $store.search).typedVerbatim().onSubmit(submit)
            SpaceListScroll {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(sections) { (section: SidebarFeature.SpaceSection) in
                        Text(section.status == .active ? "Active" : "Archived")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.turgaiMuted)
                            .padding(.top, 8)
                            .padding(.bottom, 2)
                        ForEach(section.choices) { (choice: SidebarFeature.SpaceChoice) in
                            SpaceListRow(choice: choice) { pick(choice.id) }
                        }
                    }
                    if sections.isEmpty {
                        Text("No space is called “\(store.search)”.")
                            .foregroundStyle(Color.turgaiMuted)
                            .padding(.top, 8)
                    }
                }
            }
        } buttons: {
            HStack {
                Spacer()
                Button("Done", action: done).keyboardShortcut(.cancelAction)
            }
        } actions: {
            EmptyView()
        }
    }
}

/// The Spaces list's own scroll on a Mac, 300 points high; on a phone the sheet scrolls it.
private struct SpaceListScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        #if os(macOS)
            ScrollView { content }.frame(height: 300)
        #else
            content
        #endif
    }
}

/// A space in the Spaces list: its mark and its name.
private struct SpaceListRow: View {
    package let choice: SidebarFeature.SpaceChoice
    package let pick: () -> Void

    package var body: some View {
        Button(action: pick) {
            HStack(spacing: 10) {
                SpaceMark(initial: choice.initial, hue: choice.hue, lean: choice.lean, fill: choice.fill)
                Text(choice.space.name).lineLimit(1).foregroundStyle(Color.turgaiInk)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
