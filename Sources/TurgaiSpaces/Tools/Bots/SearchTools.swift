import AnyLanguageModel
import DiscoverableActors
import Hail
import TurgaiEssentials

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

private let maximumSearchResponseBytes = 512 * 1024

/// One result a search found: its title, its URL, and a snippet of what's there.
@Describable
public struct WebSearchResult: Sendable, Hashable, Codable {
    /// Its title.
    public let title: String
    /// Where it is.
    public let url: URL
    /// A snippet of what's there.
    public let snippet: String

    public init(title: String, url: URL, snippet: String) {
        self.title = title
        self.url = url
        self.snippet = snippet
    }
}

/// A page of the web, read for someone: where it is, its title, and what it says.
@Describable
public struct WebPage: Sendable, Hashable, Codable {
    /// Where it is.
    public let url: URL
    /// Its title, when it has one.
    public let title: String
    /// What it says, as text.
    public let text: String

    public init(url: URL, title: String, text: String) {
        self.url = url
        self.title = title
        self.text = text
    }
}

/// What searches the web for ``Search``, and reads its pages: an engine of one's own, or a
/// search API. The choice is the node's, from Turgai's configuration: with none, a node has no
/// search.
public enum WebSearchBackend: Sendable, Hashable {
    /// A self-hosted SearXNG metasearch instance, queried through its JSON API. It finds pages;
    /// reading one is fetching it.
    case searxng(baseURL: URL)
    /// Ollama's hosted web search API, which both searches and reads a page.
    case ollama(baseURL: URL, apiKey: String)

    private static let userAgent = "Turgai/1.0 (+https://github.com/akbashev/turgai)"

    func searchEffect(for query: String) throws -> NetworkEffect {
        switch self {
        case .searxng(let baseURL):
            var components = try Self.components(appendingPath: "search", to: baseURL)
            components.queryItems = [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "format", value: "json"),
            ]
            guard let url = components.url else { throw SearchError.invalidURL }
            return NetworkEffect(
                host: components.host ?? "searxng", operation: "search",
                request: NetworkRequest(
                    url: url.absoluteString, headers: ["User-Agent": Self.userAgent, "Accept": "application/json"],
                    maximumResponseBytes: maximumSearchResponseBytes))
        case .ollama(let baseURL, let apiKey):
            return try Self.asking(baseURL, "api/web_search", ["query": query], key: apiKey, operation: "search")
        }
    }

    /// The request that reads the page at `url`: asked of the API, when it reads pages, or else
    /// made of the page itself.
    func readEffect(for url: URL) throws -> NetworkEffect {
        switch self {
        case .searxng:
            NetworkEffect(
                host: url.host ?? "", operation: "read",
                request: NetworkRequest(
                    url: url.absoluteString, headers: ["User-Agent": Self.userAgent, "Accept": "text/html,*/*"],
                    maximumResponseBytes: maximumSearchResponseBytes))
        case .ollama(let baseURL, let apiKey):
            try Self.asking(baseURL, "api/web_fetch", ["url": url.absoluteString], key: apiKey, operation: "read")
        }
    }

    /// A request to Ollama's API at `path`, with `body` as JSON and its key.
    private static func asking(
        _ baseURL: URL, _ path: String, _ body: [String: String], key: String, operation: String
    ) throws -> NetworkEffect {
        let components = try Self.components(appendingPath: path, to: baseURL)
        guard let url = components.url else { throw SearchError.invalidURL }
        return NetworkEffect(
            host: components.host ?? "ollama", operation: operation,
            request: NetworkRequest(
                url: url.absoluteString, method: "POST",
                headers: [
                    "User-Agent": Self.userAgent, "Authorization": "Bearer \(key)",
                    "Content-Type": "application/json", "Accept": "application/json",
                ],
                body: try JSONEncoder().encode(body), maximumResponseBytes: maximumSearchResponseBytes))
    }

    func parseSearchResults(_ body: String) throws -> [WebSearchResult] {
        try parseJSONResults(body)
    }

    /// The page at `url`, from what reading it answered: as the API writes a page, or as HTML.
    func parsePage(_ body: String, at url: URL) throws -> WebPage {
        switch self {
        case .searxng:
            return WebPage(url: url, title: SearchHTML.title(body) ?? "", text: SearchHTML.text(body))
        case .ollama:
            struct Read: Decodable {
                let title: String?
                let content: String?
            }
            guard let data = body.data(using: .utf8), let read = try? JSONDecoder().decode(Read.self, from: data)
            else { throw SearchError.invalidResponse }
            return WebPage(url: url, title: read.title ?? "", text: read.content ?? "")
        }
    }

    private static func components(
        appendingPath path: String,
        to baseURL: URL
    ) throws -> URLComponents {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw SearchError.invalidURL
        }
        let basePath = components.path.trimmed(while: { $0 == "/" })
        components.path =
            "/"
            + ([basePath] + path.split(separator: "/").map(String.init))
            .filter { !$0.isEmpty }
            .joined(separator: "/")
        return components
    }

    // MARK: - JSON backends (SearXNG, Ollama)

    private struct JSONResultEnvelope: Decodable {
        struct Entry: Decodable {
            let title: String?
            let url: String?
            let content: String?
        }

        let results: [Entry]
    }

    private func parseJSONResults(_ body: String) throws -> [WebSearchResult] {
        guard let data = body.data(using: .utf8) else {
            throw SearchError.invalidUTF8
        }
        let envelope: JSONResultEnvelope
        do {
            envelope = try JSONDecoder().decode(JSONResultEnvelope.self, from: data)
        } catch {
            throw SearchError.invalidResponse
        }
        return envelope.results.compactMap { entry in
            guard let url = entry.url.flatMap(URL.init(string:)) else { return nil }
            return WebSearchResult(
                title: entry.title ?? "",
                url: url,
                snippet: entry.content ?? ""
            )
        }
    }
}

