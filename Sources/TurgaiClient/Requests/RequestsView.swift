import SwiftUI
import TurgaiModels

#if os(macOS)
    import AppKit
#endif

/// Asks about the oldest request waiting for the person's answer in their spaces, wherever they are
/// in the app, bringing it forward to ask: a menu bar app sits behind the others. Only an answer by
/// whoever may give it counts, as its space decides.
package struct RequestAlert: ViewModifier {
    let asked: RequestsFeature.Waiting?
    /// Why the last answer wasn't taken, when it wasn't.
    let problem: String?
    let answer: (RequestsFeature.Waiting, AccessAnswer) -> Void

    package init(
        asked: RequestsFeature.Waiting?, problem: String?,
        answer: @escaping (RequestsFeature.Waiting, AccessAnswer) -> Void
    ) {
        self.asked = asked
        self.problem = problem
        self.answer = answer
    }

    package func body(content: Content) -> some View {
        content
            .alert(
                "Allow this in \(asked?.space.name ?? "this space")?", isPresented: .constant(asked != nil),
                presenting: asked
            ) {
                (asked: RequestsFeature.Waiting) in
                Button("No", role: .cancel) { answer(asked, .no) }
                Button("Once") { answer(asked, .once) }
                Button("Always") { answer(asked, .always) }
                Button("Everyone") { answer(asked, .everyone) }
            } message: { (asked: RequestsFeature.Waiting) in
                Text(
                    ([problem].compactMap { $0 } + [
                        asked.request.request, "Always and Everyone allow \(asked.request.fromNowOn).",
                    ]).joined(separator: "\n\n"))
            }
            .onChange(of: asked?.id) { _, id in
                // On a Mac, a question waiting for an answer brings the app forward.
                #if os(macOS)
                    if id != nil { NSApplication.shared.activate() }
                #endif
            }
    }
}
