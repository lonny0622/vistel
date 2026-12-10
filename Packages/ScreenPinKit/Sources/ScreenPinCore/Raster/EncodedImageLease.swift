import Foundation

public enum ImageFormat: Sendable, Equatable {
    case png
    case jpeg(quality: Double)
}

public enum EncodedInput: Sendable {
    case external(Data)
    case reserved(Data, ByteReservation)
}

/// Encoded data is charged to the raster budget until its caller releases the lease ID.
public struct EncodedImageLease: Sendable {
    public let leaseID: LeaseID
    public let format: ImageFormat
    public let size: PixelSize
    public let bytes: Data
    public let owner: LeaseOwner

    public init(
        leaseID: LeaseID,
        format: ImageFormat,
        size: PixelSize,
        bytes: Data,
        owner: LeaseOwner
    ) {
        self.leaseID = leaseID
        self.format = format
        self.size = size
        self.bytes = bytes
        self.owner = owner
    }
}
