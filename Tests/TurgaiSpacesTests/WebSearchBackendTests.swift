import Foundation
import Testing

@testable import TurgaiPeople
@testable import TurgaiSpaces

struct WebSearchBackendTests {
    private let jsonResults = #"""
        {"results":[
            {"url":"https://a.example","title":"Result A","content":"Snippet A"},
            {"url":"https://b.example","title":"Result B","content":null},
            {"title":"No URL, dropped"}
        ]}
        """#

    @Test func searxngParsesJSONResults() throws {
        let results = try WebSearchBackend.searxng(baseURL: URL(string: "http://127.0.0.1:8080")!)
            .parseSearchResults(jsonResults)
        #expect(results.count == 2)
        #expect(results[0].title == "Result A")
        #expect(results[0].snippet == "Snippet A")
        #expect(results[1].snippet == "")
    }

    @Test func ollamaParsesJSONResults() throws {
        let results = try WebSearchBackend.ollama(baseURL: URL(string: "https://ollama.com")!, apiKey: "k")
            .parseSearchResults(jsonResults)
        #expect(results.count == 2)
        #expect(results[0].url.absoluteString == "https://a.example")
    }

    @Test func searxngBuildsJSONSearchRequest() throws {
        let effect = try WebSearchBackend.searxng(baseURL: URL(string: "http://127.0.0.1:8080")!)
            .searchEffect(for: "berlin weather")
        #expect(effect.host == "127.0.0.1")
        #expect(effect.request.method == "GET")
        #expect(effect.request.url.hasPrefix("http://127.0.0.1:8080/search?"))
        #expect(effect.request.url.contains("format=json"))
        #expect(effect.request.url.contains("q=berlin%20weather"))
        #expect(effect.request.headers["Accept"] == "application/json")
    }

    @Test func searxngKeepsAPathPrefix() throws {
        let effect = try WebSearchBackend.searxng(baseURL: URL(string: "https://search.example.com/internal")!)
            .searchEffect(for: "q")
        #expect(effect.request.url.hasPrefix("https://search.example.com/internal/search?"))
    }

    @Test func ollamaBuildsAuthenticatedPost() throws {
        let effect = try WebSearchBackend.ollama(
            baseURL: URL(string: "https://ollama.com")!, apiKey: "secret"
        ).searchEffect(for: "berlin")
        #expect(effect.host == "ollama.com")
        #expect(effect.request.method == "POST")
        #expect(effect.request.url == "https://ollama.com/api/web_search")
        #expect(effect.request.headers["Authorization"] == "Bearer secret")
        let body = String(decoding: effect.request.body ?? Data(), as: UTF8.self)
        #expect(body.contains("berlin"))
    }

    /// Ollama's API reads a page: asked with the page's URL and its key, it answers the title and
    /// what the page says.
    @Test func ollamaReadsAPageThroughItsAPI() throws {
        let ollama = WebSearchBackend.ollama(baseURL: URL(string: "https://ollama.com")!, apiKey: "secret")
        let page = URL(string: "https://news.example/story")!
        let effect = try ollama.readEffect(for: page)
        #expect(effect.host == "ollama.com" && effect.request.method == "POST")
        #expect(effect.request.url == "https://ollama.com/api/web_fetch")
        #expect(effect.request.headers["Authorization"] == "Bearer secret")
        #expect(String(decoding: effect.request.body ?? Data(), as: UTF8.self).contains("news.example"))
        let read = try ollama.parsePage(#"{"title":"Story","content":"What happened.","links":[]}"#, at: page)
        #expect(read == WebPage(url: page, title: "Story", text: "What happened."))
        #expect(throws: SearchError.invalidResponse) { try ollama.parsePage("not json", at: page) }
    }

    /// SearXNG only finds pages: reading one is fetching it, and taking its text from its HTML.
    @Test func searxngReadsAPageItself() throws {
        let searxng = WebSearchBackend.searxng(baseURL: URL(string: "http://127.0.0.1:8080")!)
        let page = URL(string: "https://news.example/story")!
        let effect = try searxng.readEffect(for: page)
        #expect(effect.host == "news.example" && effect.request.method == "GET")
        #expect(effect.request.url == "https://news.example/story")
        let read = try searxng.parsePage(
            "<html><head><title>Story</title></head><body><p>What happened.</p></body></html>", at: page)
        #expect(read.title == "Story" && read.text.contains("What happened."))
    }

    /// Reading a page is asked for as a request sent to where the page is, whoever fetches it: so
    /// what a space says of that site is what's said of reading it.
    @Test func readingAPageIsAskedForWhereThePageIs() throws {
        let ollama = WebSearchBackend.ollama(baseURL: URL(string: "https://ollama.com")!, apiKey: "secret")
        let effect = try WebReadEffect(url: "https://news.example/story", backend: ollama)
        #expect(effect.place.scope == ["news.example", "story"] && effect.place.lasting == 1)
        #expect(throws: (any Error).self) { try WebReadEffect(url: "file:///etc/passwd", backend: ollama) }
        #expect(try SearchWebEffect(query: "berlin", backend: ollama).command == SearchWebEffect.asked)
    }

    @Test func jsonBackendsRejectInvalidJSON() {
        #expect(throws: SearchError.invalidResponse) {
            try WebSearchBackend.searxng(baseURL: URL(string: "http://127.0.0.1:8080")!)
                .parseSearchResults("not json")
        }
    }


}
