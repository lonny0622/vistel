import Foundation

public struct DocumentID: Codable, Hashable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(UUID.self)
    }
    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(rawValue.uuidString.lowercased())
    }
}

public struct ViewTokenID: Hashable, Sendable {
    package let identity = TransientIdentity()
    public var rawValue: UUID { identity.rawValue }

    public init() {}
}

public struct ActionID: Codable, Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(UUID.self)
    }
    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(rawValue.uuidString.lowercased())
    }
}

public struct AnnotationID: Codable, Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(UUID.self)
    }
    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(rawValue.uuidString.lowercased())
    }
}

public struct PinID: Codable, Hashable, Sendable {
    public let rawValue: UUID
    public init() { rawValue = UUID() }
    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(UUID.self)
    }
    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(rawValue.uuidString.lowercased())
    }
}
