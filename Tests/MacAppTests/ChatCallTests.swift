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

    /// How a call stands, from its blocks: the line first, then the bot's voice, then its answering.
    @Test
    func aCallStandsAsItsPartsSay() {
        #expect(CallState(line: .none, voice: .quiet, reply: .running) == .idle)
        #expect(CallState(line: .starting, voice: .quiet, reply: .none) == .connecting)
        #expect(CallState(line: .open(hearing: "plan"), voice: .quiet, reply: .none) == .listening)
        #expect(CallState(line: .open(hearing: ""), voice: .quiet, reply: .running) == .thinking)
        #expect(CallState(line: .open(hearing: ""), voice: .speaking, reply: .running) == .speaking)
        #expect(CallState(line: .open(hearing: ""), voice: .speaking, reply: .none) == .speaking)
        #expect(CallState(line: .ended, voice: .quiet, reply: .none) == .ended)
        #expect(CallState(line: .failed("No microphone."), voice: .quiet, reply: .none) == .failed("No microphone."))
    }

    /// What the key shows of each.
    @Test
    func theKeyShowsEach() {
        #expect(ConversationKey.Shows(.idle) == .idle)
        #expect(ConversationKey.Shows(.connecting) == .thinking)
        #expect(ConversationKey.Shows(.listening) == .listening)
        #expect(ConversationKey.Shows(.thinking) == .thinking)
        #expect(ConversationKey.Shows(.speaking) == .speaking)
        #expect(ConversationKey.Shows(.ended) == .completed)
        #expect(ConversationKey.Shows(.failed("No microphone.")) == .error)
    }
}
