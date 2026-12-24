import Foundation

/// Continuous ("smoothed") corners, the curve Turgai's screens and its device share: each corner is a circular arc
/// in the middle, eased in from the straight edges by two cubic Béziers, so the curvature has no jump. With smoothing
/// ξ a corner starts (1 + ξ)·R from the corner point; 0.6 matches iOS. Built as Figma describes its squircles,
/// the same as the design system's corners.py.
enum SmoothCorners {
    static let smoothing = 0.6

    /// The SVG path of a `width` × `height` rectangle with continuous corners of `radius`.
    static func path(width: Double, height: Double, radius: Double, smoothing: Double = smoothing) -> String {
        let corner = Corner(radius: radius, smoothing: smoothing, room: min(width, height) / 2)
        let (a, b, c, d, p, s, r) = (corner.a, corner.b, corner.c, corner.d, corner.extent, corner.arc, corner.radius)
        let f = { (value: Double) in String(format: "%.3f", value) }
        return "M\(f(width - p)) \(f(0)) "
            + "c\(f(a)) 0 \(f(a + b)) 0 \(f(a + b + c)) \(f(d)) a\(f(r)) \(f(r)) 0 0 1 \(f(s)) \(f(s)) c\(f(d)) \(f(c)) \(f(d)) \(f(b + c)) \(f(d)) \(f(a + b + c)) "
            + "L\(f(width)) \(f(height - p)) "
            + "c0 \(f(a)) 0 \(f(a + b)) \(f(-d)) \(f(a + b + c)) a\(f(r)) \(f(r)) 0 0 1 \(f(-s)) \(f(s)) c\(f(-c)) \(f(d)) \(f(-(b + c))) \(f(d)) \(f(-(a + b + c))) \(f(d)) "
            + "L\(f(p)) \(f(height)) "
            + "c\(f(-a)) 0 \(f(-(a + b))) 0 \(f(-(a + b + c))) \(f(-d)) a\(f(r)) \(f(r)) 0 0 1 \(f(-s)) \(f(-s)) c\(f(-d)) \(f(-c)) \(f(-d)) \(f(-(b + c))) \(f(-d)) \(f(-(a + b + c))) "
            + "L\(f(0)) \(f(p)) "
            + "c0 \(f(-a)) 0 \(f(-(a + b))) \(f(d)) \(f(-(a + b + c))) a\(f(r)) \(f(r)) 0 0 1 \(f(s)) \(f(-s)) c\(f(c)) \(f(-d)) \(f(b + c)) \(f(-d)) \(f(a + b + c)) \(f(-d)) Z"
    }

    /// One corner's measures. Where the shape has too little room, the smoothing gives way first, then the radius.
    private struct Corner {
        let a, b, c, d, extent, arc, radius: Double

        init(radius requestedRadius: Double, smoothing requestedSmoothing: Double, room: Double) {
            var smoothing = requestedSmoothing
            var radius = requestedRadius
            var extent = (1 + smoothing) * radius
            if extent > room {
                smoothing = radius > 0 ? max(0, min(smoothing, room / radius - 1)) : 0
                extent = min((1 + smoothing) * radius, room)
                radius = min(radius, room)
            }
            let arcMeasure = 90 * (1 - smoothing)
            let arc = sin(arcMeasure / 2 * .pi / 180) * radius * 2.0.squareRoot()
            let alpha = (90 - arcMeasure) / 2
            let p3p4 = radius * tan(alpha / 2 * .pi / 180)
            let beta = 45 * smoothing
            let c = p3p4 * cos(beta * .pi / 180)
            let d = c * tan(beta * .pi / 180)
            let b = (extent - arc - c - d) / 3
            self.a = 2 * b
            self.b = b
            self.c = c
            self.d = d
            self.extent = extent
            self.arc = arc
            self.radius = radius
        }
    }
}
