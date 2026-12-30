import Foundation

/// Non-persisted IDs cannot be reconstructed from UUIDs. Copies share this lifetime.
package final class TransientIdentity: Hashable, Sendable {
    package let rawValue = UUID()

    package static func == (lhs: TransientIdentity, rhs: TransientIdentity) -> Bool {
        lhs.rawValue == rhs.rawValue
    }

    package func hash(into hasher: inout Hasher) { hasher.combine(rawValue) }
}

public struct SessionID: Hashable, Sendable {
    package let identity = TransientIdentity()
    public var rawValue: UUID { identity.rawValue }

    public init() {}
}

public struct OperationID: Hashable, Sendable {
    package let identity = TransientIdentity()
    public var rawValue: UUID { identity.rawValue }

    public init() {}
}

public struct SessionToken: Hashable, Sendable {
    public let id: SessionID
    public let generation: UInt64

    public init(id: SessionID, generation: UInt64) throws(ScreenPinError) {
        guard generation > 0 else {
            throw ScreenPinError(.invalidInput, operation: "sessionGeneration")
        }
        self.id = id
        self.generation = generation
    }
}
