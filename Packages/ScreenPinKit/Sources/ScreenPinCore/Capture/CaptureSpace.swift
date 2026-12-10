public struct DisplayID: RawRepresentable, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) { self.rawValue = rawValue }
}

/// A display's geometry and backing pixels for one enumeration epoch.
public struct CaptureSpace: Sendable, Equatable {
    public let displayID: DisplayID
    public let epoch: UInt64
    public let appKitFrame: ScreenRect
    public let pixelSize: PixelSize

    public init(displayID: DisplayID, epoch: UInt64, appKitFrame: ScreenRect, pixelSize: PixelSize)
    {
        self.displayID = displayID
        self.epoch = epoch
        self.appKitFrame = appKitFrame
        self.pixelSize = pixelSize
    }
}
