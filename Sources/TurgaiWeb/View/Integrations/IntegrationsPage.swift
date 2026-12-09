import AnyLanguageModel
import Elementary
import Hail
import Hummingbird
import HummingbirdElementary
import NIOCore
import TurgaiPersistence
import TurgaiSpaces

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// A space's integrations, its ways in from elsewhere: each to change or remove, and adding one.
struct IntegrationsPage: HTMLDocument, Sendable {
    let user: AuthenticatedUser
    let space: SpaceListing
    let integrations: [IntegrationListItem]

    private var path: String { "/spaces/\(space.id.rawValue.uuidString)/integrations" }

    var title: String { "Turgai — \(space.name) integrations" }
    var head: some HTML { TurgaiHead() }
    var body: some HTML {
        main(.class("app-page channels-page")) {
            PageShell(
                kind: .private,
                header: PageHeader(user: user, navigation: .active(.spaces)),
                footer: PageFooter { EmptyFooterContent() }
            ) {
                SpaceTabs(space: space, active: .integrations)
                section(.class("page-intro detail-page-intro")) {
                    div {
                        h1 { "Integrations" }
                        p(.class("lede")) {
                            "The places people reach this space from: their chats are its conversations."
                        }
                    }
                    a(.href(path + "/new"), .class("button button-accent")) { "+ Add integration" }
                }
                if integrations.isEmpty {
                    NoIntegrations(path: path)
                } else {
                    section(.class("channels-list"), .init(name: "aria-label", value: "Integrations")) {
                        for integration in integrations { IntegrationRow(path: path, integration: integration) }
                    }
                }
            }
        }
    }
}

/// What a space's integrations page shows before it has any.
struct NoIntegrations: HTML, Sendable {
    /// Where the space's integrations are.
    let path: String

    var body: some HTML {
        div(.class("empty-state")) {
            p(.class("eyebrow")) { "No integrations yet" }
            h2 { "Give this space a way in from elsewhere." }
            a(.href(path + "/new"), .class("button button-accent")) { "+ Add integration" }
        }
    }
}

/// One integration in the list: how it's doing, and editing or deleting it.
struct IntegrationRow: HTML, Sendable {
    /// Where the space's integrations are.
    let path: String
    let integration: IntegrationListItem

    var body: some HTML {
        div(.class("channel-row")) {
            IntegrationRowSummary(integration: integration)
            IntegrationRowActions(path: path + "/\(integration.id)")
        }
    }
}

/// An integration's name, whether it's running, and what it's set up with.
struct IntegrationRowSummary: HTML, Sendable {
    let integration: IntegrationListItem

    /// Whether it's running, in a word.
    private var status: String { integration.enabled ? "Active" : "Paused" }
    /// Whether its bot's token is set.
    private var token: String { integration.hasToken ? "Token set" : "No token" }

    var body: some HTML {
        div(.class("channel-row-main")) {
            div(.class("channel-row-heading")) {
                div(.class("channel-name")) { integration.label }
                span(.class("detail-status")) { status }
            }
            div(.class("channel-meta")) {
                span { "Telegram" }
                span { token }
                if let stopped = integration.stopped { span { "Stopped: \(stopped)" } }
            }
        }
    }
}

/// Editing an integration, or deleting it.
struct IntegrationRowActions: HTML, Sendable {
    /// Where it's changed and deleted.
    let path: String

    var body: some HTML {
        div(.class("channel-row-actions")) {
            a(.href(path), .class("button button-secondary")) { "Edit" }
            form(.method(.post), .action(path + "/delete"), .class("channel-delete-form")) {
                button(.type(.submit), .class("text-button text-button-danger")) { "Delete" }
            }
        }
    }
}