/// Small HTML reader shared by search-result parsing and page extraction.
/// It keeps semantic article text while discarding common site chrome.
enum SearchHTML {
    private enum Child {
        case text(String)
        case element(Element)
    }

    private final class Element {
        let name: String
        let attributes: [String: String]
        var children: [Child] = []

        init(name: String, attributes: [String: String] = [:]) {
            self.name = name
            self.attributes = attributes
        }
    }

    private struct Candidate {
        let score: Int
        let text: String
    }

    private static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param",
        "source", "track", "wbr",
    ]

    private static let ignoredElements: Set<String> = [
        "aside", "button", "canvas", "dialog", "footer", "form", "head", "iframe", "menu", "nav",
        "noscript", "script", "select", "style", "svg", "template", "textarea", "video", "audio",
    ]

    private static let blockElements: Set<String> = [
        "address", "article", "blockquote", "br", "dd", "div", "dl", "dt", "figcaption", "h1", "h2",
        "h3", "h4", "h5", "h6", "li", "main", "ol", "p", "pre", "section", "table", "td", "th",
        "tr", "ul",
    ]

    private static let boilerplateClasses: Set<String> = [
        "breadcrumb", "comment", "consent", "cookie", "menu", "navigation", "pagination", "promo",
        "related", "share", "social", "subscribe", "toolbar",
    ]

    /// Each match of `expression` in `text`: the whole match, then each group that took part in it.
    static func captures<Output>(in text: String, matching expression: Regex<Output>) -> [[String]] {
        text.matches(of: Regex<AnyRegexOutput>(expression)).map { match in
            match.output.compactMap { $0.substring.map(String.init) }
        }
    }

    /// A page's title, as its `<title>` says it, when it says one.
    static func title(_ html: String) -> String? {
        guard let match = html.firstMatch(of: #/(?is)<title\b[^>]*>(.*?)</title>/#) else { return nil }
        let title = normalizedText(decodeEntities(String(match.output.1))).replacing("\n", with: " ")
        return title.isEmpty ? nil : title
    }

    static func text(_ html: String) -> String {
        let root = Element(name: "#document")
        var stack = [root]
        var cursor = html.startIndex

        while cursor < html.endIndex {
            guard let open = html[cursor...].firstIndex(of: "<") else {
                stack[stack.count - 1].children.append(.text(String(html[cursor...])))
                break
            }
            if cursor < open {
                stack[stack.count - 1].children.append(.text(String(html[cursor..<open])))
            }

            if html[open...].hasPrefix("<!--"),
                let end = html[open...].firstRange(of: "-->")?.upperBound
            {
                cursor = end
                continue
            }
            guard let tagEnd = tagEnd(in: html, from: open) else {
                stack[stack.count - 1].children.append(.text(String(html[open...])))
                break
            }
            let next = html.index(after: tagEnd)
            let rawTag = String(html[html.index(after: open)..<tagEnd])
            cursor = next

            guard let tag = parseTag(rawTag) else { continue }
            if tag.closing {
                if let index = stack.lastIndex(where: { $0.name == tag.name }), index > 0 {
                    stack.removeSubrange(index..<stack.endIndex)
                }
                continue
            }

            if tag.name == "li" && stack.last?.name == "li"
                || tag.name == "p" && stack.last?.name == "p"
                || tag.name == "option" && stack.last?.name == "option"
            {
                stack.removeLast()
            }
            let element = Element(name: tag.name, attributes: tag.attributes)
            stack[stack.count - 1].children.append(.element(element))
            if !tag.selfClosing && !voidElements.contains(tag.name) {
                stack.append(element)
            }
        }

        var candidates: [Candidate] = []
        let fallback = renderedText(root, candidates: &candidates)
        return candidates.max(by: { $0.score < $1.score })?.text ?? fallback
    }

    private static func tagEnd(in html: String, from open: String.Index) -> String.Index? {
        var quote: Character?
        var cursor = html.index(after: open)
        while cursor < html.endIndex {
            let character = html[cursor]
            if let activeQuote = quote {
                if character == activeQuote { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == ">" {
                return cursor
            }
            cursor = html.index(after: cursor)
        }
        return nil
    }

    private static func parseTag(_ source: String) -> (
        name: String, attributes: [String: String], closing: Bool, selfClosing: Bool
    )? {
        var value = source.trimmed()
        guard !value.isEmpty, !value.hasPrefix("!") && !value.hasPrefix("?") else { return nil }
        let closing = value.hasPrefix("/")
        if closing { value.removeFirst() }
        let nameEnd = value.firstIndex(where: { $0.isWhitespace || $0 == "/" }) ?? value.endIndex
        let name = String(value[..<nameEnd]).lowercased()
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == ":" }) else {
            return nil
        }

        let remainder = String(value[nameEnd...])
        let selfClosing = remainder.trimmed().hasSuffix("/")
        var attributes: [String: String] = [:]
        guard !closing else {
            return (name, attributes, closing, selfClosing)
        }
        let attribute = #/(?is)([a-z_:][a-z0-9_:.-]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/#
        for match in remainder.matches(of: attribute) {
            let (_, key, doubleQuoted, singleQuoted, bare) = match.output
            attributes[key.lowercased()] = (doubleQuoted ?? singleQuoted ?? bare).map(String.init) ?? ""
        }
        return (name, attributes, closing, selfClosing)
    }

    private static func renderedText(_ element: Element, candidates: inout [Candidate]) -> String {
        guard element.name == "#document" || isVisible(element) else { return "" }
        var pieces: [String] = []
        for child in element.children {
            switch child {
            case .text(let text):
                pieces.append(decodeEntities(text))
            case .element(let nested):
                let value = renderedText(nested, candidates: &candidates)
                guard !value.isEmpty else { continue }
                if blockElements.contains(nested.name) {
                    pieces.append("\n\(value)\n")
                } else {
                    pieces.append(value)
                }
            }
        }
        let value = normalizedText(pieces.joined())
        if !value.isEmpty, let priority = contentPriority(of: element) {
            let paragraphCount = value.split(separator: "\n").count
            candidates.append(
                Candidate(
                    score: priority * 1_000_000 + min(value.count, 100_000) + min(paragraphCount, 100) * 500,
                    text: value
                )
            )
        }
        return value
    }

    private static func isVisible(_ element: Element) -> Bool {
        guard !ignoredElements.contains(element.name), element.attributes["hidden"] == nil,
            element.attributes["aria-hidden"]?.lowercased() != "true"
        else { return false }
        let style = (element.attributes["style"] ?? "").lowercased()
            .filter { !$0.isWhitespace }
        guard !style.contains("display:none"), !style.contains("visibility:hidden") else { return false }

        let classes = [element.attributes["class"] ?? "", element.attributes["id"] ?? ""]
            .joined(separator: " ")
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
        return !classes.contains(where: { boilerplateClasses.contains($0) || $0.hasPrefix("advert") })
    }

    private static func contentPriority(of element: Element) -> Int? {
        let itemProperties = (element.attributes["itemprop"] ?? "").lowercased()
            .split(whereSeparator: { $0.isWhitespace })
        if itemProperties.contains("articlebody") { return 7 }

        let identifiers = "\(element.attributes["class"] ?? "") \(element.attributes["id"] ?? "")"
            .lowercased()
            .replacing("_", with: "-")
        if [
            "article-body", "article-content", "post-content", "story-body", "story-content", "entry-content",
            "content-body",
        ]
        .contains(where: { identifiers.contains($0) }) {
            return 6
        }
        if element.name == "article" { return 5 }
        if element.name == "main" || element.attributes["role"]?.lowercased() == "main" { return 4 }
        return nil
    }

    private static func normalizedText(_ value: String) -> String {
        value
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in line.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    static func decodeEntities(_ value: String) -> String {
        let decoded =
            value
            .replacing("&quot;", with: "\"")
            .replacing("&#39;", with: "'")
            .replacing("&#x27;", with: "'")
            .replacing("&lt;", with: "<")
            .replacing("&gt;", with: ">")
            .replacing("&nbsp;", with: " ")
            .replacing("&rsquo;", with: "’")
            .replacing("&lsquo;", with: "‘")
            .replacing("&rdquo;", with: "”")
            .replacing("&ldquo;", with: "“")
            .replacing("&mdash;", with: "—")
            .replacing("&ndash;", with: "–")
            .replacing("&hellip;", with: "…")
            .replacing("&amp;", with: "&")

        // A numeric entity is the character it names; one naming none stays as it's written.
        return decoded.replacing(#/&#(?:x([0-9a-fA-F]+)|([0-9]+));/#) { match in
            let (entity, hex, decimal) = match.output
            let value = hex.flatMap { UInt32($0, radix: 16) } ?? decimal.flatMap { UInt32($0) }
            return value.flatMap(Unicode.Scalar.init).map { String($0) } ?? String(entity)
        }
    }
}

/// Why searching, or reading a page, failed.
public enum SearchError: Swift.Error, Equatable, Sendable {
    case invalidURL
    case invalidResponse
    case httpStatus(Int)
    case invalidUTF8
    /// The node has no search configured.
    case notConfigured
}

/// One web search, asked for as itself: searching, wherever its backend is. What came back is read
/// as the backend writes its results.
public struct SearchWebEffect: CompositeScopedEffect, PlacedEffect, Sendable {
    /// What it's asked for by: searching the web.
    public static let asked = CommandName(tool: "search", command: "web")

    public let name = Self.asked.tool
    public let does = Self.asked.command
    public let query: String
    public let backend: WebSearchBackend
    public let request: NetworkEffect

    public init(query written: String, backend: WebSearchBackend) throws {
        let query = written.trimmed()
        guard !query.isEmpty else { throw ToolError.invalidArgument("query", value: written) }
        guard query.count <= 512 else { throw ToolError.invalidArgument("query", value: "query is too long") }
        self.query = query
        self.backend = backend
        self.request = try backend.searchEffect(for: query)
    }

    /// Nowhere in particular: what's searched is the web, wherever its backend is.
    public var place: EffectPlace { EffectPlace(words: "search the web for \(query)") }

    public var childEffects: [any ScopedEffect] { [request] }

    public static func run(in token: borrowing EffectToken<SearchWebEffect>) async throws -> WebSearchFound {
        let configuration = token.withConfiguration { $0 }
        let text = try await Self.answer(to: configuration.request, in: token)
        return WebSearchFound(query: configuration.query, results: try configuration.backend.parseSearchResults(text))
    }

    /// What `request` answered, as text: refused for an answer that isn't a success, or is empty.
    static func answer<Effect: ScopedEffect>(to request: NetworkEffect, in token: borrowing EffectToken<Effect>) async throws -> String {
        let response = try await token.withChild(request) { networkToken in
            try await NetworkEffect.run(in: networkToken)
        }
        guard (200..<300).contains(response.statusCode) else { throw SearchError.httpStatus(response.statusCode) }
        let text = String(decoding: response.body, as: UTF8.self)
        guard !text.isEmpty else { throw SearchError.invalidUTF8 }
        return text
    }
}

/// One page of the web read: it's asked for as a request to where the page is, whoever fetches it,
/// so what a space says of that place is what's said of reading it.
public struct WebReadEffect: CompositeScopedEffect, PlacedEffect, Sendable {
    public let name = "search"
    public let does = "read"
    public let url: URL
    public let backend: WebSearchBackend
    public let request: NetworkEffect

    public init(url written: String, backend: WebSearchBackend) throws {
        guard let url = URL(string: written.trimmed()), let scheme = url.scheme?.lowercased(),
            ["http", "https"].contains(scheme), url.host != nil
        else { throw ToolError.invalidArgument("url", value: written) }
        self.url = url
        self.backend = backend
        self.request = try backend.readEffect(for: url)
    }

    /// Where the page is: its host, with leave for good being for the host.
    public var place: EffectPlace { NetworkRequest(url: url.absoluteString).place }

    public var childEffects: [any ScopedEffect] { [request] }

    public static func run(in token: borrowing EffectToken<WebReadEffect>) async throws -> WebPage {
        let configuration = token.withConfiguration { $0 }
        let text = try await SearchWebEffect.answer(to: configuration.request, in: token)
        return try configuration.backend.parsePage(text, at: configuration.url)
    }
}

/// What a web search found, for what.
@Describable
public struct WebSearchFound: Sendable, Codable {
    /// What it searched for.
    public let query: String
    /// What it found, best first.
    public let results: [WebSearchResult]
}

extension SearchError: CustomStringConvertible {
    /// Why it failed, as whoever searched reads it.
    public var description: String {
        switch self {
        case .invalidURL: "The search couldn't be asked for: its address isn't one."
        case .invalidResponse: "The search engine answered with something that isn't what was asked for."
        case .httpStatus(let status): "The search engine answered with HTTP \(status)."
        case .invalidUTF8: "The search engine's answer is empty or isn't text."
        case .notConfigured: "This Turgai has no web search set up."
        }
    }

}
