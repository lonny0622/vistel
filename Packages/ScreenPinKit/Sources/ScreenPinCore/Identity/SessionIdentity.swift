import Foundation

public struct SessionID: Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
}

public struct OperationID: Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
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
