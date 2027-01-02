import Crypto
import DistributedCluster
import DurableWorkflows
import EventSourcing
import HTTPTypes
import Hail
import Hummingbird
import HummingbirdWebSocket
import Logging
import Mosaic
import NIOCore
import TurgaiAccounts
import TurgaiAgents
import TurgaiCalls
import TurgaiConversations
import TurgaiEssentials
import TurgaiMemory
import TurgaiModels
import TurgaiObjects
import TurgaiPeople
import TurgaiSpaces
import TurgaiTelegram
import TurgaiTimers

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif


/// The response to `request`, made by `person` on the connection `writer` writes to: a topic joined
/// or left, what's remembered about them, forgetting it, or remembering on or off.
func respond(
    to request: TurgaiModels.LiveRequest, for person: TurgaiPeople.UserID, topics: LiveConnection,
    writer: PublicChatSocketWriter, dependencies: TurgaiRouteDependencies
) async -> TurgaiModels.LiveResponse {
    let system = dependencies.system
    do {
        switch request {
        // A conversation: what it is now, as its join's answer, then what happens in it, as its
        // events come through the person.
        case .join(.conversation(let space, let id)):
            guard
                let conversation = try await apiConversation(
                    id.rawValue, in: space.rawValue, readBy: person, dependencies: dependencies)
            else {
                return .failed(ChatError(code: "conversation_not_found", message: "The conversation does not exist."))
            }
            let shown = try await topics.show(conversation) { event in
                let author: ParticipantSummary? =
                    switch event {
                    case .said(let message): try await author(of: message, names: conversation.names)
                    case .frame(_, .start, _, _, let writer): try await conversation.names.summary(of: writer)
                    case .joined(_, let participant): try await conversation.names.summary(of: participant)
                    default: nil
                    }
                guard
                    let shownEvent = PublicChatEvent(
                        event: event, publicConversationID: conversation.publicID, author: author
                    ).event
                else { return }
                try await writer.write(shownEvent)
            }
            return shown.map { .joined(LiveEvent(payload: .conversation($0))) } ?? .ok
        case .leave(.conversation(_, let id)):
            try await topics.stopShowing(id)
            return .ok
        case .join(let topic):
            guard let following = Following(topic) else { return .failed(notASpace) }
            let started = ContinuousClock.now
            let now = try await topics.join(topic) {
                try await follow(following, for: person, writer: writer, topics: topics, dependencies: dependencies)
            }
            system.log.info(
                "Topic joined", metadata: ["topic": "\(topic)", "took": "\(ContinuousClock.now - started)"])
            // What it is now, as the chat's open answers with its history.
            return now.map { .joined(LiveEvent(payload: $0)) } ?? .ok
        case .leave(let topic):
            await topics.leave(topic)
            return .ok
        case .memory:
            return .memory(try await memory(of: person, on: system))
        case .forgetMemory:
            try await User.identified(by: person, on: system).handle(.forgetEverything)
            return .ok
        case .setRemembering(let remembering):
            try await User.identified(by: person, on: system).handle(.remember(Remembering(remembering)))
            return .ok
        case .setPreferences(let change):
            guard let change = TurgaiPeople.Preferences(change) else { return .failed(notASpace) }
            try await User.identified(by: person, on: system).setPreferences(change)
            return .ok
        case .archiveSpace(let space):
            guard let id = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            try await Space.identified(by: id, on: system).archive(by: person)
            return .ok
        case .unarchiveSpace(let space):
            guard let id = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            try await Space.identified(by: id, on: system).unarchive(by: person)
            return .ok
        case .leaveConversation(let conversation, let space):
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            try await Space.identified(by: space, on: system).leave(domainID(of: conversation), as: person)
            return .ok
        case .deleteConversation(let conversation, let space):
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            try await Space.identified(by: space, on: system).delete(domainID(of: conversation), by: person)
            return .ok
        case .messages(let id, let space, let before):
            guard
                let conversation = try await apiConversation(
                    id.rawValue, in: space.rawValue, readBy: person, dependencies: dependencies)
            else {
                return .failed(ChatError(code: "conversation_not_found", message: "The conversation does not exist."))
            }
            return .messages(
                try await publicAPIMessages(
                    of: conversation.domainID, in: try await conversation.reached(on: system), for: person,
                    names: conversation.names, before: .init(rawValue: before.rawValue)))
        case .stopConversation(let conversation, let space):
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            try await Space.identified(by: space, on: system).stop(domainID(of: conversation), by: person)
            return .ok
        case .changeSchedule(let chat, let space, let name, let change):
            guard let chat = TurgaiConversations.ConversationID(stableKey: chat.rawValue) else {
                return .failed(notAChat)
            }
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            // On their behalf in the chat, as they are in it: refused unless they made it, or may
            // change the space's tasks.
            let reached = try await Space.identified(by: space, on: system)
            _ = try await reached.reading(chat, by: person)
            let scope = try await reached.scope(of: person)
            try await CallChain.asking(scope, in: chat.address(in: scope.space)) {
                let scheduler = try await Scheduler.of(space, on: system)
                switch InChatCommand.TaskChange(change) {
                case .pause: _ = try await scheduler.pause(name: name)
                case .resume: _ = try await scheduler.resume(name: name)
                case .cancel: _ = try await scheduler.cancel(name: name)
                }
            }
            return .ok
        case .cancelReminder(let chat, let space, let name):
            guard let chat = TurgaiConversations.ConversationID(stableKey: chat.rawValue) else {
                return .failed(notAChat)
            }
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            // On their behalf in the chat, as they are in it: refused unless they set it, or may
            // change the space's tasks.
            let reached = try await Space.identified(by: space, on: system)
            _ = try await reached.reading(chat, by: person)
            let scope = try await reached.scope(of: person)
            try await CallChain.asking(scope, in: chat.address(in: scope.space)) {
                _ = try await Timers.of(space, on: system).cancel(name: name)
            }
            return .ok
        case .actOnPage(let space, let page, let path, let version, let event):
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            // On their behalf, as they may read the page: one pressed on a layout since replaced
            // isn't taken, and what it shows now is told on its topic either way.
            let scope = try await Space.identified(by: space, on: system).scope(of: person)
            let object = try await DynamicObject.identified(
                by: ObjectIdentity(rawValue: page.rawValue), reachedBy: try await space.reference(on: system),
                on: system)
            _ = try await CallChain.asking(scope, in: nil) {
                try await Page.act(event, at: path, on: version, of: object)
            }
            return .ok
        case .answerRequest(let space, let id, let answer):
            guard let space = TurgaiSpaces.SpaceID(space) else { return .failed(notASpace) }
            // Its space decides whose answer counts.
            try await Space.identified(by: space, on: system).answer(TurgaiCalls.Request.ID(id), answer.domain, by: person)
            return .ok
        }
    } catch let refusal as DueInChatError {
        return .failed(TurgaiModels.ChatError(code: "refused", message: refusal.description))
    } catch let refusal as SpaceRefusal {
        return .failed(TurgaiModels.ChatError(code: "refused", message: refusal.description))
    } catch let refusal as ConversationRefusal {
        return .failed(TurgaiModels.ChatError(code: "refused", message: refusal.description))
    } catch {
        // Whoever decides was asked whether it may be done: nothing failed.
        if let pending = DynamicObject.pending(in: error) { return .asked(pending.rawValue) }
        dependencies.system.log.warning("Request not answered", metadata: ["request": "\(request)", "error": "\(error)"])
        return .failed(TurgaiModels.ChatError(code: "push_failed", message: "That didn't work. Try again."))
    }
}

/// What's remembered about `person`, and whether they're remembered, as the API gives it.
func memory(of person: TurgaiPeople.UserID, on system: ClusterSystem) async throws -> MemorySummary {
    let user = try await User.identified(by: person, on: system)
    return MemorySummary(try await user.remembered(), remembering: try await user.currentRemembering())
}

/// What a push names no space by.
let notASpace = TurgaiModels.ChatError(code: "not_a_space", message: "There's no such space.")

/// What a push names no chat by.
let notAChat = TurgaiModels.ChatError(code: "not_a_chat", message: "There's no such chat.")

extension InChatCommand.TaskChange {
    /// `change`, as the app asks for it.
    init(_ change: ScheduleChange) {
        self =
            switch change {
            case .pause: .pause
            case .resume: .resume
            case .cancel: .cancel
            }
    }
}
