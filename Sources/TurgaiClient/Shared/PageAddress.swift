import TurgaiModels

/// Which page a window shows: the space it's in, and the page.
package struct PageAddress: Codable, Hashable, Sendable {
    package let space: SpaceID
    package let page: MadeObjectID
}
