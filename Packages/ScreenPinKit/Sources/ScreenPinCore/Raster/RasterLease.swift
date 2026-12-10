public enum LeaseOwner: Hashable, Sendable {
    case session(SessionToken)
    case document(DocumentID)
    case operation(OperationID)
    case view(ViewTokenID)
}

/// A reference to immutable sRGB RGBA8 pixels, released by the named owner.
public struct RasterLease: Sendable, Equatable {
    public let leaseID: LeaseID
    public let rasterID: RasterID
    public let size: PixelSize
    public let byteCount: UInt64
    public let owner: LeaseOwner

    public init(
        leaseID: LeaseID,
        rasterID: RasterID,
        size: PixelSize,
        byteCount: UInt64,
        owner: LeaseOwner
    ) {
        self.leaseID = leaseID
        self.rasterID = rasterID
        self.size = size
        self.byteCount = byteCount
        self.owner = owner
    }
}

/// A budget charge held until converted to a raster or explicitly released.
public struct ByteReservation: Sendable, Equatable {
    public let leaseID: LeaseID
    public let byteCount: UInt64
    public let owner: LeaseOwner

    public init(leaseID: LeaseID, byteCount: UInt64, owner: LeaseOwner) {
        self.leaseID = leaseID
        self.byteCount = byteCount
        self.owner = owner
    }
}
