import Foundation

public enum CaptureMode: Int, CaseIterable, Sendable {
    case display
    case rectangle
    case window
}

public struct SystemWindowID: RawRepresentable, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) { self.rawValue = rawValue }
}

/// An integral rectangle in a particular display's top-left pixel grid.
public struct CaptureRegion: Equatable, Sendable {
    public let space: CaptureSpace
    public let pixels: PixelRect

    public init(space: CaptureSpace, pixels: PixelRect) throws(ScreenPinError) {
        guard [pixels.x, pixels.y, pixels.width, pixels.height].allSatisfy({ $0.rounded() == $0 }),
            pixels.x >= 0, pixels.y >= 0, pixels.x + pixels.width <= Double(space.pixelSize.width),
            pixels.y + pixels.height <= Double(space.pixelSize.height)
        else { throw ScreenPinError(.invalidInput, operation: "captureRegion") }
        self.space = space
        self.pixels = pixels
    }
}

/// A catalog entry for a visible window and its intersection with the selected display.
public struct WindowDescriptor: Equatable, Sendable {
    public let id: SystemWindowID
    public let pid: Int32
    public let bounds: ScreenRect
    public let region: CaptureRegion
    public let title: String?
    public let ownerName: String

    public init(
        id: SystemWindowID,
        pid: Int32,
        bounds: ScreenRect,
        region: CaptureRegion,
        title: String?,
        ownerName: String
    ) {
        self.id = id
        self.pid = pid
        self.bounds = bounds
        self.region = region
        self.title = title
        self.ownerName = ownerName
    }

    public func matchesTarget(_ other: Self) -> Bool {
        id == other.id && pid == other.pid && bounds == other.bounds && region == other.region
    }
}

public struct CaptureSnapshotID: Hashable, Sendable {
    public let rawValue: UUID

    public init() { rawValue = UUID() }
}

/// A frozen frame for a single display. The session owner must release the image lease.
public struct FrozenCapture: Sendable {
    public let id: CaptureSnapshotID
    public let token: SessionToken
    public let space: CaptureSpace
    public let image: RasterLease
    public let monotonicNanos: UInt64
    public let window: WindowDescriptor?

    public init(
        token: SessionToken,
        space: CaptureSpace,
        image: RasterLease,
        monotonicNanos: UInt64,
        window: WindowDescriptor? = nil
    ) {
        id = CaptureSnapshotID()
        self.token = token
        self.space = space
        self.image = image
        self.monotonicNanos = monotonicNanos
        self.window = window
    }
}
