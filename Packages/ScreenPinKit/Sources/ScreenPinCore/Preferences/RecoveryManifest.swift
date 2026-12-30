import Foundation

public struct BlobRef: Codable, Sendable, Equatable {
    public let name: String
    public let sha256: String
    public let size: PixelSize
    public let byteLength: UInt64

    public init(sha256: String, size: PixelSize, byteLength: UInt64) throws(ScreenPinError) {
        guard sha256.utf8.count == 64,
            sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
            (1...UInt64(Limits.maxEncodedBytes)).contains(byteLength)
        else { throw ScreenPinError(.invalidInput, operation: "blobReference") }
        name = sha256 + ".png"
        self.sha256 = sha256
        self.size = size
        self.byteLength = byteLength
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            sha256: values.decode(String.self, forKey: .sha256),
            size: values.decode(PixelSize.self, forKey: .size),
            byteLength: values.decode(UInt64.self, forKey: .byteLength)
        )
        guard try values.decode(String.self, forKey: .name) == name else {
            throw ScreenPinError(.corruptData, operation: "blobName")
        }
    }
}

public struct PersistedDocumentV1: Codable, Sendable, Equatable {
    public let documentID: DocumentID
    public let blob: BlobRef
    public let crop: PixelRect
    public let annotations: [Annotation]
    public let contentRevision: UInt64

    public init(snapshot: DocumentSnapshot, blob: BlobRef) throws(ScreenPinError) {
        guard snapshot.sourceSize == blob.size else {
            throw ScreenPinError(.invalidInput, operation: "snapshotSize")
        }
        documentID = snapshot.id
        self.blob = blob
        crop = snapshot.crop
        annotations = snapshot.annotations
        contentRevision = snapshot.contentRevision
    }
}

public struct PersistedPinV1: Codable, Sendable, Equatable {
    public let pinID: PinID
    public let document: PersistedDocumentV1
    public let windowFrame: ScreenRect
    public let viewport: Viewport
    public let isAlwaysOnTop: Bool
    public let displayHint: UUID?

    private enum CodingKeys: String, CodingKey {
        case pinID, document, windowFrame, viewport, isAlwaysOnTop, displayHint
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(pinID, forKey: .pinID)
        try values.encode(document, forKey: .document)
        try values.encode(windowFrame, forKey: .windowFrame)
        try values.encode(viewport, forKey: .viewport)
        try values.encode(isAlwaysOnTop, forKey: .isAlwaysOnTop)
        try values.encodeIfPresent(displayHint?.uuidString.lowercased(), forKey: .displayHint)
    }

    public init(state: PinState, document: PersistedDocumentV1) throws(ScreenPinError) {
        guard state.documentID == document.documentID else {
            throw ScreenPinError(.invalidInput, operation: "snapshotIdentity")
        }
        pinID = state.id
        self.document = document
        windowFrame = state.windowFrame
        viewport = state.viewport
        isAlwaysOnTop = state.isAlwaysOnTop
        displayHint = state.displayHint
    }
}

public enum RecoverySource: Sendable, Equatable { case current, previous }
public enum RecoveryLoad: Sendable, Equatable {
    case disabled
    case empty
    case loaded(RecoveryManifestV1, source: RecoverySource)
    case protected(ScreenPinError)
}

public struct RecoveryManifestV1: Encodable, Sendable, Equatable {
    public let schemaVersion = 1
    public let generation: UInt64
    public let writtenAt: String
    public let pins: [PersistedPinV1]
    public init(generation: UInt64, writtenAt: String, pins: [PersistedPinV1]) {
        self.generation = generation
        self.writtenAt = writtenAt
        self.pins = pins
    }
}
