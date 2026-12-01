import Foundation
import TurgaiCalls
import TurgaiConversations

/// The people the tests are about, each as a conversation knows them.
extension Person {
    static let ann = Person("telegram-1", isGuest: false)
    static let bob = Person("telegram-2", isGuest: false)
    static let cat = Person("telegram-6", isGuest: false)

    /// A guest, whom no one signed in as.
    static func guest() -> Person { Person("guest-\(UUID().uuidString)", isGuest: true) }
}

/// A bot, as a conversation knows it: one of its own.
extension BotID {
    static func bot() -> BotID { BotID(rawValue: UUID().uuidString.filter { $0 != "-" }) }
}

/// A space, as calls know it: one of its own.
extension SpaceAddress {
    static func new() -> SpaceAddress { SpaceAddress(UUID().uuidString) }
}
