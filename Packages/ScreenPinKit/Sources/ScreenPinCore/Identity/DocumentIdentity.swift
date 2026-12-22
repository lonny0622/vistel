import Foundation

public struct DocumentID: Hashable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public struct ViewTokenID: Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
}

public struct ActionID: Codable, Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
}

public struct AnnotationID: Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
}

public struct PinID: Hashable, Sendable {
    public let rawValue: UUID
    public init() { rawValue = UUID() }
}
