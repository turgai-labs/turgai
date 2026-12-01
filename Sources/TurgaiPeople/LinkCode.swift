#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What one way in shows for another to enter, to say they're the same human: six letters and
/// digits that can't be mistaken for each other, written `K7Q-4P2`.
public struct LinkCode: Hashable, Codable, Sendable, CustomStringConvertible {
    /// The letters and digits a code is made of: none that reads as another.
    public static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    public let rawValue: String

    /// The code `written`, however it was typed: in any case, with or without its dash and spaces.
    public init?(_ written: String) {
        let letters = written.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard letters.count == 6, letters.allSatisfy(Self.alphabet.contains) else { return nil }
        self.rawValue = letters
    }

    /// A new code, at random.
    public static func random() -> Self {
        Self(String((0..<6).map { _ in alphabet.randomElement()! }))!
    }

    public var description: String {
        "\(rawValue.prefix(3))-\(rawValue.suffix(3))"
    }
}

/// What `/link` asks for: a new code to enter as one's other way in, or that a code given here be
/// entered.
public enum LinkAsk: Sendable, Equatable {
    case newCode
    case code(LinkCode)
    /// What was given isn't a code at all.
    case notACode(String)

    /// The ask `argument` makes: none asks for a new code.
    public init(_ argument: String?) {
        guard let argument, !argument.isEmpty else {
            self = .newCode
            return
        }
        self = LinkCode(argument).map(LinkAsk.code) ?? .notACode(argument)
    }
}
