import ComposableArchitecture
import Foundation
import Testing
import TurgaiModels

@testable import MacApp
@testable import TurgaiClient

@MainActor
struct TasksFeatureTests {
    /// The shown space's tasks are followed: they come as they are as it's joined, then each change of
    /// its own; a task's menu does what its chat's commands do, what it changed coming as it's kept,
    /// or ended. A task's info opens as it's clicked, and closes as it ends. Another space shown, that
    /// one's are followed instead, and this one's left.
    @Test
    func theShownSpacesTasksAreFollowed() async {
        let turgai = SpaceID(rawValue: "turgai")
        let family = SpaceID(rawValue: "family")
        let chat = TaskListing.Chat(rawValue: "turgai:dinner")
        let news = TaskListing(
            id: TaskListing.ID(rawValue: "news"), title: "news", does: "asks for the news",
            when: .repeating("daily at 08:00 (Europe/Berlin)"), paused: false, kind: .schedule(in: chat, named: "news"))
        let paused = TaskListing(
            id: news.id, title: "news", does: "asks for the news", when: .repeating("daily at 08:00 (Europe/Berlin)"),
            paused: true, kind: .schedule(in: chat, named: "news"))
        let tea = TaskListing(
            id: TaskListing.ID(rawValue: "tea"), title: "tea", does: "says Tea's ready",
            when: .once(Date(timeIntervalSince1970: 60)), paused: false, kind: .reminder(in: chat, named: "tea"))
        let tick = TaskListing(
            id: TaskListing.ID(rawValue: "tick"), title: "ticker · tick", does: nil,
            when: .repeating("every 5 minutes"),
            paused: false, kind: .object)
        let schedule = TasksFeature.Named(chat: chat, space: turgai, name: "news")
        let reminder = TasksFeature.Named(chat: chat, space: turgai, name: "tea")

        // As the connection does: each listener hears what's said; a space's tasks are said as it's
        // joined.
        let listeners = LockIsolated<[AsyncStream<LiveEvent>.Continuation]>([])
        let tell = { @Sendable (payload: LiveEvent.Payload) in
            for listener in listeners.value { listener.yield(LiveEvent(payload: payload)) }
        }
        let asked = LockIsolated<[LiveRequest]>([])
        let store = TestStore(initialState: TasksFeature.State()) {
            TasksFeature()
        } withDependencies: {
            $0.webSocketClient.events = {
                let (events, listener) = AsyncStream.makeStream(of: LiveEvent.self)
                listeners.withValue { $0.append(listener) }
                return events
            }
            $0.webSocketClient.request = { ask in
                asked.withValue { $0.append(ask) }
                switch ask {
                case .join(.tasks(let space)):
                    tell(.tasks(space: space, tasks: space == turgai ? [news, tea, tick] : []))
                case .changeSchedule(_, _, _, .cancel): return .failed(ChatError(code: "refused", message: "No."))
                default: break
                }
                return .ok
            }
        }

        #expect(store.state.tasks == .empty)
        await store.send(.follow(turgai)) { $0.tasks = .loading }
        await store.receive(\.current) {
            $0.rows = [
                .init(row: .init(news, in: turgai)), .init(row: .init(tea, in: turgai)),
                .init(row: .init(tick, in: turgai)),
            ]
        }
        #expect(
            store.state.rows.map(\.row.commands) == [
                [.pause(schedule), .cancelSchedule(schedule)], [.cancelReminder(reminder)], [],
            ])
        // Their heading hides them under it, and shows them again.
        await store.send(.view(.headingTapped)) { $0.disclosure = .collapsed }
        await store.send(.view(.headingTapped)) { $0.disclosure = .expanded }
        // A task's info opens over the tasks, and closes.
        await store.send(.view(.infoOpened(news.id))) { $0.info = .init(row: .init(news, in: turgai)) }
        await store.send(.info(.dismiss)) { $0.info = nil }

        // A change in another space isn't heard; one in this space changes its row.
        tell(.taskKept(space: family, task: tick))
        tell(.taskKept(space: turgai, task: paused))
        await store.receive(\.kept) { $0.rows[id: news.id]?.row = .init(paused, in: turgai) }
        #expect(store.state.rows.first?.row.commands == [.resume(schedule), .cancelSchedule(schedule)])

        // Picked from its menu: done to it.
        await store.send(.rows(.element(id: news.id, action: .view(.picked(.resume(schedule))))))
        await store.receive(\.rows[id: news.id].delegate.picked)
        // Picked from its info: done to it, and the info closes.
        await store.send(.view(.infoOpened(tea.id))) { $0.info = .init(row: .init(tea, in: turgai)) }
        await store.send(.info(.presented(.view(.picked(.cancelReminder(reminder))))))
        await store.receive(\.info.presented.delegate.picked)
        await store.receive(\.info.dismiss) { $0.info = nil }
        // Its info open, a task that ends goes, and its info with it.
        await store.send(.view(.infoOpened(tea.id))) { $0.info = .init(row: .init(tea, in: turgai)) }
        tell(.taskEnded(space: turgai, id: tea.id))
        await store.receive(\.ended) {
            $0.rows.remove(id: tea.id)
            $0.info = nil
        }
        await store.send(.rows(.element(id: news.id, action: .view(.picked(.cancelSchedule(schedule))))))
        await store.receive(\.rows[id: news.id].delegate.picked)
        await store.receive(\.delegate, .failed("No."))

        let shown = await store.send(.follow(family)) {
            $0.tasks = .loading
        }
        await store.receive(\.current) { $0.tasks = .empty }
        await shown.cancel()
        await store.finish()
        #expect(
            Array(asked.value.prefix(4)) == [
                .join(.tasks(space: turgai)), .changeSchedule(in: chat, of: turgai, named: "news", .resume),
                .cancelReminder(in: chat, of: turgai, named: "tea"),
                .changeSchedule(in: chat, of: turgai, named: "news", .cancel),
            ])
        // One space left as another is followed: two topics, in either order.
        #expect(asked.value.count == 7)
        #expect(asked.value.contains(.leave(.tasks(space: turgai))))
        #expect(asked.value.contains(.join(.tasks(space: family))))
        #expect(asked.value.contains(.leave(.tasks(space: family))))
    }

    /// Tasks that can't be read say why, where they'd be listed.
    @Test
    func tasksThatCantBeReadSayWhy() async {
        let store = TestStore(initialState: TasksFeature.State()) {
            TasksFeature()
        } withDependencies: {
            $0.webSocketClient.events = { AsyncStream { _ in } }
            $0.webSocketClient.request = { _ in .failed(ChatError(code: "refused", message: "Not yours.")) }
        }
        await store.send(.follow(SpaceID(rawValue: "turgai"))) { $0.tasks = .loading }
        await store.receive(\.loadFailed) {
            $0.tasks = .failed(.refused(ChatError(code: "refused", message: "Not yours.")))
        }
    }
}
