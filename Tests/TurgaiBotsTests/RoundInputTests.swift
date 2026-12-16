import AnyLanguageModel
import Hail
import Testing
import TurgaiCalls

@testable import TurgaiBots

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// What a bot's agent is given for something said: its words alone when there's nothing else to
/// tell; with what was so when it was said, and what's attached, when there is.
struct RoundInputTests {
    private func input(_ message: Round.Message) -> GeneratedContent {
        guard case .round(_, let said) = Round(opening: .said(message), behalf: .person(UserAddress("ann"))).input
        else { return GeneratedContent("") }
        return said
    }

    @Test("something typed, with nothing else to tell, is given as its words")
    func typedIsItsWords() {
        let content = input(Round.Message(text: "  hello  ", at: Date(timeIntervalSince1970: 1)))
        guard case .string(let text) = content.kind else {
            Issue.record("It isn't its words alone: \(content.jsonString)")
            return
        }
        #expect(text == "hello")
    }

    @Test("something said in a call is given with that, and with what it points at")
    func saidWithItsFacts() throws {
        let content = input(
            Round.Message(
                text: "make it show Celsius",
                context: [
                    Round.Fact(kind: "call", description: "Spoken in a voice call."),
                    Round.Fact(kind: "object", description: "About the weather forecast.", reference: "weather_forecast"),
                ],
                at: Date(timeIntervalSince1970: 1)))
        let read = try JSONSerialization.jsonObject(with: Data(content.jsonString.utf8)) as? [String: Any]
        #expect(read?["text"] as? String == "make it show Celsius")
        let facts = read?["context"] as? [[String: Any]]
        #expect(facts?.map { $0["kind"] as? String } == ["call", "object"])
        #expect(facts?.first?["description"] as? String == "Spoken in a voice call.")
        // What points at nothing says nothing of where it points.
        #expect(facts?.first?["reference"] == nil)
        #expect(facts?.last?["reference"] as? String == "weather_forecast")
        // Nothing attached, nothing said of attachments.
        #expect(read?["attachments"] == nil)
    }

    @Test("what's attached is given by the id tools take")
    func attachmentsByTheirID() throws {
        let content = input(
            Round.Message(
                text: "",
                attachments: [Attachment(id: "a1", kind: .image, filename: "cat.png", mimeType: "image/png")],
                at: Date(timeIntervalSince1970: 1)))
        let read = try JSONSerialization.jsonObject(with: Data(content.jsonString.utf8)) as? [String: Any]
        let attached = read?["attachments"] as? [[String: Any]]
        #expect(attached?.first?["attachment_id"] as? String == "a1")
        #expect(attached?.first?["kind"] as? String == "image")
        #expect(attached?.first?["filename"] as? String == "cat.png")
        #expect(attached?.first?["mime_type"] as? String == "image/png")
        #expect(read?["context"] == nil)
    }

    @Test("a message given before one could tell reads as telling nothing")
    func olderMessagesRead() throws {
        let older = #"{"id":"00000000-0000-0000-0000-000000000001","text":"hi","attachments":[],"at":0}"#
        let message = try JSONDecoder().decode(Round.Message.self, from: Data(older.utf8))
        #expect(message.context.isEmpty)
    }
}
