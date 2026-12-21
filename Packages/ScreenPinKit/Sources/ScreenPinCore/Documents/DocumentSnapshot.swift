public enum DocumentOrigin: Sendable, Equatable {
    case screenshot
    case scrollCapture
    case clipboard
    case restored
}

public struct ViewToken: Sendable, Equatable {
    public let id: ViewTokenID
    public let documentID: DocumentID

    public init(documentID: DocumentID) {
        id = ViewTokenID()
        self.documentID = documentID
    }
}

public struct DocumentHandle: Sendable, Equatable {
    public let initialView: ViewToken
    public var documentID: DocumentID { initialView.documentID }

    public init(initialView: ViewToken) { self.initialView = initialView }
}

public struct DocumentMetadata: Sendable, Equatable {
    public let id: DocumentID
    public let origin: DocumentOrigin
    public let sourceSize: PixelSize

    public init(id: DocumentID, origin: DocumentOrigin, sourceSize: PixelSize) {
        self.id = id
        self.origin = origin
        self.sourceSize = sourceSize
    }
}

public struct DocumentContent: Sendable, Equatable {
    public let source: RasterID
    public let crop: PixelRect
    public let contentRevision: UInt64
    public let annotations: [Annotation]

    public init(
        source: RasterID,
        crop: PixelRect,
        contentRevision: UInt64,
        annotations: [Annotation] = []
    ) {
        self.source = source
        self.crop = crop
        self.contentRevision = contentRevision
        self.annotations = annotations
    }
}

/// Metadata for display; a separate checkout keeps the source pixels alive across tasks.
public struct DocumentSnapshot: Sendable, Equatable {
    public let metadata: DocumentMetadata
    public let content: DocumentContent

    public var id: DocumentID { metadata.id }
    public var origin: DocumentOrigin { metadata.origin }
    public var sourceSize: PixelSize { metadata.sourceSize }
    public var source: RasterID { content.source }
    public var crop: PixelRect { content.crop }
    public var annotations: [Annotation] { content.annotations }
    public var contentRevision: UInt64 { content.contentRevision }

    public init(metadata: DocumentMetadata, content: DocumentContent) {
        self.metadata = metadata
        self.content = content
    }
}

/// A consistent snapshot plus an independent source lease for the checkout caller to release.
public struct DocumentRead: Sendable, Equatable {
    public let snapshot: DocumentSnapshot
    public let source: RasterLease

    public init(snapshot: DocumentSnapshot, source: RasterLease) {
        self.snapshot = snapshot
        self.source = source
    }
}

public enum RenderPurpose: Sendable, Equatable {
    case preview(maxLongEdge: Int)
    case export
    case ocr
}
