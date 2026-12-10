import CoreGraphics
import Foundation
import ScreenPinApplication
import ScreenPinCore

/// Owns immutable rasters and charges their physical storage once, regardless of lease count.
public actor ImagePipeline: RasterPort {
    private struct Entry {
        let storage: RasterStorage
        var leaseCount: Int
    }

    private let byteLimit: UInt64
    private var reserves: [LeaseID: ByteReservation] = [:]
    private var rasters: [RasterID: Entry] = [:]
    private var leases: [LeaseID: RasterLease] = [:]
    private var closedOwners: Set<LeaseOwner> = []
    private(set) var chargedBytes: UInt64 = 0

    public init() { byteLimit = Limits.rasterBudgetBytes }

    init(byteLimit: UInt64) { self.byteLimit = byteLimit }

    /// Copies the input into a distinct, budgeted raster with canonical RGBA8 rows.
    public func importImage(_ image: CGImage, owner: LeaseOwner) throws(ScreenPinError)
        -> RasterLease
    {
        let size = try PixelSize(width: image.width, height: image.height)
        let bytesPerRow = size.width * 4
        let reserved = try reserveBytes(UInt64(bytesPerRow * size.height), owner: owner)
        do throws(ScreenPinError) {
            let bytes = try RasterStorage.copyPixels(from: image, bytesPerRow: bytesPerRow)
            return try adoptRGBA8(
                bytes,
                size: size,
                bytesPerRow: bytesPerRow,
                reservation: reserved
            )
        } catch {
            release(reserved.leaseID)
            throw error
        }
    }

    /// Creates a new source raster containing only the requested integral top-left rectangle.
    public func crop(_ source: RasterLease, to rect: PixelRect, owner: LeaseOwner)
        throws(ScreenPinError) -> RasterLease
    {
        let image = try presentationCGImage(source)
        let bounds = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        let canvas = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard bounds.integral == bounds, canvas.contains(bounds),
            let cropped = image.cropping(to: bounds)
        else { throw ScreenPinError(.invalidInput, operation: "cropRaster") }
        return try importImage(cropped, owner: owner)
    }

    /// Holds budget before the producer creates a buffer.
    public func reserveBytes(_ count: UInt64, owner: LeaseOwner) throws(ScreenPinError)
        -> ByteReservation
    {
        try requireOpen(owner, operation: "reserveRasterBytes")
        guard count > 0 else {
            throw ScreenPinError(.invalidInput, operation: "reserveRasterBytes")
        }
        guard count <= byteLimit - chargedBytes else {
            throw ScreenPinError(.resourceLimit, operation: "reserveRasterBytes")
        }
        let reservation = ByteReservation(leaseID: LeaseID(), byteCount: count, owner: owner)
        reserves[reservation.leaseID] = reservation
        chargedBytes += count
        return reservation
    }

    /// Adopts rows of pre-multiplied RGBA8. On failure the caller still owns the reservation.
    public func adoptRGBA8(
        _ bytes: Data,
        size: PixelSize,
        bytesPerRow: Int,
        reservation: ByteReservation
    ) throws(ScreenPinError) -> RasterLease {
        try requireOpen(reservation.owner, operation: "adoptRaster")
        guard reserves[reservation.leaseID] == reservation,
            UInt64(bytes.count) == reservation.byteCount
        else { throw ScreenPinError(.invalidInput, operation: "adoptRaster") }
        let storage = try RasterStorage(size: size, bytesPerRow: bytesPerRow, data: bytes)
        let id = RasterID()
        let lease = RasterLease(
            leaseID: LeaseID(),
            rasterID: id,
            size: storage.size,
            byteCount: storage.byteCount,
            owner: reservation.owner
        )
        reserves.removeValue(forKey: reservation.leaseID)
        rasters[id] = Entry(storage: storage, leaseCount: 1)
        leases[lease.leaseID] = lease
        return lease
    }

    public func retain(_ leaseID: LeaseID, owner: LeaseOwner) throws(ScreenPinError) -> RasterLease
    {
        try requireOpen(owner, operation: "retainRaster")
        guard let source = leases[leaseID], rasters[source.rasterID] != nil else {
            throw ScreenPinError(.notFound, operation: "retainRaster")
        }
        let lease = RasterLease(
            leaseID: LeaseID(),
            rasterID: source.rasterID,
            size: source.size,
            byteCount: source.byteCount,
            owner: owner
        )
        rasters[source.rasterID]?.leaseCount += 1
        leases[lease.leaseID] = lease
        return lease
    }

    public func release(_ leaseID: LeaseID) {
        if let reserved = reserves.removeValue(forKey: leaseID) {
            chargedBytes -= reserved.byteCount
            return
        }
        guard let lease = leases.removeValue(forKey: leaseID), var entry = rasters[lease.rasterID]
        else { return }
        entry.leaseCount -= 1
        if entry.leaseCount == 0 {
            rasters.removeValue(forKey: lease.rasterID)
            chargedBytes -= entry.storage.byteCount
        } else {
            rasters[lease.rasterID] = entry
        }
    }

    public func releaseAll(owner: LeaseOwner) {
        guard closedOwners.insert(owner).inserted else { return }
        let ownedLeases = leases.values.filter { $0.owner == owner }
        for lease in ownedLeases { release(lease.leaseID) }
        // The producer may still hold a buffer. Its reservation remains charged until explicit release.
    }

    /// Borrows a read-only image. Callers keep the input lease alive until they drop the image.
    public func presentationCGImage(_ lease: RasterLease) throws(ScreenPinError) -> CGImage {
        try requireOpen(lease.owner, operation: "presentRaster")
        guard leases[lease.leaseID] == lease, let entry = rasters[lease.rasterID] else {
            throw ScreenPinError(.notFound, operation: "presentRaster")
        }
        return entry.storage.image
    }

    private func requireOpen(_ owner: LeaseOwner, operation: String) throws(ScreenPinError) {
        guard !Task.isCancelled, !closedOwners.contains(owner) else {
            throw ScreenPinError(.cancelled, operation: operation)
        }
    }
}
