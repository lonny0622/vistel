public struct OCRSessionKey: Sendable, Equatable {
    public let documentID: DocumentID
    public let contentRevision: UInt64
    public let generation: UInt64

    public init(documentID: DocumentID, contentRevision: UInt64, generation: UInt64) {
        self.documentID = documentID
        self.contentRevision = contentRevision
        self.generation = generation
    }
}

public struct OCRSnapshot: Sendable, Equatable {
    public let key: OCRSessionKey
    public let image: RasterLease
    public let sourceCrop: PixelRect
    public var documentID: DocumentID { key.documentID }
    public var contentRevision: UInt64 { key.contentRevision }
    public var generation: UInt64 { key.generation }

    public init(key: OCRSessionKey, image: RasterLease, sourceCrop: PixelRect) {
        self.key = key
        self.image = image
        self.sourceCrop = sourceCrop
    }
}

public enum OCRStatus: Sendable, Equatable {
    case idle, analyzing, ready, noText, unsupported
    case failed(ScreenPinError)
}
