import Foundation

/// BlurHash's linear RGB cosine coefficients, kept in memory between encoding
/// and drawing. No Base83 transport is needed inside the generator.
/// https://github.com/woltapp/blurhash/blob/master/Algorithm.md
struct BlurHash {
    private typealias RGB = SIMD3<Float>
    private var factors = InlineArray<12, RGB>(repeating: .zero)
    private let columns: Int
    private let rows: Int

    /// The caller supplies tightly packed sRGB pixels with one padding byte per pixel.
    init(rgba: Span<UInt8>, width: Int, height: Int) {
        precondition(width > 0 && height > 0 && rgba.count == width * height * 4)
        columns = width >= height ? 4 : 3
        rows = 12 / columns

        // Separate horizontal and vertical sums. Only one row of sums is live.
        for y in 0..<height {
            var row = InlineArray<4, RGB>(repeating: .zero)
            for x in 0..<width {
                let p = (y * width + x) * 4
                let color = RGB(Self.linear(rgba[p]), Self.linear(rgba[p + 1]), Self.linear(rgba[p + 2]))
                for i in 0..<columns {
                    row[i] += color * Self.basis(i, x, width)
                }
            }
            for j in 0..<rows {
                let weight = Self.basis(j, y, height)
                for i in 0..<columns { factors[j * columns + i] += row[i] * weight }
            }
        }

        let count = Float(width * height)
        factors[0] /= count
        var peak: Float = 0
        for i in 1..<factors.count {
            factors[i] *= 2 / count
            let c = factors[i]
            peak = max(peak, abs(c.x), abs(c.y), abs(c.z))
        }

        // Round-trip through BlurHash's 8-bit DC and 19-level signed AC values.
        let scale = min(83, max(1, floor(peak * 166 + 0.5))) / 166
        for channel in 0..<3 {
            factors[0][channel] = Self.linear(Self.sRGB(factors[0][channel]))
            for i in 1..<factors.count {
                let value = factors[i][channel] / scale
                let level = min(9, floor(sqrt(abs(value)) * 9 + 0.5)) / 9
                factors[i][channel] = copysign(level * level * scale, value)
            }
        }
    }

    /// Write straight into the destination bitmap.
    func draw(into pixels: inout MutableSpan<UInt8>, width: Int, height: Int) {
        precondition(pixels.count == width * height * 4)
        for y in 0..<height {
            var row = InlineArray<4, RGB>(repeating: .zero)
            for j in 0..<rows {
                let weight = Self.basis(j, y, height)
                for i in 0..<columns { row[i] += factors[j * columns + i] * weight }
            }
            for x in 0..<width {
                var color = RGB.zero
                for i in 0..<columns { color += row[i] * Self.basis(i, x, width) }
                let p = (y * width + x) * 4
                pixels[p] = Self.sRGB(color.x)
                pixels[p + 1] = Self.sRGB(color.y)
                pixels[p + 2] = Self.sRGB(color.z)
                pixels[p + 3] = 255
            }
        }
    }

    private static func basis(_ mode: Int, _ position: Int, _ length: Int) -> Float {
        cos(Float.pi * Float(mode * position) / Float(length))
    }

    private static func linear(_ byte: UInt8) -> Float {
        let v = Float(byte) / 255
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    private static func sRGB(_ component: Float) -> UInt8 {
        let v = min(1, max(0, component))
        let encoded = v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
        return UInt8(encoded * 255 + 0.5)
    }
}
