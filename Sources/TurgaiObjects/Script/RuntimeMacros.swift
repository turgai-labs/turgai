import SwiftSyntax

/// The attributes an object's code can use, which the runtime provides: what they mark, the
/// runtime does the rest, announcing, subscribing, delivering, and keeping it all across restarts.
public enum RuntimeMacros {
    /// The attribute of a struct or an enum in the actor: a value of it is an event, which
    /// `announce(_:)` sends to its subscribers.
    public static let event = "Event"
    /// The attribute of a property whose object the actor follows the events of.
    public static let subscribed = "Subscribed"

    /// The `@Subscribed` attribute among `attributes`, if it's one of them.
    static func subscribedAttribute(in attributes: AttributeListSyntax) -> AttributeSyntax? {
        attributes.lazy.compactMap { $0.as(AttributeSyntax.self) }.first {
            $0.attributeName.trimmedDescription == subscribed
        }
    }

    /// The builtin an event's `announce(_:)` calls, with the event's name and its value.
    static let announce = "__announce"

    /// Whether a function called `name` is one the runtime calls with what comes to its object, an
    /// event it follows or a schedule that's due: `on` and a capital, `onRang`.
    static func handles(_ name: String) -> Bool {
        name.hasPrefix("on") && name.dropFirst(2).first?.isUppercase == true
    }

    /// The function the runtime calls `handler` through, which the object's own code declares, as
    /// a macro expanded in it would: so it's called whether or not it's `private`.
    static func forwarder(of handler: String) -> String { "__" + handler }

    /// The declaration of `handler`'s forwarder: it takes what `handler` takes, in order and
    /// unlabeled, and calls it with each, as it waits and throws.
    static func forwarder(to handler: FunctionDeclSyntax) -> String {
        let parameters = Array(handler.signature.parameterClause.parameters)
        let declared = parameters.indices.map { "_ value\($0): \(parameters[$0].type.trimmedDescription)" }
        let passed = parameters.indices.map { index in
            parameters[index].firstName.tokenKind == .wildcard
                ? "value\(index)" : "\(parameters[index].firstName.text): value\(index)"
        }
        let effects = handler.signature.effectSpecifiers
        let waits = effects?.asyncSpecifier != nil
        let throwing = effects?.throwsClause
        let name = handler.name.text
        return "func \(forwarder(of: name))(\(declared.joined(separator: ", ")))"
            + (waits ? " async" : "") + (throwing.map { " \($0.trimmedDescription)" } ?? "") + " { "
            + (handler.signature.returnClause == nil ? "" : "_ = ") + (throwing == nil ? "" : "try ")
            + (waits ? "await " : "") + "\(name)(\(passed.joined(separator: ", "))) }"
    }

    /// The function a follower handles the event `name` of an object of type `owner` with, as
    /// Swift declares it: `onRaiseApproved(_ raiseApproved: Ann.RaiseApproved)`.
    public static func handler(of name: String, in owner: String) -> String {
        "\(DynamicObject.handler(for: name))(_ \(name.prefix(1).lowercased() + name.dropFirst()): \(owner).\(name))"
    }

    /// What events are, and the attributes that make them, for whoever writes an object's code.
    public static let declared = """
        Events:
          An object announces events. It receives events from objects it follows and, as a page, from what people do there.
          @Event marks a struct or enum in the object. Its values are the events. The object sends one with announce.
          @Subscribed marks a stored property that holds another object. The object follows it.
          Each event it receives calls its function named on plus the event's name, with the event.
        """
}
