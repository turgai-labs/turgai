import DiscoverableActors
import Hummingbird
import HummingbirdWebSocket
import Mosaic
import MosaicHTML
import NIOCore
import TurgaiCalls
import TurgaiObjects
import TurgaiPeople
import TurgaiSpaces

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// The objects of spaces that are pages, each under its space and its name: its layout at
/// `/spaces/<space>/objects/<name>/`, its changes at `live` beside it, and what's done to it at `act`.
/// An object that doesn't conform to `Page` isn't here.
///
/// A page is one of its space's objects, used as any is: its layout read, what's done to it called, its
/// changes followed. Whoever opens one is someone signed in, or a guest, which anyone who is
/// neither becomes, in the space's guests, the first time they open one of its pages. Their space
/// says what they may do, and the object is asked with that, as any route asks. What comes back is
/// the layout as the object says it, drawn here as HTML for a browser.
extension TurgaiMainWebApp {
    func registerPageRoutes(on router: Router<BasicWebSocketRequestContext>, dependencies: TurgaiRouteDependencies) {
        let system = dependencies.system
        let auth = dependencies.auth

        /// Who a request for a page is from, and which object: the person, and the object, by its
        /// name in its space. Someone neither signed in nor a guest yet is a new guest, with the
        /// token that says so from now on.
        @Sendable func asking(_ request: Request, _ context: BasicWebSocketRequestContext) async throws -> Asking? {
            guard
                let space = context.parameters.get("space").flatMap(UUID.init(uuidString:)).map(
                    TurgaiSpaces.SpaceID.init(rawValue:)),
                let name = context.parameters.get("name"), !name.isEmpty
            else { return nil }
            let page = try await DynamicObject.identified(
                by: ObjectIdentity(rawValue: name), reachedBy: try await space.reference(on: system), on: system)
            if let account = try await TurgaiWebSupport.authenticatedAccount(from: request, auth: auth) {
                return Asking(
                    space: space, page: page, person: .account(account.id), guest: nil)
            }
            if let token = request.cookies[TurgaiWebSupport.guestCookieName]?.value {
                do {
                    let guest = TurgaiPeople.UserID(try await auth.guest(from: token))
                    return Asking(space: space, page: page, person: guest, guest: (guest, nil))
                } catch {
                    // A cookie Turgai didn't sign for a guest: they come in as a new one.
                }
            }
            let (new, token) = try await auth.newGuest()
            let guest = TurgaiPeople.UserID(new)
            return Asking(space: space, page: page, person: guest, guest: (guest, token))
        }

        /// What whoever `asking` is may do in the page's space, as the space says now: a guest who
        /// isn't in it yet comes into its guests first. None when there's no such space, or they
        /// aren't one of its people.
        @Sendable func chain(of asking: Asking) async throws -> CallChain? {
            let space = try await Space.identified(by: asking.space, on: system)
            do {
                return .start(try await space.scope(of: asking.person), in: nil)
            } catch SpaceRefusal.notInIt {
                guard let guest = asking.guest?.id else { return nil }
                do {
                    try await space.admit(guest, into: NonEmptySet(.guests))
                    return .start(try await space.scope(of: asking.person), in: nil)
                } catch is SpaceRefusal { return nil }
            } catch is SpaceRefusal { return nil }
        }

        /// What `ask` answers, asked of the object for whoever `asking` is, with what their space
        /// says they may do. None when they aren't one of the space's people, or there's no such
        /// object, or it isn't a page.
        @Sendable func answer<Answer: Sendable>(
            _ asking: Asking, _ ask: @Sendable (DynamicObject) async throws -> Answer
        ) async throws -> Answer? {
            guard let chain = try await chain(of: asking) else { return nil }
            do {
                return try await chain.asking { try await ask(asking.page) }
            } catch is NotAPage { return nil } catch is NotAllowed { return nil } catch is DynamicObjectError {
                return nil
            }
        }

        /// The layout the object shows now, and which it is, read through whoever asks.
        @Sendable func shown(_ asking: Asking) async throws -> LayoutShown? {
            try await answer(asking) { try await Page.shown(by: $0) }
        }

        router.get("/spaces/:space/objects/:name") { request, context in
            // Its layout's own addresses, `live` and `act`, are read from where it is: under its name.
            guard request.uri.path.hasSuffix("/") else {
                return Response(status: .movedPermanently, headers: [.location: request.uri.path + "/"])
            }
            guard let asking = try await asking(request, context), let shown = try await shown(asking) else {
                return Response(status: .notFound)
            }
            let document = WidgetDocument(
                try Widget(shown.layout), version: shown.version, title: "Page", live: "live", act: Self.act
            ).render()
            var response = Response(
                status: .ok,
                headers: [.contentType: "text/html; charset=utf-8"],
                body: ResponseBody(byteBuffer: ByteBuffer(string: document))
            )
            if let token = asking.guest?.newToken { response.setCookie(TurgaiWebSupport.guestCookie(token)) }
            return response
        }
        router.get("/spaces/:space/objects/:name/live") { request, context in
            // Its changes are followed from a layout someone opened, so by someone known already.
            guard let asking = try await asking(request, context), asking.guest?.newToken == nil,
                let observed = try await answer(asking, { try await $0.observeProperties() }),
                let first = try await shown(asking), let chain = try await chain(of: asking)
            else { return Response(status: .notFound) }
            let page = asking.page
            return Response(
                status: .ok,
                headers: [.contentType: "text/event-stream", .cacheControl: "no-cache"],
                body: ResponseBody { writer in
                    // Read for whoever opened it, as their space said they may then.
                    try await chain.asking {
                        // The layout as it is now, then each other one it shows after a change,
                        // until it's removed or the browser goes away. Observed before it was
                        // first read, so no change after that is missed.
                        do {
                            try await writer.write(ByteBuffer(string: try Self.liveEvent(first)))
                            var last = first
                            for try await _ in observed {
                                let shown = try await Page.shown(by: page)
                                guard shown != last else { continue }
                                last = shown
                                try await writer.write(ByteBuffer(string: try Self.liveEvent(shown)))
                            }
                        } catch {
                            // The browser went away, or it's no page any more.
                            await observed.cancel()
                            throw error
                        }
                        try await writer.finish(nil)
                    }
                }
            )
        }
        router.post("/spaces/:space/objects/:name/act") { request, context in
            // What's done to a piece comes from a layout someone opened, so from someone known already.
            guard let asking = try await asking(request, context), asking.guest?.newToken == nil else {
                return Response(status: .notFound)
            }
            guard let path = request.uri.queryParameters.get("path").flatMap(PiecePath.init),
                let version = request.uri.queryParameters.get("page", as: Int.self)
            else { return Response(status: .badRequest) }
            // What was done, as the page's script posts it.
            let body = try await request.body.collect(upTo: 64 * 1024)
            let event: PieceEvent
            do {
                event = try JSONDecoder().decode(PieceEvent.self, from: Data(buffer: body))
            } catch {
                return Response(status: .badRequest)
            }
            do {
                guard
                    let taken = try await answer(asking, { try await Page.act(event, at: path, on: version, of: $0) })
                else {
                    return Response(status: .notFound)
                }
                return Response(status: taken ? .noContent : .conflict)
            } catch where DynamicObject.pending(in: error) != nil {
                // Whoever decides was asked whether it may be done: neither done nor refused.
                return Response(status: .accepted)
            }
        }
    }

