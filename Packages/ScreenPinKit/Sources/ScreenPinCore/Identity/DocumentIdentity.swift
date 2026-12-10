import Foundation

public struct DocumentID: Hashable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public struct ViewTokenID: Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
}

public struct ActionID: Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
}
