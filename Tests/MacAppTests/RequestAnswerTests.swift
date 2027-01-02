import ComposableArchitecture
import Foundation
import Testing
import TurgaiClient
import TurgaiModels

/// A request asked in a conversation: answered under the message that asks it, and no longer asked
/// there once it's answered, here or anywhere else.
@MainActor
@Suite struct RequestAnswerTests {
    private let chat = ConversationID(rawValue: "c")
    private let request = AccessRequest(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, request: "GET https://example.com",
        fromNowOn: "https://example.com")

    /// The message that asks it, as the space says it.
    private var asking: Message {
        Message(
            id: MessageID(rawValue: request.id), text: "May I: GET https://example.com?", asking: request,
            buttons: [MessageButton(label: "Allow once", command: "allow-once")], at: Date(timeIntervalSince1970: 1))
    }

    @Test func anAnswerPickedUnderTheMessageIsToldTheSpace() async {
        let asked = LockIsolated<[LiveRequest]>([])
        let store = TestStore(initialState: ChatFeature.State(connection: .connected, open: .told(chat, [asking]))) {
            ChatFeature()
        } withDependencies: {
            $0.webSocketClient.request = { ask in
                asked.withValue { $0.append(ask) }
                return .ok
            }
        }
        #expect(store.state.messageList.loaded?.map(\.shown.asks) == [request.id])
        // A request has no turn behind it to open.
        #expect(store.state.messageList.loaded?.map(\.shown.turn) == [ChatFeature.Turn.Link.none])

        await store.send(.view(.requestAnswered(request.id, .once)))
        await store.finish()
        #expect(asked.value == [.answerRequest(space: store.state.space.id, id: request.id, answer: .once)])
    }

    @Test func answeredAnywhereItIsNoLongerAskedUnderTheMessage() async {
        let store = TestStore(initialState: ChatFeature.State(connection: .connected, open: .told(chat, [asking]))) {
            ChatFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 9))
        }
        store.exhaustivity = .off

        await store.send(
            .received(LiveEvent(payload: .settled(
                        conversationID: chat, requestID: request.id, answer: .always,
                        by: ParticipantRef(kind: .person, id: ParticipantSummary.you.id)))))
        #expect(store.state.open.messages.map(\.buttons) == [[]])
        #expect(store.state.open.messages.map(\.asking) == [request])
        #expect(store.state.messageList.loaded?.map(\.shown.asks) == [nil])
        #expect(store.state.messageList.loaded?.map(\.shown.answered) == ["Always allowed by you"])
    }

    /// Closed with no answer, as when what it was for is gone, it's no longer asked under the
    /// message, which says why.
    @Test func closedWithNoAnswerItIsNoLongerAskedUnderTheMessage() async {
        let store = TestStore(initialState: ChatFeature.State(connection: .connected, open: .told(chat, [asking]))) {
            ChatFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 9))
        }
        store.exhaustivity = .off

        await store.send(
            .received(LiveEvent(payload: .closed(conversationID: chat, requestID: request.id, closing: .withdrawn))))
        #expect(store.state.open.messages.map(\.buttons) == [[]])
        #expect(store.state.messageList.loaded?.map(\.shown.asks) == [nil])
        #expect(store.state.messageList.loaded?.map(\.shown.answered) == ["No longer needed."])
    }
}
