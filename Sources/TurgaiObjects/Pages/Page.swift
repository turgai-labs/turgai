import DiscoverableActors
import Mosaic

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// The runtime's `Page`, as object code meets it: an object conforming to it, `actor Menu: Page`,
/// is shown to people as its `layout` says, wherever they open it, and what they do there comes to
/// it as events.
public enum Page {
    /// Its name, as code writes it.
    public static let name = "Page"

    /// The protocol, as object code is told of it, beside the values its requirement takes.
    public static let declaration = """
        /// Conforming to it makes the object a page people can open: made for anyone who uses it, not for developers, clear and appealing to look at and easy to use. What they press, type, switch or choose there runs what the layout says.
        protocol Page: Actor {
            /// What they see.
            var layout: Layout { get }
        }
        """
}

extension Page {
    /// `Layout` as object code meets it: each button with what pressing it does, and each field,
    /// toggle, choice and date with what happens as it's used, closures, which run in the object
    /// that showed them.
    public static var layoutSchema: JSONValue { withActions(Layout.jsonSchema) }

    /// What each kind of piece is given, by its case: each closure's name, type and what it is, and
    /// whether it has to be given.
    private static let handlers: [String: [(name: String, type: String, description: String, required: Bool)]] = [
        "button": [("action", "() -> Void", "What pressing it does.", true)],
        "textField": [
            (
                "onEditing", "(String) -> Void",
                "What happens as words are typed: it's given them, once typing pauses.", false
            ),
            ("onSubmit", "(String) -> Void", "What happens when the words are submitted: it's given them.", false),
        ],
        "toggle": [
            ("onChange", "(Bool) -> Void", "What happens when it's switched: it's given whether it's on.", true)
        ],
        "choice": [
            (
                "onChange", "(String) -> Void", "What happens when an option is chosen: it's given the option's value.",
                true
            )
        ],
        "dateField": [
            (
                "onChange", "(String) -> Void",
                "What happens when a date is chosen: it's given it, written as `date` is.", true
            )
        ],
    ]

    /// `schema`, each case of a piece in `handlers` given its closures.
    private static func withActions(_ schema: JSONValue) -> JSONValue {
        switch schema {
        case .object(var members):
            if case .object(var cases)? = members["properties"], cases.count == 1, let kind = cases.keys.first,
                let closures = handlers[kind], case .object(var piece)? = cases[kind],
                case .object(var values)? = piece["properties"]
            {
                var required = piece["required"]?.arrayValue ?? []
                var order = piece["x-order"]?.arrayValue
                for closure in closures {
                    values[closure.name] = [
                        Discovery.swiftTypeKey: .string(closure.type), "description": .string(closure.description),
                    ]
                    if closure.required { required.append(.string(closure.name)) }
                    order?.append(.string(closure.name))
                }
                piece["properties"] = .object(values)
                piece["required"] = .array(required)
                if let order { piece["x-order"] = .array(order) }
                cases[kind] = .object(piece)
                members["properties"] = .object(cases)
                return .object(members)
            }
            return .object(members.mapValues(withActions))
        case .array(let values):
            return .array(values.map(withActions))
        default:
            return schema
        }
    }

    /// What `object` shows as a page now: its `layout`, as it was worked out after it last changed,
    /// and which layout that is, named by what it shows, so a press on one no longer shown is told
    /// apart with nothing kept. Refused when it doesn't conform to `Page`, or can't be shown.
    public static func shown(by object: DynamicObject) async throws -> LayoutShown {
        switch try await object.page() {
        case .shown(let shown, _): return shown
        case .failed(let reason): throw PageNotShown(reason: reason)
        case .notAPage: throw NotAPage()
        }
    }

    /// `event`, done to the piece at `path` of the layout `object` shows, as whoever has it open
    /// does: what its code said happens runs. Not taken once that layout is replaced, `version` no
    /// longer the one shown, or when the piece has nothing for that event.
    /// - Returns: Whether it was taken.
    public static func act(_ event: PieceEvent, at path: PiecePath, on version: Int, of object: DynamicObject)
        async throws -> Bool
    {
        try await object.act(event, at: path, on: version)
    }

    /// Which layout `layout` is, by what it shows: the same layout, the same number, wherever and
    /// whenever it's worked out.
    static func version(of layout: Layout) throws -> Int {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // FNV-1a over its JSON, kept within what a page's address writes.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in try encoder.encode(layout) {
            hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
        }
        return Int(hash & 0x7fff_ffff_ffff)
    }
}

/// The runtime's `Previewed`, as object code meets it: a page conforming to it, `actor Weather:
/// Page, Previewed`, has a preview of its own, which shows before the page is opened, in place of
/// the page drawn small.
public enum Previewed {
    /// Its name, as code writes it.
    public static let name = "Previewed"

    /// The protocol, as object code is told of it.
    public static let declaration = """
        /// Conforming to it gives the object's page a preview, like a widget, shown before the page is opened: made for anyone who sees it, clear and appealing at a glance.
        protocol Previewed: Actor {
            /// What the preview shows, and at which size.
            var preview: Preview { get }
        }
        """

    /// What `object` shows as its page's preview: none when it doesn't conform to `Previewed`.
    public static func preview(of object: DynamicObject) async throws -> Preview? {
        guard case .shown(_, let preview) = try await object.page() else { return nil }
        return preview
    }
}

/// What an object shows as a page, as it's worked out once after each change of its code or of what
/// it holds: its layout, which layout that is, and its own preview when it gives one; or why it
/// can't be shown.
public enum PageRender: Codable, Sendable, Equatable {
    case shown(LayoutShown, preview: Preview?)
    case failed(String)
    /// It doesn't conform to `Page`: it shows no page.
    case notAPage
}

/// A page that can't be shown now, and why.
public struct PageNotShown: Error, Sendable, Equatable, CustomStringConvertible {
    public let reason: String

    public var description: String { reason }
}

/// An object that isn't a page: it doesn't conform to `Page`.
public struct NotAPage: Error, Codable, Equatable, Sendable, CustomStringConvertible {
    public init() {}

    public var description: String { "It isn't a page." }
}

/// A page shows another layout.
@Describable
public struct LayoutShown: Codable, Sendable, Equatable {
    /// The layout it shows now.
    public var layout: Layout
    /// Which layout that is, counted from the first one shown.
    public var version: Int

    public init(layout: Layout, version: Int) {
        self.layout = layout
        self.version = version
    }
}
