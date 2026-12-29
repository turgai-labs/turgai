import ArgumentParser
import BlinkCoreText
import BlinkLayout
import MotionInspect
import BlinkVideo
import Foundation

/// Writes the film, or pictures of some of its moments, to look at while it's made.
struct FilmCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "film", abstract: "Films what Turgai is, as a video. Run it from the repository's root.")

    @Argument(help: "The video to write, an .mp4; with --at, the folder for the pictures.", completion: .file())
    var output: String

    @Option(name: .customLong("at"), parsing: .upToNextOption, help: "Only these moments, in seconds, as pictures.")
    var moments: [Double] = []

    @Flag(help: "The one-minute film, rather than the two-minute one.")
    var short = false

    @Flag(help: "The film that tells what Turgai is for, a little over a minute.")
    var story = false

    @Flag(help: "In 4K: twice the pixels each way, everything drawn at that size.")
    var uhd = false

    @Flag(help: "Says what the film's text does that would trip whoever watches it, and writes a picture of each.")
    var inspect = false

    /// On the main actor for its stack: Blink lays a scene out by recursion, and the film is nested deeper than the
    /// other threads' small stacks hold.
    @MainActor
    func run() async throws {
        let film = try Film.read()
        let scene = story ? StoryFilm(film: film).scene : short ? ShortFilm(film: film).scene : film.scene
        let renderer = try VideoRenderer()
        let url = URL(fileURLWithPath: output)
        let scale: Scale = uhd ? 2 : 1
        guard !inspect else { return try await Self.inspect(scene, picturesIn: url, by: renderer) }
        guard moments.isEmpty else {
            try await renderer.stills(scene, at: moments.map { scene.frame(at: .seconds($0)) }, to: url, scale: scale)
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        print("\(try await renderer.render(scene, to: url, scale: scale)) frames")
    }

    /// What's found of the film's text that lasts: text over text, text smaller than the film's own smallest, and text
    /// resting past an edge, each with how long it's so and a picture of it at its worst. The phone's screen and the
    /// concept's have the app's and the concept's own sizes, so those aren't asked of them, by their names.
    @MainActor
    private static func inspect(_ scene: Scene, picturesIn folder: URL, by renderer: VideoRenderer) async throws {
        func isOwn(_ identity: Identity) -> Bool {
            identity.steps.contains {
                if case .named(let name) = $0 { name.hasPrefix("phone") || name.hasPrefix("concept") } else { false }
            }
        }
        let found = Inspection.inspect(
            Composition(scene, measure: .coreText), lasting: scene.length, in: scene.size,
            for: [.textOverlap, .minimumTextSize(27.5), .textPastFrame],
            // Their words are as small as the app and the concept have them: they can still be over each other.
            ignoring: { identity, check in if case .minimumTextSize = check { isOwn(identity) } else { false } }
        )
        .filter { $0.seconds >= 0.5 }
        func time(_ moment: Moment) -> String { String(format: "%05.2f", moment.sinceStart / .seconds(1)) }
        for finding in found {
            let what =
                switch finding.kind {
                case .overlap(let one, let other, let most): "text over text, \(Int(most * 100)) %: \(one) / \(other)"
                case .small(let string, let height): "small text, \(Int(height.rounded())) high: \(string)"
                case .pastFrame(let string): "text past an edge: \(string)"
                }
            print("\(time(finding.from))–\(time(finding.until))  \(what)")
        }
        print("\(found.count) found that last half a second or more")
        guard !found.isEmpty else { return }
        try await renderer.stills(scene, at: found.map { scene.frame(at: $0.worstAt) }, to: folder)
    }
}
