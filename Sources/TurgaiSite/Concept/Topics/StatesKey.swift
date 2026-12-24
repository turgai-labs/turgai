import Elementary
import Foundation

/// The key's small screen, 98 × 42 pixels, and the companion's five looks drawn on it, each in the same five states.
/// Every pixel is computed from lines, waves, blocks and three-pixel glyphs, as the design system's own key does.
struct KeyLook: HTML {
    enum Look: CaseIterable {
        case wave, eyes, line, terminal, angular

        var name: String {
            switch self {
            case .wave: "Waveform"
            case .eyes: "Eyes"
            case .line: "Line"
            case .terminal: "Terminal"
            case .angular: "Angular"
            }
        }

        /// The look's own colour, as the tokens name it.
        var colour: String {
            switch self {
            case .wave: "var(--key-art-blue-soft)"
            case .eyes: "var(--accent-lime)"
            case .line: "var(--accent-silver)"
            case .terminal: "var(--accent-mint)"
            case .angular: "var(--accent-orange)"
            }
        }
    }

    enum Frame: String, CaseIterable { case idle, listening, thinking, done, unsure }

    let look: Look
    let frame: Frame

    var body: some HTML {
        if look == .wave && frame == .idle {
            // the waveform at rest is the microphone, dimmed
            div(.class("ka ka--dim")) {
                HTMLRaw(
                    "<svg class=\"ic\" viewBox=\"0 0 24 24\"><rect x=\"9\" y=\"3\" width=\"6\" height=\"11\" rx=\"3\"/><path d=\"M6 11a6 6 0 0 0 12 0M12 17v4\"/></svg>"
                )
            }
        } else {
            HTMLRaw(Self.svg(Self.pixels(look, frame)))
        }
    }

    // MARK: drawing on the key's pixels

    static let columns = 98, rows = 42

    /// Pixels in the order they were drawn, each with its colour; drawing over a pixel recolours it in place.
    struct Pixels {
        private(set) var order: [Int] = []
        private(set) var colours: [Int: String] = [:]

        subscript(x: Int, y: Int) -> String? {
            get { colours[y * 1000 + x] }
            set {
                let key = y * 1000 + x
                if colours[key] == nil { order.append(key) }
                colours[key] = newValue
            }
        }

        static func + (base: Pixels, over: Pixels) -> Pixels {
            var merged = base
            for key in over.order { merged[key % 1000, key / 1000] = over.colours[key] }
            return merged
        }

        var drawn: [(x: Int, y: Int, colour: String)] { order.map { ($0 % 1000, $0 / 1000, colours[$0]!) } }
    }

    static func svg(_ pixels: Pixels) -> String {
        "<svg class=\"pix\" viewBox=\"0 0 \(columns) \(rows)\" preserveAspectRatio=\"xMidYMid meet\">"
            + pixels.drawn.map {
                "<rect x=\"\(String(format: "%.2f", Double($0.x) + 0.07))\" y=\"\(String(format: "%.2f", Double($0.y) + 0.07))\" width=\".86\" height=\".86\" fill=\"\($0.colour)\"/>"
            }.joined() + "</svg>"
    }

    /// Bars in two alternating colours, centred, each so many steps of two pixels with a gap of one.
    static func wave(_ first: String, _ second: String, heights: [Int] = [2, 3, 5, 4, 7, 9, 13, 9, 7, 11, 7, 5, 3, 2]) -> Pixels {
        var pixels = Pixels()
        let (bar, gap) = (2, 2)
        let left = (columns - (heights.count * bar + (heights.count - 1) * gap)) / 2
        for (index, height) in heights.enumerated() {
            let top = (rows - (height * 3 - 1)) / 2
            for step in 0..<height {
                for dy in 0..<2 {
                    for dx in 0..<bar { pixels[left + index * (bar + gap) + dx, top + step * 3 + dy] = index % 2 == 0 ? first : second }
                }
            }
        }
        return pixels
    }

    /// Every pixel whose centre lies within half the thickness of the polyline.
    static func line(_ points: [(Double, Double)], _ thickness: Double, _ colour: String) -> Pixels {
        var pixels = Pixels()
        for x in 0..<columns {
            for y in 0..<rows {
                let (cx, cy) = (Double(x) + 0.5, Double(y) + 0.5)
                for (a, b) in zip(points, points.dropFirst()) {
                    let (vx, vy) = (b.0 - a.0, b.1 - a.1)
                    let t = max(0, min(1, ((cx - a.0) * vx + (cy - a.1) * vy) / (vx * vx + vy * vy)))
                    if hypot(cx - (a.0 + t * vx), cy - (a.1 + t * vy)) <= thickness / 2 {
                        pixels[x, y] = colour
                        break
                    }
                }
            }
        }
        return pixels
    }

    /// A block with its corners cut by so many pixels.
    static func block(_ left: Int, _ top: Int, _ width: Int, _ height: Int, _ colour: String, cut: Int = 1) -> Pixels {
        var pixels = Pixels()
        for y in 0..<height {
            for x in 0..<width where !((x < cut || x >= width - cut) && (y < cut || y >= height - cut)) {
                pixels[left + x, top + y] = colour
            }
        }
        return pixels
    }

