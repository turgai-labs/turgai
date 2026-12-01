import Hail
import TurgaiConversations

#if canImport(FoundationEssentials)
    import FoundationEssentials
    import FoundationInternationalization
#else
    import Foundation
#endif

/// Human-readable rendering of Hail's context diagnostics for the /context
/// command. Identifiers and request IDs are omitted on purpose: they mean
/// nothing in a chat message.
enum ContextPresentation {
    static func text(for snapshot: AgentContextSnapshot) -> String {
        var lines: [String] = ["Context diagnostics", ""]
        lines.append("Status: \(snapshot.state.rawValue)")
        if let usage = snapshot.contextUsage, let limit = usage.limitTokens, limit > 0 {
            let percentage = Int((Double(usage.usedTokens) / Double(limit) * 100).rounded())
            lines.append(
                "Context window: \(counted(usage.usedTokens)) / \(counted(limit)) tokens"
                    + " (\(percentage)%, \(render(source: usage.source)))")
        } else if let usage = snapshot.contextUsage {
            // The provider doesn't say its window: only what it was sent is known.
            lines.append(
                "Context: \(counted(usage.usedTokens)) tokens; the provider doesn't say its window"
                    + " (\(render(source: usage.source)))")
        } else {
            lines.append("Context window: not reported")
        }
        lines.append("Turns in context: \(counted(snapshot.historyTurnCount))")
        lines.append("Compaction summary: \(snapshot.hasContextSummary ? "yes" : "no")")
        let usage = snapshot.usageSummary
        guard usage.requestCount > 0 else { return lines.joined(separator: "\n") }
        return (lines + [""] + usageLines(usage)).joined(separator: "\n")
    }

    /// What the model was asked and gave, counted: each count it reported.
    private static func usageLines(_ usage: AgentUsageSummary) -> [String] {
        let counts: [(String, Int?)] = [
            ("Input tokens", usage.inputTokens),
            ("Output tokens", usage.outputTokens),
            ("Reasoning tokens", usage.reasoningTokens),
            ("Cached tokens read", usage.cachedReadTokens),
            ("Total tokens", usage.totalTokens),
        ]
        let reported: [String] = counts.compactMap { (label: String, count: Int?) -> String? in
            count.map { (count: Int) -> String in "\(label): \(counted(count))" }
        }
        return ["Model usage", "Requests: \(counted(usage.requestCount))"] + reported
    }

    /// A count, written as people read it.
    private static func counted(_ count: Int) -> String {
        count.formatted(.number.locale(numberLocale))
    }

    private static func render(source: ModelMeasurementSource) -> String {
        switch source {
        case .reported: "reported by the model"
        case .estimated: "estimated"
        }
    }

    /// Token counts render identically regardless of the host's locale.
    private static let numberLocale = Locale(identifier: "en_US")
}
