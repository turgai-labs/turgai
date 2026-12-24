/// The concept's colours, as its tokens name them. The pages draw only with these.
enum Tokens {
    static let paper100 = "#F8F7F2", paper200 = "#EFEDE6", paper300 = "#E2DFD6", paper400 = "#D9D4CA"
    static let ink950 = "#0B1014", ink900 = "#10161B", ink800 = "#182C3B", ink700 = "#1E272E", ink600 = "#2A353E"
    static let ink500 = "#5B6873", ink400 = "#8B959D", ink300 = "#B9C0C5"
    static let white = "#FFFFFF", black = "#000000"
    static let yellow300 = "#FFE58A", yellow500 = "#FFD340", yellow700 = "#C9A11E"
    static let cobalt300 = "#9DB0FF", cobalt500 = "#3155E7", cobalt700 = "#2440B5"
    static let signal200 = "#FBE1DC", signal300 = "#F28A72", signal500 = "#FF5345", signal700 = "#C93A2E"
    static let green200 = "#DDF3E2", green500 = "#2FA866"
    static let mint400 = "#8FF0EA", mint900 = "#141D1C"
    static let keyWarning = "#FFB938"
    static let accentLime = "#B6F27A", accentSilver = "#D5DCE0", accentOrange = "#FF7A45", accentMint = "#7CF2B0"
    static let accentGold = "#F2C94C"
    static let deviceBody = "#E4DFD5", deviceEdge = "#D6D0C5", deviceButton = "#CFC8BC", deviceShutter = "#F2621C"

    /// The colour words take on a ground: white or ink, whichever contrasts with it more.
    static func text(on colour: String) -> String {
        contrast(colour, white) >= contrast(colour, ink800) ? white : ink800
    }

    /// WCAG contrast ratio between two colours.
    static func contrast(_ one: String, _ other: String) -> Double {
        let (a, b) = (luminance(one), luminance(other))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// WCAG relative luminance of a #RRGGBB colour.
    static func luminance(_ colour: String) -> Double {
        let hex = colour.dropFirst()
        let channels = stride(from: 0, to: 6, by: 2).map { offset -> Double in
            let start = hex.index(hex.startIndex, offsetBy: offset)
            let value = Double(Int(hex[start..<hex.index(start, offsetBy: 2)], radix: 16) ?? 0) / 255
            return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
    }
}

import Foundation
