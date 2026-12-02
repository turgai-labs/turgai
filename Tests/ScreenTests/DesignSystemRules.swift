import Foundation
import Testing

/// The design system holds every screen's layout: outside TurgaiDesign, the apps' code only puts
/// its parts together. It never pads, spaces, rounds or sizes anything itself, so no screen can be
/// laid out its own way, and a change to the system reaches every screen.
struct DesignSystemRules {
    /// What only the design system says: padding, a spacing, corner or size of its own, a grid.
    private static let laidOut = [
        #"\.padding\("#, #"\.scenePadding\("#, #"\bSpacing\."#, #"\bCorner\."#, #"\bSize\."#,
        #"spacing: [1-9]"#, #"cornerRadius: [0-9]"#, #"\.frame\([^)]*: [0-9]"#, #"\bGrid\("#,
    ]

    /// The apps' own code, outside the design system.
    private static let apps = ["Sources/TurgaiClient", "Sources/MacApp", "Sources/PhoneApp"]
    /// Kept, not used: the Mac's own glass panel, set aside while the Mac uses the system's sidebar.
    private static let setAside = ["Sources/MacApp/Sidebar/SidebarView.swift"]

    @Test
    func theAppsLayNothingOutThemselves() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let patterns = try Self.laidOut.map { try Regex($0) }
        var found: [String] = []
        for folder in Self.apps {
            let files = FileManager.default.enumerator(
                at: root.appending(path: folder), includingPropertiesForKeys: nil)
            while let file = files?.nextObject() as? URL {
                guard file.pathExtension == "swift",
                    !Self.setAside.contains(where: { file.path(percentEncoded: false).hasSuffix($0) })
                else { continue }
                let lines = try String(contentsOf: file, encoding: .utf8).split(
                    separator: "\n", omittingEmptySubsequences: false)
                for (number, line) in lines.enumerated() {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    guard !code.hasPrefix("//") else { continue }
                    if patterns.contains(where: { code.contains($0) }) {
                        found.append(
                            "\(file.path(percentEncoded: false).replacing(root.path(percentEncoded: false), with: "")):\(number + 1): \(code)"
                        )
                    }
                }
            }
        }
        #expect(found.isEmpty, "Laid out outside the design system:\n\(found.joined(separator: "\n"))")
    }
}
