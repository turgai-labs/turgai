// Run from the repository root with swift run --package-path scripts/ConceptMotion
import BlinkCoreText
import BlinkWeb
import Foundation

if CommandLine.arguments.dropFirst().contains("--homepage") {
    try HomePreview.write()
    exit(0)
}
// Writes the weather story and the pattern behind it into a folder: swift run --package-path scripts/ConceptMotion ConceptMotion --story <folder>
if let flag = CommandLine.arguments.firstIndex(of: "--story"), CommandLine.arguments.indices.contains(flag + 1) {
    let folder = URL(fileURLWithPath: CommandLine.arguments[flag + 1], isDirectory: true)
    try WeatherStory.write(to: folder)
    try PartsPattern.write(to: folder)
    try ObjectStory.write(to: folder)
    exit(0)
}

let transparent = Color(sRGB: 0, alpha: 0)
let paper = Color(sRGB: 0xf8f7f2)
let ink = Color(sRGB: 0x182c3b)
let blue = Color(sRGB: 0x3155e7)
let yellow = Color(sRGB: 0xffd340)

func export(_ name: String, _ scene: Scene) throws {
    let folder = URL(fileURLWithPath: "Sources/TurgaiSite/Resources/Concept", isDirectory: true)
    let composition = Composition(scene, measure: .coreText)
    let motion = SVGRenderer.drawing(of: composition, playing: .once)
    let still = SVGRenderer.drawing(of: composition, at: .seconds(2))
    for (suffix, drawing) in [("", motion), ("-still", still)] {
        try drawing.write(to: folder.appending(path: name + suffix + ".svg"), atomically: true, encoding: .utf8)
    }
}

func move(_ from: Point, _ to: Point) -> Track<Point> {
    Track(from).hold(for: .milliseconds(700)).slowInOut(to: to, over: .milliseconds(450))
}

// In Chromium, transform-only SVGs can jump to the last frame. Fade in before moving.
let appear = Track<Opacity>(0).slowInOut(to: 1, over: .milliseconds(160))

// Space. Distance alone makes a pair.
try export("space-pair", Scene(size: Size(width: 640, height: 116), length: .seconds(2), background: transparent) {
    Group {
        let dot = Circle().size(Size(width: 96, height: 96)).fill(blue)
        dot.at(Point(x: 48, y: 58))
        dot.at(move(Point(x: 320, y: 58), Point(x: 152, y: 58)))
        dot.at(Point(x: 592, y: 58))
    }.opacity(appear)
})

// States. Keep the platform and the scheduled departure in place.
let reveal = Track<Opacity>(0).hold(for: .milliseconds(900)).slowInOut(to: 1, over: .milliseconds(250))
try export("states-delay", Scene(size: Size(width: 640, height: 144), length: .seconds(2), background: transparent) {
    RoundedRectangle(cornerRadius: 20).size(Size(width: 640, height: 144)).fill(ink).at(Point(x: 320, y: 72))
    Text("17:02").font(.system(size: 60, weight: .bold)).color(paper).at(Point(x: 110, y: 72))
    Text("Platform 2").font(.system(size: 34, weight: .bold)).color(paper).at(Point(x: 523, y: 72))
    Rectangle().size(Size(width: 174, height: 5)).fill(yellow).at(Point(x: 110, y: 72)).opacity(reveal)
    Text("17:12").font(.system(size: 60, weight: .bold)).color(yellow).at(Point(x: 306, y: 72)).opacity(reveal)
})

// Motion. The time stays anchored as the departure opens to show its details.
let details = Track<Opacity>(0).hold(for: .milliseconds(1080)).slowInOut(to: 1, over: .milliseconds(200))
let expand = Track(Size(width: 220, height: 116)).hold(for: .milliseconds(700))
    .slowInOut(to: Size(width: 640, height: 220), over: .milliseconds(450))
try export("motion-departure", Scene(size: Size(width: 640, height: 220), length: .seconds(2), background: transparent) {
    RoundedRectangle(cornerRadius: 20).size(expand).fill(blue)
        .at(move(Point(x: 110, y: 58), Point(x: 320, y: 110)))
    Text("17:12").font(.system(size: 60, weight: .bold)).color(paper).at(Point(x: 110, y: 58))
    Text("Platform 2").font(.system(size: 34, weight: .bold)).color(paper).at(Point(x: 523, y: 58)).opacity(details)
    Text("10 min late").font(.system(size: 36, weight: .bold)).color(yellow).at(Point(x: 128, y: 162)).opacity(details)
})

// Layers. The back stays put as the other two sheets slide forward.
try export("layers-sheets", Scene(size: Size(width: 640, height: 280), length: .seconds(2), background: transparent) {
    Group {
        let sheet = RoundedRectangle(cornerRadius: 20).size(Size(width: 400, height: 176))
        let origin = Point(x: 200, y: 88)
        sheet.fill(ink).at(origin)
        sheet.fill(blue).at(move(origin, Point(x: 320, y: 140)))
        sheet.fill(yellow).at(move(origin, Point(x: 440, y: 192)))
    }.opacity(appear)
})
