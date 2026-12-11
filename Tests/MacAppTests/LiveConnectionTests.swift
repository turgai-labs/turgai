import Foundation
import Testing
import TurgaiModels

@testable import TurgaiClient

/// The app's connection as a value: what's done as its socket opens, closes and is heard from,
/// and as what's asked of it waits, is answered, or isn't.
struct LiveConnectionTests {
    private let spaces = LiveTopic.spaces
    private let tasks = LiveTopic.tasks(space: SpaceID(rawValue: "family"))

    /// Refs made in order, as the connection asks for them.
    private final class Refs {
        private var made = 0
        func next() -> LiveRequestID {
            made += 1
            return LiveRequestID(rawValue: UUID(made + 100))
        }
    }

    private func reply(_ ref: LiveRequestID, _ reply: LiveResponse) -> Heard {
        .event(LiveEvent(payload: .response(to: ref, reply)))
    }

    private let first = LiveConnection.SocketID(rawValue: 1)
    private let second = LiveConnection.SocketID(rawValue: 2)

    @Test("what's asked before the socket opens waits, and is written once, in order, as it opens")
    func askedBeforeItOpensIsWrittenAsItOpens() {
        var connection = LiveConnection()
        let refs = Refs()
        let join = LiveRequestID(rawValue: UUID(1))
        let message = LiveCommand.message(
            SendMessageRequest(id: MessageID(rawValue: UUID(2)), text: "hi"), in: ConversationID(rawValue: "c"))

        #expect(
            connection.reduce(.requested(join, .join(spaces)), newRef: refs.next)
                == [.timeout(join, after: LiveConnection.responseTimeout)])
        #expect(connection.reduce(.sent(message), newRef: refs.next).isEmpty)
        #expect(connection.reduce(.signedIn, newRef: refs.next) == [.status(.connecting), .open(first)])
        #expect(
            connection.reduce(.opened(first), newRef: refs.next)
                == [.write(.request(id: join, .join(spaces)), on: first), .write(message, on: first), .status(.open)])
        #expect(connection.waiting.isEmpty)

        let now = LiveEvent(payload: .spaces([]))
        #expect(
            connection.reduce(.heard(reply(join, .joined(now)), on: first), newRef: refs.next)
                == [.respond(join, .success(.joined(now)))])
        #expect(connection.joined == [spaces: 1])
    }

    @Test("a socket that closes fails what's waited for and opens again after a pause, joining each topic again as often as it's joined; what a join again says is told, not answered")
    func aClosedSocketRejoins() {
        var connection = LiveConnection()
        let refs = Refs()
        let one = LiveRequestID(rawValue: UUID(1)), two = LiveRequestID(rawValue: UUID(2)), three = LiveRequestID(rawValue: UUID(3))
        _ = connection.reduce(.signedIn, newRef: refs.next)
        _ = connection.reduce(.opened(first), newRef: refs.next)
        for (ref, topic) in [(one, spaces), (two, tasks), (three, tasks)] {
            _ = connection.reduce(.requested(ref, .join(topic)), newRef: refs.next)
            _ = connection.reduce(.heard(reply(ref, .ok), on: first), newRef: refs.next)
        }
        let memory = LiveRequestID(rawValue: UUID(4))
        _ = connection.reduce(.requested(memory, .memory), newRef: refs.next)

        #expect(
            connection.reduce(.closed(first, why: "gone"), newRef: refs.next)
                == [
                    .respond(memory, .failure(.closed)), .status(.closed(why: "gone")),
                    .retry(after: LiveConnection.reconnectPause),
                ])
        #expect(connection.reduce(.retryDue, newRef: refs.next) == [.status(.connecting), .open(second)])

        // Each join again, as often as it was joined: the spaces once, the tasks twice.
        let rejoins = connection.waiting
        #expect(rejoins.count == 3)
        #expect(connection.rejoins.count == 3)
        let written = connection.reduce(.opened(second), newRef: refs.next)
        #expect(written == rejoins.map { .write($0, on: second) } + [.status(.open)])

        guard case .request(let rejoined, .join) = rejoins[0] else {
            Issue.record("Not a join again")
            return
        }
        let now = LiveEvent(payload: .spaces([]))
        #expect(connection.reduce(.heard(reply(rejoined, .joined(now)), on: second), newRef: refs.next) == [.tell(now)])
    }

    @Test("a join that waits to be sent anyway isn't sent again as the socket opens again")
    func aWaitingJoinIsntJoinedTwice() {
        var connection = LiveConnection()
        let refs = Refs()
        let join = LiveRequestID(rawValue: UUID(1))
        _ = connection.reduce(.signedIn, newRef: refs.next)
        _ = connection.reduce(.requested(join, .join(spaces)), newRef: refs.next)
        _ = connection.reduce(.closed(first, why: "gone"), newRef: refs.next)
        // Its asker was failed as the socket closed; asked again before it's back, it waits once.
        let again = LiveRequestID(rawValue: UUID(2))
        _ = connection.reduce(.requested(again, .join(spaces)), newRef: refs.next)
        _ = connection.reduce(.retryDue, newRef: refs.next)
        // Joined twice in all; one waits to be sent, so one more is joined again.
        #expect(connection.joined == [spaces: 2])
        #expect(connection.waiting.count == 2)
    }

    @Test("a reply after its push timed out, or one from a socket that's gone, is let go")
    func lateRepliesAreLetGo() {
        var connection = LiveConnection()
        let refs = Refs()
        let ref = LiveRequestID(rawValue: UUID(1))
        _ = connection.reduce(.signedIn, newRef: refs.next)
        _ = connection.reduce(.opened(first), newRef: refs.next)
        _ = connection.reduce(.requested(ref, .memory), newRef: refs.next)
        #expect(connection.reduce(.timedOut(ref), newRef: refs.next) == [.respond(ref, .failure(.noResponse))])
        #expect(connection.reduce(.heard(reply(ref, .ok), on: first), newRef: refs.next).isEmpty)

        _ = connection.reduce(.closed(first, why: "gone"), newRef: refs.next)
        _ = connection.reduce(.retryDue, newRef: refs.next)
        let event = LiveEvent(payload: .spaces([]))
        #expect(connection.reduce(.heard(.event(event), on: first), newRef: refs.next).isEmpty)
        #expect(connection.reduce(.opened(first), newRef: refs.next).isEmpty)
        #expect(connection.reduce(.closed(first, why: "old"), newRef: refs.next).isEmpty)
    }

    @Test("a refused session isn't connected again; signing out forgets everything, and closes the socket")
    func refusedAndSignedOut() {
        var connection = LiveConnection()
        let refs = Refs()
        _ = connection.reduce(.signedIn, newRef: refs.next)
        let refused = connection.reduce(.refused(first), newRef: refs.next)
        #expect(refused.contains(.refuseSession))
        #expect(!refused.contains { if case .retry = $0 { true } else { false } })
        #expect(connection.reduce(.retryDue, newRef: refs.next).isEmpty)

        _ = connection.reduce(.signedIn, newRef: refs.next)
        _ = connection.reduce(.opened(second), newRef: refs.next)
        let join = LiveRequestID(rawValue: UUID(1))
        _ = connection.reduce(.requested(join, .join(spaces)), newRef: refs.next)
        #expect(
            connection.reduce(.signedOut, newRef: refs.next)
                == [.close(second), .respond(join, .failure(.closed)), .status(.connecting)])
        #expect(connection.joined.isEmpty)
        #expect(connection.socket == .signedOut)
    }
}
