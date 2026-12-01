import SwiftUI

/// A sheet's frame, as each platform gives one. On a phone: a navigation bar with its title and ✕
/// to close it; under it, its content as a form the sheet's width, scrolling, and what it does
/// besides closing under that; and, when it has one, a step it goes on to, pushed over it, whose
/// back button comes back. On a Mac: its title over its content, its buttons under it, as a dialog
/// has them, at `width`.
package struct SheetFrame<Content: View, Buttons: View, Actions: View, Step: View>: View {
    let title: String
    let width: CGFloat
    let close: () -> Void
    let content: Content
    /// Its buttons, under it, on a Mac.
    let buttons: Buttons
    /// What it does besides closing, under its content, on a phone.
    let actions: Actions
    /// The step it goes on to, on a phone.
    let step: SheetStep<Step>?

    package init(
        _ title: String, width: CGFloat, close: @escaping () -> Void, @ViewBuilder content: () -> Content,
        @ViewBuilder buttons: () -> Buttons, @ViewBuilder actions: () -> Actions, step: SheetStep<Step>?
    ) {
        self.title = title
        self.width = width
        self.close = close
        self.content = content()
        self.buttons = buttons()
        self.actions = actions()
        self.step = step
    }

    package var body: some View {
        #if os(iOS)
            NavigationStack {
                Form {
                    content
                    Section { actions }
                }
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close, action: close) }
                }
                .navigationDestination(isPresented: step?.isShown ?? .constant(false)) {
                    step?.page
                        .navigationTitle(step?.title ?? "")
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        #else
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.headline)
                content
                buttons
            }
            .padding(20)
            .frame(width: width)
        #endif
    }
}

/// A step a sheet goes on to, on a phone: pushed over it while it's shown, what it's called in the
/// navigation bar, and what it shows. Going back hides it.
package struct SheetStep<Page: View> {
    let title: String
    let isShown: Binding<Bool>
    let page: Page

    package init(_ title: String, isShown: Binding<Bool>, @ViewBuilder page: () -> Page) {
        self.title = title
        self.isShown = isShown
        self.page = page()
    }
}

extension SheetFrame where Step == EmptyView {
    /// With no step to go on to.
    package init(
        _ title: String, width: CGFloat, close: @escaping () -> Void, @ViewBuilder content: () -> Content,
        @ViewBuilder buttons: () -> Buttons, @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, width: width, close: close, content: content, buttons: buttons, actions: actions, step: nil)
    }
}

/// What a sheet listing things, with a form for one while it's written, can do: add one, or, while
/// one's written, cancel or save it.
struct ListFormPresentation: Equatable {
    /// What adding one says.
    let addTitle: String
    /// A form is open.
    let editing: Bool
    let canSave: Bool
}

struct ListFormActions {
    let add: () -> Void
    let cancel: () -> Void
    let save: () -> Void
}

/// A list-and-form sheet's buttons under it, on a Mac: add, or cancel and save; and close.
struct ListFormButtons: View {
    let presentation: ListFormPresentation
    let actions: ListFormActions
    let done: () -> Void

    var body: some View {
        HStack {
            if presentation.editing {
                Spacer()
                Button("Cancel", action: actions.cancel).keyboardShortcut(.cancelAction)
                Button("Save", action: actions.save).keyboardShortcut(.defaultAction).disabled(!presentation.canSave)
            } else {
                Button(presentation.addTitle, action: actions.add)
                Spacer()
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// What a list-and-form sheet does besides closing, in a phone's navigation bar: add, or cancel and
/// save.
struct ListFormBarActions: View {
    let presentation: ListFormPresentation
    let actions: ListFormActions

    var body: some View {
        if presentation.editing {
            Button("Cancel", action: actions.cancel)
            Button("Save", action: actions.save).disabled(!presentation.canSave)
        } else {
            Button(presentation.addTitle, action: actions.add)
        }
    }
}
