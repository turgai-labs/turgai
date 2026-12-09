import Elementary
import Hummingbird
import HummingbirdElementary
import HummingbirdWebSocket
import TurgaiCalls
import TurgaiPeople
import TurgaiSpaces
import TurgaiTelegram

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension TurgaiMainWebApp {
    func registerIntegrationRoutes(
        on router: Router<BasicWebSocketRequestContext>, dependencies: TurgaiRouteDependencies
    ) {
        registerIntegrations(on: router.group("spaces/:space/integrations"), dependencies: dependencies)
    }

    /// A space's integrations, for whoever may configure them: adding one, changing it, and removing
    /// it, each through the space.
    private func registerIntegrations(
        on integrations: RouterGroup<BasicWebSocketRequestContext>, dependencies: TurgaiRouteDependencies
    ) {
        let auth = dependencies.auth
        let channelSecrets = dependencies.channelSecrets
        let system = dependencies.system
        /// The space the path names, and how `user` sees it: none unless they may configure its
        /// integrations.
        @Sendable func reached(_ context: BasicWebSocketRequestContext, by user: AuthenticatedUser) async throws
            -> (Space, SpaceListing)?
        {
            guard let id = context.parameters.get("space").flatMap(UUID.init(uuidString:)).map(SpaceID.init) else {
                return nil
            }
            let space = try await Space.identified(by: id, on: system)
            guard let listing = try await space.listing(for: .account(user.id)), listing.permissions.integrations else {
                return nil
            }
            return (space, listing)
        }
        /// The integration the path names, of `space`.
        @Sendable func named(in context: BasicWebSocketRequestContext, of space: Space) async throws -> Integration? {
            guard let id = context.parameters.get("id").flatMap(IntegrationID.init) else { return nil }
            return try await space.integration(id)
        }
        /// Its integrations' page.
        @Sendable func path(of listing: SpaceListing) -> String {
            "/spaces/\(listing.id.rawValue.uuidString)/integrations"
        }

        integrations.get { request, context in
            guard let user = try await TurgaiWebSupport.authenticatedUser(from: request, auth: auth) else {
                return TurgaiWebSupport.redirect(to: "/login")
            }
            guard let (space, listing) = try await reached(context, by: user) else {
                return TurgaiWebSupport.redirect(to: "/")
            }
            var items: [IntegrationListItem] = []
            let scope = try await space.scope(of: .account(user.id))
            for integration in try await space.integrations(for: .account(user.id)) {
                let status = try await CallChain.$current.withValue(.start(scope, in: nil)) {
                    try await IntegrationRun.of(integration.id, in: listing.id, on: system).status
                }
                items.append(
                    IntegrationListItem(
                        id: integration.id, label: integration.label.rawValue, enabled: integration.enabled,
                        hasToken: try await channelSecrets.hasToken(for: integration.id.rawValue),
                        stopped: status.stopped?.description))
            }
            return HTMLResponse {
                IntegrationsPage(user: user, space: listing, integrations: items)
            }.response(from: request, context: context)
        }

        integrations.get("new") { request, context in
            guard let user = try await TurgaiWebSupport.authenticatedUser(from: request, auth: auth) else {
                return TurgaiWebSupport.redirect(to: "/login")
            }
            guard let (_, listing) = try await reached(context, by: user) else {
                return TurgaiWebSupport.redirect(to: "/")
            }
            return HTMLResponse {
                NewIntegrationPage(user: user, space: listing)
            }.response(from: request, context: context)
        }

        // A new integration, off until it has a token and is turned on.
        integrations.post("create") { request, context in
            guard let user = try await TurgaiWebSupport.authenticatedUser(from: request, auth: auth) else {
                return TurgaiWebSupport.redirect(to: "/login")
            }
            guard let (space, listing) = try await reached(context, by: user) else {
                return TurgaiWebSupport.redirect(to: "/")
            }
            let form = try await TurgaiWebSupport.decodeForm(from: request, context: context)
            let values = IntegrationCreateFormValues(form: form)
            do {
                guard values.kind == "telegram" else { throw IntegrationFormError.unsupportedChannel }
                guard let label = IntegrationLabel(values.label) else { throw IntegrationFormError.invalidLabel }
                let integration = Integration(label: label, enabled: false, platform: .telegram(TelegramAccess()))
                try await space.addIntegration(integration, by: .account(user.id))
                return TurgaiWebSupport.redirect(to: path(of: listing) + "/\(integration.id)")
            } catch {
                return HTMLResponse {
                    NewIntegrationPage(user: user, space: listing, error: TurgaiWebSupport.integrationErrorMessage(error))
                }.response(from: request, context: context)
            }
        }

        integrations.get(":id") { request, context in
            guard let user = try await TurgaiWebSupport.authenticatedUser(from: request, auth: auth) else {
                return TurgaiWebSupport.redirect(to: "/login")
            }
            guard let (space, listing) = try await reached(context, by: user) else {
                return TurgaiWebSupport.redirect(to: "/")
            }
            guard let integration = try await named(in: context, of: space) else {
                return TurgaiWebSupport.redirect(to: path(of: listing))
            }
            let draft = IntegrationDraft(
                integration, hasToken: try await channelSecrets.hasToken(for: integration.id.rawValue))
            return HTMLResponse {
                IntegrationEditPage(user: user, space: listing, integration: draft)
            }.response(from: request, context: context)
        }

        // The integration as the form says from now on: a new token checked with Telegram before
        // anything's saved.
        integrations.post(":id/update") { request, context in
            guard let user = try await TurgaiWebSupport.authenticatedUser(from: request, auth: auth) else {
                return TurgaiWebSupport.redirect(to: "/login")
            }
            guard let (space, listing) = try await reached(context, by: user) else {
                return TurgaiWebSupport.redirect(to: "/")
            }
            guard let existing = try await named(in: context, of: space) else {
                return TurgaiWebSupport.redirect(to: path(of: listing))
            }
            let form = try await TurgaiWebSupport.decodeForm(from: request, context: context)
            let id = existing.id.rawValue
            let draft = IntegrationDraft(
                form: form, over: IntegrationDraft(existing, hasToken: try await channelSecrets.hasToken(for: id)))
            do {
                let chatIDs = try OnboardingInput.chatIDs(from: draft.chatIDs)
                guard let label = IntegrationLabel(draft.label) else { throw IntegrationFormError.invalidLabel }
                let newToken = draft.token.isEmpty ? nil : draft.token
                if let newToken {
                    // The token checked before either part is saved: the secret and the space are
                    // kept apart, so the two can't be saved at once.
                    try await TelegramAPIClient.live(token: newToken).validateToken()
                }
                var updated = existing
                updated.label = label
                updated.enabled = draft.enabled
                updated.platform = .telegram(TelegramAccess(chatIDs: chatIDs))
                let previousToken = newToken == nil ? nil : try await channelSecrets.token(for: id)
                do {
                    if let newToken { try await channelSecrets.setToken(for: id, token: newToken) }
                    try await space.changeIntegration(updated, by: .account(user.id))
                } catch {
                    if newToken != nil {
                        if let previousToken {
                            await TurgaiWebSupport.cleaningUp("an integration's token", logging: system.log) {
                                try await channelSecrets.setToken(for: id, token: previousToken)
                            }
                        } else {
                            await TurgaiWebSupport.cleaningUp("an integration's token", logging: system.log) {
                                try await channelSecrets.remove(for: id)
                            }
                        }
                    }
                    throw error
                }
                return TurgaiWebSupport.redirect(to: path(of: listing) + "/\(existing.id)")
            } catch {
                var shown = draft
                shown.hasToken = try await channelSecrets.hasToken(for: id)
                shown.token = ""
                return HTMLResponse {
                    IntegrationEditPage(
                        user: user, space: listing, integration: shown,
                        error: TurgaiWebSupport.integrationErrorMessage(error))
                }.response(from: request, context: context)
            }
        }

        // The integration removed from its space, which stops it, and its token let go.
        integrations.post(":id/delete") { request, context in
            guard let user = try await TurgaiWebSupport.authenticatedUser(from: request, auth: auth) else {
                return TurgaiWebSupport.redirect(to: "/login")
            }
            guard let (space, listing) = try await reached(context, by: user) else {
                return TurgaiWebSupport.redirect(to: "/")
            }
            if let integration = try await named(in: context, of: space) {
                try await space.removeIntegration(integration.id, by: .account(user.id))
                await TurgaiWebSupport.cleaningUp("an integration's token", logging: system.log) {
                    try await channelSecrets.remove(for: integration.id.rawValue)
                }
            }
            return TurgaiWebSupport.redirect(to: path(of: listing))
        }
    }
}
