import CoreText
import Foundation

/// Text sized when the page is built, as the browser would lay it out: the concept's fonts, measured with
/// their own advances, so a line can fill a width exactly with no script on the page.
enum TextFit {
    /// The concept's variable fonts, as the page loads them.
    enum Face: String {
        case geist = "concept-geist"
        case archivo = "concept-archivo"
        case inter = "concept-inter"
    }

    /// The font size at which `text`, tracked by `tracking` ems a character, is exactly `width` points wide.
    static func size(
        filling width: Double, with text: String, in face: Face, weight: Double = 400, stretch: Double = 100, tracking: Double = 0
    ) throws -> Double {
        let advance = try advance(of: text, in: face, size: 1, weight: weight, stretch: stretch)
        return width / (advance + tracking * Double(text.count))
    }

    /// The width `text` takes at `size` points.
    static func advance(of text: String, in face: Face, size: Double, weight: Double = 400, stretch: Double = 100) throws -> Double {
        let font = try font(face, size: size, weight: weight, stretch: stretch)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    /// How far the first character's ink starts after its origin, in ems: a line moved left by it hangs its ink on the margin.
    static func leftBearing(of text: String, in face: Face, weight: Double = 400, stretch: Double = 100) throws -> Double {
        let font = try font(face, size: 1000, weight: weight, stretch: stretch)
        guard !text.isEmpty else { return 0 }
        // the glyph as the text is shaped, so a tabular figure is measured, not the one the character maps to
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        guard let run = (CTLineGetGlyphRuns(line) as? [CTRun])?.first else { throw CocoaError(.fileReadCorruptFile) }
        var glyph = CGGlyph()
        CTRunGetGlyphs(run, CFRange(location: 0, length: 1), &glyph)
        var bounds = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, &bounds, 1)
        return bounds.minX / 1000
    }

    private static func font(_ face: Face, size: Double, weight: Double, stretch: Double) throws -> CTFont {
        guard let url = Bundle.module.url(forResource: face.rawValue, withExtension: "woff2"),
            let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
            let descriptor = descriptors.first
        else { throw CocoaError(.fileReadCorruptFile) }
        let base = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        // the variation axes by their tags: 'wght' and 'wdth'
        let variations: [NSNumber: Double] = [
            NSNumber(value: 0x7767_6874): weight,
            NSNumber(value: 0x7764_7468): stretch,
        ]
        // tabular figures, as the concept sets every figure that is measured: each digit takes the same width
        let tabular: [[String: Any]] = [[kCTFontOpenTypeFeatureTag as String: "tnum", kCTFontOpenTypeFeatureValue as String: 1]]
        let varied = CTFontDescriptorCreateCopyWithAttributes(
            CTFontCopyFontDescriptor(base),
            [kCTFontVariationAttribute: variations, kCTFontFeatureSettingsAttribute: tabular] as CFDictionary)
        return CTFontCreateWithFontDescriptor(varied, size, nil)
    }
}
