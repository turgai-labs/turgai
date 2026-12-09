import AnyLanguageModel
import Elementary
import Hail
import Hummingbird
import HummingbirdElementary
import NIOCore
import TurgaiAgents
import TurgaiPeople
import TurgaiPersistence
import TurgaiSpaces

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// One of a space's integrations: changing it, or removing it.
struct IntegrationEditPage: HTMLDocument, Sendable {
    let user: AuthenticatedUser
    let space: SpaceListing
    let integration: IntegrationDraft
    let error: String?

    init(user: AuthenticatedUser, space: SpaceListing, integration: IntegrationDraft, error: String? = nil) {
        self.user = user
        self.space = space
        self.integration = integration
        self.error = error
    }

    /// Where it's changed and removed: under its space.
    private var path: String { "/spaces/\(space.id.rawValue.uuidString)/integrations/\(integration.id)" }

    var title: String { "Turgai — \(integration.label)" }
    var head: some HTML { TurgaiHead() }

    var body: some HTML {
        main(.class("app-page")) {
            PageShell(
                kind: .private,
                header: PageHeader(user: user, navigation: .active(.spaces)),
                footer: PageFooter { EmptyFooterContent() }
            ) {
                SpaceTabs(space: space, active: .integrations)
                section(.class("page-intro detail-page-intro")) {
                    div {
                        h1 { integration.label }
                        p(.class("lede")) { "Telegram" }
                    }
                }
                if let error { p(.class("error page-error")) { error } }
                div(.class("detail-layout")) {
                    section(.class("detail-main")) {
                        h2 { "Integration settings" }
                        IntegrationSettingsForm(integration: integration, action: path + "/update")
                        form(.method(.post), .action(path + "/delete"), .class("delete-form")) {
                            button(.type(.submit), .class("text-button text-button-danger")) { "Remove integration" }
                        }
                    }
                }
            }
        }
    }
}

/// An integration's settings: its label, whether it's on, who reaches it, its token.
struct IntegrationSettingsForm: HTML, Sendable {
    let integration: IntegrationDraft
    let action: String

    var body: some HTML {
        form(.method(.post), .action(action)) {
            label(.class("form-field")) {
                span(.class("field-label")) { "Label" }
                input(.type(.text), .name("label"), .value(integration.label), .required)
            }
            IntegrationStatusField(enabled: integration.enabled)
            label(.class("form-field")) {
                span(.class("field-label")) { "Who can reach it" }
                input(
                    .type(.text), .name("chatIDs"), .value(integration.chatIDs),
                    .placeholder("Optional, comma-separated"))
                p(.class("hint")) { "Leave empty to let Turgai listen to every chat." }
            }
            IntegrationTokenField(hasToken: integration.hasToken)
            button(.type(.submit), .class("button button-accent")) { "Save changes" }
        }
    }
}

/// Whether the integration takes Telegram's updates.
struct IntegrationStatusField: HTML, Sendable {
    let enabled: Bool

    var body: some HTML {
        label(.class("form-field")) {
            span(.class("field-label")) { "Status" }
            span(.class("field-inline")) {
                input(.type(.checkbox), .name("enabled"), .value("on")).attributes(.checked, when: enabled)
                span { "Active" }
            }
            p(.class("hint")) { "When active, Turgai starts receiving Telegram updates for this integration." }
        }
    }
}

/// A new bot token, and whether one is saved.
struct IntegrationTokenField: HTML, Sendable {
    let hasToken: Bool

    var body: some HTML {
        label(.class("form-field")) {
            span(.class("field-label")) { "Bot token" }
            input(
                .type(.password), .name("token"), .autocomplete("off"),
                .placeholder("Leave empty to keep the current token"))
            p(.class("hint")) {
                hasToken ? "A token is currently set. Enter a new one to replace it." : "No token is currently set."
            }
        }
    }
}
