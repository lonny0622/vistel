import Foundation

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

    public init(
        token: SessionToken,
        space: CaptureSpace,
        image: RasterLease,
        monotonicNanos: UInt64
    ) {
        id = CaptureSnapshotID()
        self.token = token
        self.space = space
        self.image = image
        self.monotonicNanos = monotonicNanos
    }
}
