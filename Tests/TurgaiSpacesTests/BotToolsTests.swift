import Hail
import Testing
import TurgaiTelegram

@testable import TurgaiSpaces

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// The tools a bot is given: what each asks of the world, and what it gives back.
struct BotToolsTests {
    @Test
    func weatherCarriesGeocodingAndHorizon() throws {
        let effect = try Weather.effect("London", nil, nil, .hourly)

        #expect(effect.geocoding.query == "London")
        #expect(effect.geocoding.network.host == "geocoding-api.open-meteo.com")
        #expect(effect.geocoding.network.operation == "geocode")
        #expect(effect.horizon == .hourly)
    }

    @Test
    func weatherCarriesAdministrativeRegion() throws {
        let effect = try Weather.effect("Haar", "Landkreis München", "Germany", .hourly)

        #expect(effect.geocoding.query == "Haar")
        #expect(effect.geocoding.region == "Landkreis München")
        #expect(effect.geocoding.country == "Germany")
    }

    @Test
    func searchAndHttpUseTheNetworkEffectAndValidateTargets() throws {
        let searchEffect = try Search().web(WebSearch(query: "weather in Munich"))
        #expect(searchEffect.request.host == "html.duckduckgo.com")
        #expect(searchEffect.request.operation == "search")

        let sendEffect = try Http().send(HttpRequest(method: .get, url: "https://example.com", headers: nil, body: nil))
        #expect(sendEffect.request.host == "example.com")
        #expect(sendEffect.request.operation == "http_get")
        #expect(sendEffect.request.request.method == "GET")

        #expect(throws: HttpEffect.Error.unsupportedURLScheme) {
            try Http().send(HttpRequest(method: .get, url: "file:///tmp/secrets", headers: nil, body: nil))
        }
        // Credentials are never a request's own.
        #expect(throws: HttpEffect.Error.headerNotAllowed("Authorization")) {
            try Http().send(
                HttpRequest(
                    method: .get, url: "https://example.com",
                    headers: [HttpHeader(name: "Authorization", value: "Bearer x")], body: nil))
        }
    }

    @Test
    func aPageIsGivenAsItsBoundedReadableText() {
        let overflowing = String(repeating: "word ", count: 1_000)
        let page = HttpResponse(
            status: 200, headers: [HttpHeader(name: "Content-Type", value: "text/html; charset=utf-8")],
            body: Data("<p>\(overflowing)</p>".utf8), url: URL(string: "https://example.com/article")!)
        guard case .text(let text) = Http().render(page) else {
            Issue.record("a page wasn't given as text")
            return
        }
        #expect(text.hasPrefix("Page: https://example.com/article\n\n"))
        #expect(text.count <= 4_000 + "Page: https://example.com/article\n\n".count)
    }

    @Test
    func aPageIsGivenWithItsTitle() {
        let page = HttpResponse(
            status: 200, headers: [HttpHeader(name: "Content-Type", value: "text/html")],
            body: Data(
                "<!doctype html><html><head><title>Example &amp; Domain</title><style>p{margin:0}</style></head><body><p>This domain is for use in documentation examples.</p></body></html>"
                    .utf8),
            url: URL(string: "https://example.com")!)
        guard case .text(let text) = Http().render(page) else {
            Issue.record("a page wasn't given as text")
            return
        }
        #expect(
            text
                == "Page: Example & Domain\nURL: https://example.com\n\nThis domain is for use in documentation examples."
        )
    }

    @Test
    func jsonIsGivenAsItsBoundedText() {
        func response(_ body: String) -> HttpResponse {
            HttpResponse(
                status: 200, headers: [HttpHeader(name: "Content-Type", value: "application/json")],
                body: Data(body.utf8), url: URL(string: "https://httpbin.org/headers")!)
        }
        let json = #"{"headers": {"X-Turgai-Check": "blue-kettle"}}"#
        guard case .text(let text) = Http().render(response(json)) else {
            Issue.record("JSON wasn't given as text")
            return
        }
        #expect(text == "application/json from https://httpbin.org/headers\n\n\(json)")
        let overflowing = "[" + Array(repeating: #""cup""#, count: 2_000).joined(separator: ",") + "]"
        guard case .text(let bounded) = Http().render(response(overflowing)) else {
            Issue.record("JSON wasn't given as text")
            return
        }
        #expect(bounded.count <= 4_000 + "application/json from https://httpbin.org/headers\n\n".count)
    }

    @Test
    func whatAnHttpResponseIsComesFromItsHeaderThenItsURL() {
        let imageURL = URL(string: "https://api.telegram.org/file/bot-redacted/photos/file_0.jpg")!
        func response(_ contentType: String) -> HttpResponse {
            HttpResponse(
                status: 200, headers: [HttpHeader(name: "content-type", value: contentType)], body: Data([1]),
                url: imageURL)
        }
        #expect(Http.contentType(of: response("application/octet-stream")) == "image/jpeg")
        #expect(Http.contentType(of: response("text/plain")) == "text/plain")
    }

    @Test
    func anAttachmentIsGotThroughTheBotTheChatIsWith() async throws {
        let tool = Telegram.Fetch_attachmentTool(
            owner: Telegram(fetch: { attachment in
                #expect(attachment.rawValue == "telegram-file-id")
                return ToolData(body: Data([1, 2, 3]), contentType: "image/jpeg")
            }))

        let output = try await tool.runOutput(
            input: TelegramAttachment(attachmentID: "telegram-file-id"), authority: FullAuthority())

        guard case .data(let data) = output.result else {
            Issue.record("Expected binary tool data")
            return
        }
        #expect(data.body == Data([1, 2, 3]))
        #expect(data.contentType == "image/jpeg")
        #expect(data.source == nil)
    }
}
