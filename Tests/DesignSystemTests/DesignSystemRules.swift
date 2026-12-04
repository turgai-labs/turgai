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
        let found = try Self.lines(matching: Self.laidOut)
        #expect(found.isEmpty, "Laid out outside the design system:\n\(found.joined(separator: "\n"))")
    }

    /// A modifier is a change any view can take, so it's the design system's: a screen's own
    /// parts are views, and what a screen presents, it presents itself.
    @Test
    func theAppsMakeNoModifiers() throws {
        let found = try Self.lines(matching: [#": ViewModifier\b"#])
        #expect(found.isEmpty, "Modifiers outside the design system:\n\(found.joined(separator: "\n"))")
    }

    /// A change a view can take is the system's when more than one place takes it: one taken once
    /// is a screen's own layout under the system's name. Only what says a platform's difference
    /// once, for every view, is the system's however often it's taken.
    @Test
    func theSystemsChangesAreShared() throws {
        let design = Self.root.appending(path: "Sources/TurgaiDesign")
        let saysPlatforms = "Adaptive.swift"
        let declared = try Regex(#"^ *package func ([a-zA-Z]+)\("#)
        var names: [String] = []
        for file in try FileManager.default.contentsOfDirectory(at: design, includingPropertiesForKeys: nil)
        where file.pathExtension == "swift" && file.lastPathComponent != saysPlatforms {
            var inViewExtension = false
            for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") {
                if line.hasPrefix("extension View") {
                    inViewExtension = true
                } else if line == "}" {
                    inViewExtension = false
                }
                if inViewExtension, let match = try declared.firstMatch(in: String(line)),
                    let name = match.output[1].substring
                {
                    names.append(String(name))
                }
            }
        }
        let code = try Self.allSources()
        let takenOnce = names.filter { name in code.ranges(of: ".\(name)(").count < 2 }
        #expect(takenOnce.isEmpty, "Taken in one place only: \(takenOnce.joined(separator: ", "))")
    }

    private static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    /// Every source file's code, one after another.
    private static func allSources() throws -> String {
        var code = ""
        let files = FileManager.default.enumerator(at: root.appending(path: "Sources"), includingPropertiesForKeys: nil)
        while let file = files?.nextObject() as? URL {
            guard file.pathExtension == "swift" else { continue }
            code += try String(contentsOf: file, encoding: .utf8)
        }
        return code
    }

    /// The apps' lines of code with any of `patterns` in them, each with its file and line.
    private static func lines(matching patterns: [String]) throws -> [String] {
        let patterns = try patterns.map { try Regex($0) }
        var found: [String] = []
        for folder in apps {
            let files = FileManager.default.enumerator(
                at: root.appending(path: folder), includingPropertiesForKeys: nil)
            while let file = files?.nextObject() as? URL {
                guard file.pathExtension == "swift",
                    !setAside.contains(where: { file.path(percentEncoded: false).hasSuffix($0) })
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
        return found
    }
}
