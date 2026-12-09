import Foundation
import Hail
import TurgaiCalls

@testable import TurgaiBots

/// Whom the tests' rounds are answered for, each as calls know them.
extension Party {
    static let ann = Party.person(UserAddress("telegram-1"))
    static let bob = Party.person(UserAddress("telegram-2"))
}

/// A bot, by the role its agents have: one of its own.
extension Role {
    static func bot() -> Role { Role(UUID().uuidString.filter { $0 != "-" }) }
}

/// A space, as calls know it: one of its own.
extension SpaceAddress {
    static func new() -> SpaceAddress { SpaceAddress(UUID().uuidString) }
}
