import Foundation

/// A cross-module failure that carries only diagnostic-safe context.
public struct ScreenPinError: Error, Sendable, Equatable {
    public let code: ErrorCode
    public let operation: String
    public let retryable: Bool
    public let diagnosticID: UUID

    public init(_ code: ErrorCode, operation: String, retryable: Bool = false) {
        self.code = code
        self.operation = operation
        self.retryable = retryable
        diagnosticID = UUID()
    }
}

public enum ErrorCode: String, Sendable {
    case invalidInput
    case permissionDenied
    case unsupported
    case notFound
    case targetLost
    case displayChanged
    case staleRevision
    case busy
    case noOverlap
    case ambiguousAlignment
    case layoutChanged
    case timeout
    case captureFailed
    case analysisFailed
    case resourceLimit
    case clipboardFailed
    case ioFailed
    case incompatibleSchema
    case corruptData
    case cancelled
}
