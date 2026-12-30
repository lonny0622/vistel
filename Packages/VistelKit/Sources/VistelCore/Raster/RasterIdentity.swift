import Foundation

public struct RasterID: Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
}

public struct LeaseID: Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
}