    /// A glyph from rows of "#" and ".", each pixel drawn as a square of `scale`, centred on `centre`.
    static func glyph(_ glyphRows: [String], scale: Int, _ colour: String, centre: Int, top: Int) -> Pixels {
        var pixels = Pixels()
        let left = centre - glyphRows[0].count * scale / 2
        for (r, row) in glyphRows.enumerated() {
            for (c, mark) in row.enumerated() where mark == "#" {
                for dy in 0..<scale {
                    for dx in 0..<scale { pixels[left + c * scale + dx, top + r * scale + dy] = colour }
                }
            }
        }
        return pixels
    }

    static let font: [Character: [String]] = [
        ">": ["#..", ".#.", "..#", ".#.", "#.."], "O": ["###", "#.#", "#.#", "#.#", "###"], "K": ["#.#", "##.", "#..", "##.", "#.#"],
        "?": ["###", "..#", ".##", "...", ".#."], ".": ["...", "...", "...", "...", ".#."], "_": ["...", "...", "...", "...", "###"],
    ]

    /// Words in the three-pixel font, three times over, centred.
    static func words(_ text: String, _ colour: String) -> Pixels {
        var glyphRows = Array(repeating: "", count: 5)
        for character in text {
            let shape = font[character] ?? Array(repeating: "...", count: 5)
            for r in 0..<5 { glyphRows[r] += shape[r] + "." }
        }
        return glyph(glyphRows, scale: 3, colour, centre: columns / 2, top: (rows - 15) / 2)
    }

    static let question = [".###.", "##.##", "...##", "..##.", "..##.", ".....", "..##."]

    static func pixels(_ look: Look, _ frame: Frame) -> Pixels {
        let c = look.colour
        let dim = "var(--key-art-dim)"
        switch (look, frame) {
        case (.wave, .idle): return Pixels()
        case (.wave, .listening): return wave("var(--key-art-blue)", "var(--key-art-blue-soft)")
        case (.wave, .thinking): return [30, 41, 52, 63].map { block($0, 18, 6, 6, "var(--key-warning)") }.reduce(Pixels(), +)
        case (.wave, .done): return line([(36, 22), (45, 30), (63, 12)], 3, "var(--key-positive)")
        case (.wave, .unsure): return glyph(question, scale: 3, "var(--key-art-neutral)", centre: columns / 2, top: 10)

        case (.eyes, .idle): return block(32, 14, 8, 14, c, cut: 2) + block(58, 14, 8, 14, c, cut: 2)
        case (.eyes, .listening): return block(31, 11, 10, 17, c, cut: 3) + block(57, 11, 10, 17, c, cut: 3)
        case (.eyes, .thinking): return block(35, 12, 7, 9, c, cut: 2) + block(61, 12, 7, 9, c, cut: 2)
        case (.eyes, .done): return line([(29, 25), (36, 18), (43, 25)], 3, c) + line([(55, 25), (62, 18), (69, 25)], 3, c)
        case (.eyes, .unsure): return block(32, 14, 8, 14, c, cut: 2) + block(58, 20, 8, 5, c) + line([(56, 12), (68, 15)], 2, c)

        case (.line, .idle): return line([(30, 21), (68, 21)], 1.6, c)
        case (.line, .listening): return line((0..<32).map { (18 + Double($0) * 2, 21 + 6 * sin(Double($0) / 2.2)) }, 1.8, c)
        case (.line, .thinking): return line([(30, 21), (44, 21)], 1.6, c) + line([(54, 21), (68, 21)], 1.6, dim) + block(47, 19, 4, 4, c)
        case (.line, .done): return line([(37, 22), (45, 29), (62, 13)], 2, c)
        case (.line, .unsure): return line([(30, 24), (68, 18)], 1.6, c)

        case (.terminal, .listening): return wave(c, "var(--key-art-terminal)", heights: [2, 4, 6, 4, 7, 9, 7, 4, 6, 3, 2])
        case (.terminal, .idle): return words(">_", c)
        case (.terminal, .thinking): return words("...", c)
        case (.terminal, .done): return words("OK", c)
        case (.terminal, .unsure): return words("??", c)

        case (.angular, .idle): return line([(26, 15), (42, 22)], 4, c) + line([(72, 15), (56, 22)], 4, c)
        case (.angular, .listening): return line([(24, 20), (43, 20)], 5, c) + line([(55, 20), (74, 20)], 5, c)
        case (.angular, .thinking): return line([(27, 22), (42, 16)], 4, c) + line([(56, 22), (71, 16)], 4, c)
        case (.angular, .done): return line([(26, 24), (42, 16)], 4, c) + line([(72, 24), (56, 16)], 4, c)
        case (.angular, .unsure): return line([(26, 15), (42, 22)], 4, c) + line([(56, 20), (72, 20)], 4, dim)
        }
    }
}
