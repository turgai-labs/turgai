import TurgaiEssentials

/// One change to code, as Claude Code's and OpenCode's `edit` make one: the text `old` replaced
/// with `new`, where `old` is found once, or everywhere it's found when `all`.
///
/// `old` is looked for as written first, then, as OpenCode looks after Cline and Gemini CLI, each
/// line trimmed, then its whitespace as one space, then its indentation as the code's: what a
/// model quoting code gets wrong most. What's found is replaced, and `new` takes the indentation
/// the code has there in place of the quote's.
public struct CodeEdit: Sendable, Equatable {
    let old: String
    let new: String
    var all = false

    /// Why an edit wasn't made.
    public enum Refused: Error, Equatable, CustomStringConvertible {
        case nothingQuoted
        case unchanged
        case notFound
        /// Found this many times, when one was asked for.
        case found(Int)

        public var description: String {
            switch self {
            case .nothingQuoted: "`old_string` is empty: quote the code to replace."
            case .unchanged: "`old_string` and `new_string` are the same: nothing changes."
            case .notFound: "`old_string` isn't in the code. Quote it as the code has it."
            case .found(let count):
                "`old_string` is in the code \(count) times. Quote more of the code around it to say which, or set `replace_all`."
            }
        }
    }

    /// `code` with the edit made, and how many places it changed.
    func applied(to code: String) throws(Refused) -> (code: String, replaced: Int) {
        guard !old.isEmpty else { throw .nothingQuoted }
        guard old != new else { throw .unchanged }
        var found: Int?
        for quoted in Self.candidates(of: old, in: code) where !quoted.isEmpty {
            let places = code.ranges(of: quoted).count
            guard places > 0 else { continue }
            let new = quoted == old ? new : Self.reindented(new, from: old, to: quoted)
            if all { return (code.replacing(quoted, with: new), places) }
            guard places == 1 else {
                found = found ?? places
                continue
            }
            return (code.replacing(quoted, with: new, maxReplacements: 1), 1)
        }
        throw found.map(Refused.found) ?? .notFound
    }

    /// The lines of `code` most like `quote`: as many as it has, the ones sharing the most words
    /// with its lines. None when nothing in the code is like it.
    static func closest(to quote: String, in code: String) -> String? {
        var quoted = lines(of: quote)
        if quoted.count > 1, quoted.last?.isEmpty == true { quoted.removeLast() }
        let codeLines = lines(of: code)
        guard !quoted.isEmpty else { return nil }
        let count = min(quoted.count, codeLines.count)
        let wanted = quoted.prefix(count).map(words)
        var best: (score: Double, start: Int)?
        for start in 0...(codeLines.count - count) {
            let score = zip(wanted, codeLines[start..<(start + count)].map(words)).reduce(0.0) { total, pair in
                let shared = pair.0.intersection(pair.1).count
                let all = pair.0.union(pair.1).count
                return total + (all == 0 ? 0 : Double(shared) / Double(all))
            }
            if score > (best?.score ?? 0) { best = (score, start) }
        }
        return best.map { codeLines[$0.start..<($0.start + count)].joined(separator: "\n") }
    }

    /// The lines of `after` that `before` doesn't have, with a line around them: where an edit
    /// changed the code, as it is now.
    static func changed(from before: String, to after: String, around: Int = 1) -> String {
        let old = lines(of: before), new = lines(of: after)
        let same = zip(old, new).prefix { $0 == $1 }.count
        let sameAtEnd = zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count
        let end = max(same, new.count - min(sameAtEnd, min(old.count, new.count) - same))
        let shown = max(0, same - around)..<min(new.count, end + around)
        return new[shown].joined(separator: "\n")
    }

    private static func words(_ line: String) -> Set<Substring> {
        Set(line.split { !($0.isLetter || $0.isNumber || $0 == "_") })
    }

    /// The texts of `code` that `old` may mean, the closest first: as written; the lines that
    /// match its lines, each trimmed; those whose whitespace matches as one space; those whose
    /// lines match once each's common indentation is taken away.
    static func candidates(of old: String, in code: String) -> [String] {
        [old]
            + windows(of: old, in: code) { $0.map { $0.trimmed(while: \.isWhitespace) } }
            + windows(of: old, in: code) {
                [$0.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")]
            }
            + windows(of: old, in: code, matching: unindented)
    }

    /// The runs of `code`'s lines as many as `old`'s whose lines, read by `reading`, are `old`'s
    /// read the same way: each as `code` has it.
    private static func windows(of old: String, in code: String, matching reading: ([String]) -> [String])
        -> [String]
    {
        var quoted = lines(of: old)
        // A quote ending in a newline quotes the lines before it.
        if quoted.count > 1, quoted.last?.isEmpty == true { quoted.removeLast() }
        let codeLines = lines(of: code)
        guard !quoted.isEmpty, quoted.count <= codeLines.count else { return [] }
        let wanted = reading(quoted)
        return (0...(codeLines.count - quoted.count)).compactMap { start in
            let window = Array(codeLines[start..<(start + quoted.count)])
            return reading(window) == wanted ? window.joined(separator: "\n") : nil
        }
    }

    /// `new`, written as indented as `old`, indented as `quoted` is: what `old` was found as.
    private static func reindented(_ new: String, from old: String, to quoted: String) -> String {
        let from = indentation(of: lines(of: old)), to = indentation(of: lines(of: quoted))
        guard from != to else { return new }
        return lines(of: new).map { line in
            guard !line.allSatisfy(\.isWhitespace) else { return line }
            let leading = line.prefix { $0 == " " || $0 == "\t" }.count
            return to + line.dropFirst(min(leading, from.count))
        }.joined(separator: "\n")
    }

    /// The indentation `lines` all have at least, blank ones aside: the least of them.
    private static func indentation(of lines: [String]) -> String {
        lines.filter { !$0.allSatisfy(\.isWhitespace) }.map { String($0.prefix { $0 == " " || $0 == "\t" }) }
            .min { $0.count < $1.count } ?? ""
    }

    /// `lines` without the indentation they all share, blank ones aside.
    private static func unindented(_ lines: [String]) -> [String] {
        let shared = indentation(of: lines).count
        return lines.map { $0.allSatisfy(\.isWhitespace) ? "" : String($0.dropFirst(shared)) }
    }

    private static func lines(of text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }
}
