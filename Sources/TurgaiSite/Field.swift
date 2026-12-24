import BlinkWeb
import Elementary
import Foundation

/// A position in the field's 1000 × 1000 drawing.
struct Point {
    var x: Double
    var y: Double
}

/// What's fixed behind the page: the stars that gather into the skylark on the last page.
struct Field {
    let birdPoints: [Point]

    private static let box = "viewBox=\"-60 -60 1120 1120\""

    var html: String {
        div(.class("field"), .init(name: "aria-hidden", value: "true")) {
            div(.class("layer scene s-closing")) {
                div(.class("layer reveal"), .animated(FieldMotion.last)) {
                    HTMLRaw(
                        "<svg class=\"art\" \(Self.box)>\(constellation)</svg><div class=\"sky-bird\">\(birdDrawing)</div>")
                }
            }
        }.render()
    }

    private var constellation: String {
        let points = birdPoints.map { Point(x: $0.x * 1000, y: $0.y * 1000) }
        let nearest = points.indices.flatMap { a in
            points.indices.filter { $0 > a }.map { b in (a, b, distance(points[a], points[b])) }
        }
        let shortest = nearest.map(\.2).min() ?? 0
        let lines = nearest.filter { $0.2 < shortest * 1.25 }
            .map {
                "M\(points[$0.0].x.rounded1) \(points[$0.0].y.rounded1)L\(points[$0.1].x.rounded1) \(points[$0.1].y.rounded1)"
            }
            .joined()
        return MotionGroup.wrap("<path d=\"\(lines)\"/>", in: FieldMotion.draw, classes: "constellation")
    }

    private var birdDrawing: String {
        var seed: UInt64 = 7
        func random() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 11) / Double(1 << 53)
        }
        return FieldMotion.bird(birdPoints.map {
            (Point(x: random() * 1120 - 60, y: random() * 1120 - 60), Point(x: $0.x * 1000, y: $0.y * 1000))
        })
    }

    private func distance(_ a: Point, _ b: Point) -> Double {
        ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }
}

extension Double {
    fileprivate var rounded1: String { String(format: "%.1f", self) }
}

extension String {
    var escapedForMarkup: String {
        replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
