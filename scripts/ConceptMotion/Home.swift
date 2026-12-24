import Foundation

/// Keep the old preview URL available without running a second animation generator.
enum HomePreview {
    static func write() throws {
        let root = URL(fileURLWithPath: "Clients/Website", isDirectory: true)
        var page = try String(contentsOf: root.appending(path: "index.html"), encoding: .utf8)
        guard let head = page.range(of: "<head>") else { throw CocoaError(.fileReadCorruptFile) }
        page.insert(contentsOf: #"<meta name="robots" content="noindex">"#, at: head.upperBound)
        try page.write(to: root.appending(path: "blink.html"), atomically: true, encoding: .utf8)
    }
}
