import ComposableArchitecture
import Foundation
import Testing
import TurgaiDesign
import TurgaiModels

@testable import TurgaiClient

/// What a call is made of, with no store: what's said to the bot and when, what's spoken of a
/// reply, how a call stands, and what the key shows of it.
struct ChatCallTests {
    /// Cutting in, what's said goes to the bot at once, whatever it's doing.
    @Test
    func cuttingInWhatsSaidGoesAtOnce() {
        var turns = SpokenTurns(.interrupts)
        #expect(turns.heard("plan dinner") == "plan dinner")
        turns.startedSpeaking()
        #expect(turns.heard("and wine") == "and wine")
    }

    /// Talking together, what's said goes to the bot at once, into the answer it's giving, while its
    /// voice goes on.
    @Test
    func talkingTogetherWhatsSaidGoesAtOnce() {
        var turns = SpokenTurns(.joins)
        #expect(turns.heard("plan dinner") == "plan dinner")
        turns.startedSpeaking()
        #expect(turns.heard("and wine") == "and wine")
        #expect(turns.replyEnded() == nil)
        #expect(turns.stoppedSpeaking() == nil)
    }

    /// Waiting their turn, what's said while the bot answers or is being heard is held, and said as
    /// one once the reply has ended and been heard out: whichever of the two comes last.
    @Test
    func waitingWhatsSaidIsHeldUntilTheBotIsHeardOut() {
        var turns = SpokenTurns(.waits)
        // Nothing's going on: it's said at once.
        #expect(turns.heard("plan dinner") == "plan dinner")
        // The bot is answering, then speaking: what's said waits.
        #expect(turns.heard("and wine") == nil)
        turns.startedSpeaking()
        #expect(turns.heard("a red") == nil)
        // Its reply ended as text, but it's still being heard.
        #expect(turns.replyEnded() == nil)
        // Heard out: what waited is said, as one.
        #expect(turns.stoppedSpeaking() == "and wine a red")
        // That's a message of its own: the next waits for its reply in turn.
        #expect(turns.heard("thanks") == nil)
        #expect(turns.replyEnded() == "thanks")
    }

    /// A reply that's heard out before it ends as text, as a short one can be, still lets what
    /// waited go once it has ended.
    @Test
    func waitingAlsoEndsWhenTheReplyEndsLast() {
        var turns = SpokenTurns(.waits)
        _ = turns.heard("plan dinner")
        turns.startedSpeaking()
        #expect(turns.heard("and wine") == nil)
        #expect(turns.stoppedSpeaking() == nil)
        #expect(turns.replyEnded() == "and wine")
    }

    /// What's new in a reply that comes whole each time: more of the same is its end; one that
    /// doesn't go on from what was given is another, from its start.
    @Test
    func whatsNewInAReplyIsItsEndOrAllOfAnother() {
        var pieces = ReplyPieces()
        #expect(pieces.take("There's a") == .more("There's a"))
        #expect(pieces.take("There's a flight") == .more(" flight"))
        #expect(pieces.take("There's a flight") == .nothing)
        // Written over, as when more was said and the bot answers again.
        #expect(pieces.take("On Saturday") == .anew("On Saturday"))
        #expect(pieces.take("On Saturday there is.") == .more(" there is."))
    }

    /// The call, as the chat shows it, from its line and the bot's voice: the voice speaking over
    /// what's heard.
    @Test
    func theChatShowsTheCallFromItsParts() {
        #expect(ChatFeature.Call(line: .none, voice: .quiet) == .none)
        #expect(ChatFeature.Call(line: .starting, voice: .quiet) == .gettingReady)
        #expect(ChatFeature.Call(line: .open(hearing: "plan"), voice: .quiet) == .hearing("plan"))
        #expect(ChatFeature.Call(line: .open(hearing: "plan"), voice: .speaking) == .speaking)
        #expect(ChatFeature.Call(line: .ended, voice: .quiet) == .ended)
        #expect(ChatFeature.Call(line: .failed("No microphone."), voice: .quiet) == .failed(why: "No microphone."))
    }

    /// What the key shows of each, the agent at work while its reply is worked on.
    @Test
    func theKeyShowsEach() {
        func shows(_ call: ChatFeature.Call, working: ChatFeature.Turn? = nil) -> SpeakButton.Shows {
            SpeakButton.Shows(call: call, turn: working)
        }
        #expect(shows(.none) == .idle)
        #expect(shows(.gettingReady) == .thinking)
        #expect(shows(.hearing("plan")) == .listening)
        #expect(shows(.hearing(""), working: ChatFeature.Turn()) == .thinking)
        #expect(shows(.speaking) == .speaking)
        #expect(shows(.ended) == .completed)
        #expect(shows(.failed(why: "No microphone.")) == .error)
    }
}