    /// The layout `shown`, drawn as HTML, as the server-sent event an open browser replaces its layout with.
    static func liveEvent(_ shown: LayoutShown) throws -> String {
        event(
            WidgetDocument.liveEvent,
            WidgetView(try Widget(shown.layout), version: shown.version, act: Self.act).render())
    }

    /// One server-sent event: every line of `data` a `data:` line of its own.
    static func event(_ name: String, _ data: String) -> String {
        "event: \(name)\n"
            + data.split(separator: "\n", omittingEmptySubsequences: false).map { "data: \($0)\n" }.joined() + "\n"
    }

    /// Where what's done to the piece at `path`, on the layout shown as `version`, is posted: its
    /// `act` address, beside its layout.
    static func act(_ path: PiecePath, version: Int) -> String {
        // Every byte but an ASCII letter or digit, percent-encoded.
        let encoded = path.description.utf8.map { byte -> String in
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                UInt8(ascii: "0")...UInt8(ascii: "9"):
                String(UnicodeScalar(byte))
            default: "%" + (byte < 16 ? "0" : "") + String(byte, radix: 16, uppercase: true)
            }
        }.joined()
        return "act?path=\(encoded)&page=\(version)"
    }
}

/// Who asks about a page, and which: its space, the object, and the person. A guest is said with
/// their id, and the token to keep when they're new.
private struct Asking: Sendable {
    let space: TurgaiSpaces.SpaceID
    let page: DynamicObject
    let person: TurgaiPeople.UserID
    let guest: (id: TurgaiPeople.UserID, newToken: String?)?
}
