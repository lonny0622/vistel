import Foundation

public struct Viewport: Codable, Sendable, Equatable {
    public let zoom: Double
    public let panX: Double
    public let panY: Double
    public let revision: UInt64

    public init(zoom: Double = 1, panX: Double = 0, panY: Double = 0, revision: UInt64 = 1)
        throws(ScreenPinError)
    {
        guard (0.1...8).contains(zoom), panX.isFinite, panY.isFinite, revision > 0 else {
            throw ScreenPinError(.invalidInput, operation: "viewport")
        }
        self.zoom = zoom
        self.panX = panX
        self.panY = panY
        self.revision = revision
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            zoom: values.decode(Double.self, forKey: .zoom),
            panX: values.decode(Double.self, forKey: .panX),
            panY: values.decode(Double.self, forKey: .panY),
            revision: values.decode(UInt64.self, forKey: .revision)
        )
    }
}

public struct PinState: Sendable, Equatable {
    public let id: PinID
    public let documentID: DocumentID
    public let windowFrame: ScreenRect
    public let viewport: Viewport
    public var isAlwaysOnTop = true
    public var displayHint: UUID?

    public init(id: PinID, documentID: DocumentID, windowFrame: ScreenRect, viewport: Viewport) {
        self.id = id
        self.documentID = documentID
        self.windowFrame = windowFrame
        self.viewport = viewport
    }
}
