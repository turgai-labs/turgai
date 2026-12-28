import ArgumentParser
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

    @Flag(help: "In 4K: the story, with twice the pixels each way.")
    var uhd = false

    /// On the main actor for its stack: Blink lays a scene out by recursion, and the film is nested deeper than the
    /// other threads' small stacks hold.
    @MainActor
    func run() async throws {
        let film = try Film.read()
        let scene = story ? StoryFilm(film: film).scene(times: uhd ? 2 : 1) : short ? ShortFilm(film: film).scene : film.scene
        let renderer = try VideoRenderer()
        let url = URL(fileURLWithPath: output)
        guard moments.isEmpty else {
            try await renderer.stills(scene, at: moments.map { scene.frame(at: .seconds($0)) }, to: url)
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        print("\(try await renderer.render(scene, to: url)) frames")
    }
}
