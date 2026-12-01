import DistributedCluster
import DurableWorkflows
import EventSourcing
import Foundation
import Testing
import TurgaiCalls
import TurgaiConversations

@testable import TurgaiObjects
@testable import TurgaiPeople
@testable import TurgaiSpaces

/// A chat's timers, by the names they're given in it: each due once, listed there, and cancelled by
/// whoever set it, or the chat's admins.
@Suite(.serialized)
struct TimersTests {
    static let chat = ConversationID(
        channel: ChannelID(provider: "telegram", instanceID: "bot"), externalAddress: ExternalConversationAddress("42"))
    static let space = SpaceID()
    static let ann = CallScope.member(UserID.ann, in: space)
    static let bob = CallScope.member(UserID.bob, in: space)

    private func `as`<Answer: Sendable>(_ scope: CallScope, _ body: () async throws -> Answer) async throws -> Answer {
        try await CallChain.$current.withValue(.start(scope, in: Self.chat.address(in: scope.space))) {
            try await body()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChatsTimersAreListedThereAndCancelledByWhoeverIsInIt() async throws {
        let store = MemoryEventStore()
        try await withClusterSystem(
            "timers-object", store: store, hostsVirtualActors: true, people: [Self.ann, Self.bob],
            installing: { $0.plugins.install(plugin: DurableWorkflowsPlugin()) }
        ) { node in
            let timers = try await Timers.of(Self.space, on: node)
            let (listener, heard) = try await listening(to: Self.space, as: Self.ann, on: node)
            defer { withExtendedLifetime(listener) {} }
            let set = try await self.as(Self.ann) {
                try await timers.after(name: "Tea", minutes: 30, then: .say(text: "Tea's ready"))
            }
            #expect(set.name == "tea")
            #expect(set.date > Date.now.addingTimeInterval(29 * 60))
            #expect(try await self.as(Self.ann) { try await timers.list().chat.map(\.name) } == ["tea"])
            // Whoever follows the space's tasks is told it's set, and sees it then.
            #expect(await heard.told(1) == 1)
            let first = try #require(try await keptTasks(in: Self.space, on: node).first)
            #expect(
                try await keptTasks(in: Self.space, on: node) == [
                    KeptTask(
                        id: first.id,
                        of: .chat(Self.chat.address(in: Self.space.address), name: "tea", does: "says Tea's ready"),
                        due: .timer(.at(set.date)), paused: false)
                ])

            // What can't be due isn't set.
            await #expect(throws: DueInChatError.noMinutes(0)) {
                try await self.as(Self.ann) { try await timers.after(name: "now", minutes: 0, then: .say(text: "Now")) }
            }
            let past = Date(timeIntervalSince1970: 0)
            await #expect(throws: DueInChatError.past(past)) {
                try await self.as(Self.ann) { try await timers.at(name: "then", date: past, then: .say(text: "Then")) }
            }

            // One that isn't there is said with those that are.
            await #expect(throws: DueInChatError.none(kind: "timer", "coffee", named: ["tea"])) {
                try await self.as(Self.ann) { try await timers.cancel(name: "coffee") }
            }

            // It's the chat's: Bob, who's in the chat too, cancels it, though Ann set it.
            _ = try await self.as(Self.bob) { try await timers.cancel(name: "tea") }
            #expect(try await self.as(Self.ann) { try await timers.list().chat }.isEmpty)

            // And told it isn't due any more.
            #expect(await heard.told(2) == 2)
            #expect(try await keptTasks(in: Self.space, on: node).isEmpty)
        }
    }
}
