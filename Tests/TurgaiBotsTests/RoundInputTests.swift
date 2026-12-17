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

/// What a bot's agent is given for something said: its words, after what's said about it, when
/// there's something to tell: who said it, what was so when it was said, and what's attached.
struct RoundInputTests {
    /// What's said about `message`, as the agent reads it in front of the message: none when
    /// there's nothing to tell.
    private func about(_ message: Round.Message) throws -> [String: Any]? {
        let input = try Round(opening: .said(message), behalf: .person(UserAddress("ann"))).input
        guard let about = input.header.about else { return nil }
        return try JSONSerialization.jsonObject(with: Data(about.jsonString.utf8)) as? [String: Any]
    }

    @Test("something typed, with nothing else to tell, is given as its words alone")
    func typedIsItsWords() throws {
        #expect(try about(Round.Message(text: "  hello  ", at: Date(timeIntervalSince1970: 1))) == nil)
    }

    @Test("something said is given with who said it, typed or spoken alike")
    func saidWithWhoSaidIt() throws {
        let typed = try about(Round.Message(text: "hello", at: Date(timeIntervalSince1970: 1), from: "Ann"))
        #expect(typed?["from"] as? String == "Ann")
        #expect(typed?["context"] == nil)
        // What's spoken as it comes is said to be from them the same way, and spoken.
        let spoken = try #require(About(from: "Ann", kind: .spoken))
        let read = try JSONSerialization.jsonObject(with: Data(spoken.generatedContent.jsonString.utf8)) as? [String: Any]
        #expect(read?["from"] as? String == "Ann")
        #expect((read?["context"] as? [[String: Any]])?.first?["kind"] as? String == "call")
    }

    @Test("something said in a call is given with that, and with what it points at")
    func saidWithItsFacts() throws {
        let read = try about(
            Round.Message(
                text: "make it show Celsius",
                context: [
                    Round.Fact(kind: "call", description: "Spoken in a voice call."),
                    Round.Fact(kind: "object", description: "About the weather forecast.", reference: "weather_forecast"),
                ],
                at: Date(timeIntervalSince1970: 1)))
        let facts = read?["context"] as? [[String: Any]]
        #expect(facts?.map { $0["kind"] as? String } == ["call", "object"])
        #expect(facts?.first?["description"] as? String == "Spoken in a voice call.")
        // What points at nothing says nothing of where it points.
        #expect(facts?.first?["reference"] == nil)
        #expect(facts?.last?["reference"] as? String == "weather_forecast")
        // Nothing attached, nothing said of attachments; no one named, no one said.
        #expect(read?["attachments"] == nil)
        #expect(read?["from"] == nil)
    }

    @Test("what's attached is given by the id tools take, also with no words")
    func attachmentsByTheirID() throws {
        let attached = Attachment(id: "a1", kind: .image, filename: "cat.png", mimeType: "image/png")
        let said = try #require(About(Round.Message(text: "", attachments: [attached], at: Date(timeIntervalSince1970: 1))))
        let read = try JSONSerialization.jsonObject(with: Data(said.generatedContent.jsonString.utf8)) as? [String: Any]
        let given = read?["attachments"] as? [[String: Any]]
        #expect(given?.first?["attachment_id"] as? String == "a1")
        #expect(given?.first?["kind"] as? String == "image")
        #expect(given?.first?["filename"] as? String == "cat.png")
        #expect(given?.first?["mime_type"] as? String == "image/png")
        #expect(read?["context"] == nil)
        // Said with no words, it's given all the same; with no words and nothing about it, it isn't.
        _ = try Round(opening: .said(Round.Message(text: "", attachments: [attached], at: Date())), behalf: .person(UserAddress("ann"))).input
        #expect(throws: EmptyText.self) {
            try Round(opening: .said(Round.Message(text: " ", at: Date())), behalf: .person(UserAddress("ann"))).input
        }
    }

    @Test("a message given before one could tell reads as telling nothing")
    func olderMessagesRead() throws {
        let older = #"{"id":"00000000-0000-0000-0000-000000000001","text":"hi","attachments":[],"at":0}"#
        let message = try JSONDecoder().decode(Round.Message.self, from: Data(older.utf8))
        #expect(message.context.isEmpty)
    }
}
