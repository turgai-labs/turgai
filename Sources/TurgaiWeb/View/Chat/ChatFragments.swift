import Elementary
import ElementaryHTMX4
import ElementaryHTMX4WS
import Foundation
import TurgaiModels

/// The composer's one button: send, or, while a reply is worked on, stop it, through the stop form.
struct ChatComposerButton: HTML, Sendable {
    let stops: Bool

    var body: some HTML {
        if stops {
            button(
                .id("chat-send"), .hx.swapOOB(.outerHTML), .type(.submit), .init(name: "form", value: "chat-stop"),
                .class("button button-accent chat-send"), .init(name: "aria-label", value: "Stop the reply")
            ) {
                span(.class("chat-send-icon"), .init(name: "aria-hidden", value: "true")) { "■" }
            }
        } else {
            button(
                .id("chat-send"), .hx.swapOOB(.outerHTML), .type(.submit),
                .class("button button-accent chat-send"), .init(name: "aria-label", value: "Send message")
            ) {
                span(.class("chat-send-icon"), .init(name: "aria-hidden", value: "true")) { "↑" }
            }
        }
    }
}

struct ChatLiveActivityClear: HTML, Sendable {
    var body: some HTML {
        div(.id("conversation-activity"), .hx.swapOOB(.outerHTML), .class("chat-activity")) {}
    }
}

extension HTML {
    /// The class of `message`'s bubble, as `viewer` sees it: their own on the right, another
    /// person's on the left with their name, a bot's, an object's or the space's on the left.
    static func kind(of message: Message, to viewer: String) -> String {
        guard let author = message.author, author.kind == .person else { return "chat-message-assistant" }
        return author.id == viewer ? "chat-message-user" : "chat-message-other"
    }
}

struct ChatLiveMessageBody: HTML, Sendable {
    /// Who said it, unless it's the viewer.
    let author: String?
    let text: String

    init(message: Message, to viewer: String) {
        self.author = message.author.flatMap { $0.kind == .person && $0.id == viewer ? nil : $0.name }
        self.text = message.text
    }

    var body: some HTML {
        if let author {
            div(.class("chat-message-author")) { author }
        }
        div(.class("chat-message-content markdown-body")) {
            HTMLRaw(MarkdownRenderer.html(from: text))
        }
    }
}

struct ChatLiveAppendedMessage: HTML, Sendable {
    let message: Message
    let viewer: String

    var body: some HTML {
        hxPartial(.hx.target("#chat-messages-content"), .hx.swap(.beforeEnd)) {
            let id = "message-\(message.id.rawValue.uuidString)"
            div(
                .id(id),
                .class("chat-message \(Self.kind(of: message, to: viewer))"),
                .init(
                    name: "data-conversation-message-id",
                    value: message.id.rawValue.uuidString
                )
            ) {
                ChatLiveMessageBody(message: message, to: viewer)
            }
        }
    }
}

struct ChatLiveEmptyClear: HTML, Sendable {
    var body: some HTML {
        div(.id("chat-empty"), .hx.swapOOB(.delete)) {}
    }
}

struct ChatLiveHistoryMessage: HTML, Sendable {
    let message: Message
    let viewer: String

    var body: some HTML {
        div(
            .class("chat-message \(Self.kind(of: message, to: viewer))"),
            .init(
                name: "data-conversation-message-id",
                value: message.id.rawValue.uuidString
            )
        ) {
            ChatLiveMessageBody(message: message, to: viewer)
        }
    }
}

struct ChatLiveHistory: HTML, Sendable {
    let messages: [Message]
    let viewer: String

    var body: some HTML {
        div(
            .id("chat-messages-content"),
            .class("chat-messages-content"),
            .hx.swapOOB(.outerHTML)
        ) {
            if messages.isEmpty {
                div(.class("chat-empty"), .id("chat-empty")) {
                    p { "No messages yet. Say hello." }
                }
            } else {
                for message in messages {
                    ChatLiveHistoryMessage(message: message, viewer: viewer)
                }
            }
        }
    }
}

struct ChatLiveError: HTML, Sendable {
    let message: String

    var body: some HTML {
        ChatLiveAppendedMessage(message: Message(id: .init(), text: message, at: Date()), viewer: "")
    }
}

/// Someone asked the conversation's admins for access; the answer goes back over the socket, and
/// only an admin's counts.
struct ChatLiveAccessRequest: HTML, Sendable {
    let request: AccessRequest

    var body: some HTML {
        hxPartial(.hx.target("#chat-messages-content"), .hx.swap(.beforeEnd)) {
            div(
                .id("access-\(request.id.uuidString)"),
                .class("chat-message chat-message-assistant chat-access")
            ) {
                p { strong { "Allow this?" } }
                p(.class("chat-access-request")) { code { request.request } }
                div(.class("chat-access-actions")) {
                    answer(.no, label: "No", style: "button")
                    answer(.once, label: "Once", style: "button")
                    answer(.always, label: "Always", style: "button")
                    answer(.everyone, label: "Everyone", style: "button button-accent")
                }
            }
        }
    }

    private func answer(_ answer: AccessAnswer, label: String, style: String) -> some HTML {
        form(.hx.ws.send, .class("chat-access-answer")) {
            input(.type(.hidden), .name("command"), .value("answer"))
            input(.type(.hidden), .name("id"), .value(request.id.uuidString))
            input(.type(.hidden), .name("answer"), .value(answer.rawValue))
            button(.type(.submit), .class(style)) { label }
        }
    }
}

/// Replaces an answered access request with its answer.
struct ChatLiveAccessAnswered: HTML, Sendable {
    let requestID: UUID
    let answer: AccessAnswer

    var body: some HTML {
        div(
            .id("access-\(requestID.uuidString)"),
            .class("chat-message chat-message-assistant chat-access"),
            .hx.swapOOB(.outerHTML)
        ) {
            p {
                switch answer {
                case .once: "Allowed once."
                case .always: "Allowed from now on."
                case .everyone: "Allowed for everyone here from now on."
                case .no: "Not allowed."
                }
            }
        }
    }
}

enum ChatLiveFragment {
    static func accessRequested(_ request: AccessRequest) -> String {
        ChatLiveEmptyClear().render() + ChatLiveAccessRequest(request: request).render()
    }

    static func accessAnswered(_ requestID: UUID, answer: AccessAnswer) -> String {
        ChatLiveAccessAnswered(requestID: requestID, answer: answer).render()
    }

    static func history(_ messages: [Message], to viewer: String) -> String {
        ChatLiveHistory(messages: messages, viewer: viewer).render()
    }

    static func said(_ message: Message, to viewer: String) -> String {
        ChatLiveEmptyClear().render() + ChatLiveAppendedMessage(message: message, viewer: viewer).render()
    }

    static func failed(_ message: String) -> String {
        ChatLiveError(message: message).render() + ChatLiveActivityClear().render()
            + ChatComposerButton(stops: false).render()
    }

    static func cleared() -> String {
        ChatLiveActivityClear().render() + ChatComposerButton(stops: false).render()
    }
}
