import SwiftUI
import TurgaiDesign

/// What went wrong, as a row of a form: a warning sign and why, in the system's red.
package struct ErrorMessage: View {
    let text: String

    package init(_ text: String) {
        self.text = text
    }

    package var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
    }
}
