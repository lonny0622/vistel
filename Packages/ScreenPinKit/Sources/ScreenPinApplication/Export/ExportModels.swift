import Foundation
import ScreenPinCore

public struct ImageExportRequest: Sendable, Equatable {
    public let actionID: ActionID
    public let documentID: DocumentID
    public let expectedRevision: UInt64
    public let format: ImageFormat

    public init(
        actionID: ActionID,
        documentID: DocumentID,
        expectedRevision: UInt64,
        format: ImageFormat
    ) {
        self.actionID = actionID
        self.documentID = documentID
        self.expectedRevision = expectedRevision
        self.format = format
    }
}

public enum ExportDestination: Sendable, Equatable {
    case clipboard(changeCount: Int)
    case file(URL)
}

public struct ExportReceipt: Sendable, Equatable {
    public let actionID: ActionID
    public let documentID: DocumentID
    public let revision: UInt64
    public let destination: ExportDestination
}
