import ScreenPinCore

/// Ownership operations used by document and capture workflows without accessing SDK pixels.
public protocol RasterPort: Sendable {
    /// The producer holds this charge until it adopts or discards the allocation.
    func reserveBytes(_ count: UInt64, owner: LeaseOwner) async throws(ScreenPinError)
        -> ByteReservation

    /// Returns an independent lease for the caller to release.
    func retain(_ leaseID: LeaseID, owner: LeaseOwner) async throws(ScreenPinError) -> RasterLease

    /// Releases a single lease or reservation; repeated releases have no effect.
    func release(_ leaseID: LeaseID) async

    /// Closes the owner and drops its raster leases. Producers release outstanding reservations.
    func releaseAll(owner: LeaseOwner) async
}
