/// Whether what's written can be sent, or confirmed: ready, or not yet.
package enum Readiness: Equatable, Sendable {
    case ready
    case notYet
}
