import ScreenPinApplication
import ScreenPinCore

actor DocumentTestRaster: RasterPort {
    let source: RasterLease
    private var leases: [LeaseID: RasterLease]
    private var suspendsNextRetain = false
    private var suspended: CheckedContinuation<Void, Never>?
    private var observer: CheckedContinuation<Void, Never>?

    var activeLeaseIDs: Set<LeaseID> { Set(leases.keys) }

    init() throws {
        source = RasterLease(
            leaseID: LeaseID(),
            rasterID: RasterID(),
            size: try PixelSize(width: 2, height: 2),
            byteCount: 16,
            owner: .operation(OperationID())
        )
        leases = [source.leaseID: source]
    }

    func reserveBytes(_ count: UInt64, owner: LeaseOwner) throws(ScreenPinError) -> ByteReservation
    { throw ScreenPinError(.unsupported, operation: "testReservation") }

    func openDocument(_ id: DocumentID, source: LeaseID) async throws(ScreenPinError) -> RasterLease
    { try await retain(source, owner: .document(id)) }

    func retain(_ leaseID: LeaseID, owner: LeaseOwner) async throws(ScreenPinError) -> RasterLease {
        guard let lease = leases[leaseID] else {
            throw ScreenPinError(.notFound, operation: "testRetain")
        }
        let retained = RasterLease(
            leaseID: LeaseID(),
            rasterID: lease.rasterID,
            size: lease.size,
            byteCount: lease.byteCount,
            owner: owner
        )
        leases[retained.leaseID] = retained
        if suspendsNextRetain {
            suspendsNextRetain = false
            await withCheckedContinuation { continuation in
                suspended = continuation
                observer?.resume()
                observer = nil
            }
        }
        return retained
    }

    func release(_ leaseID: LeaseID) { leases.removeValue(forKey: leaseID) }

    func releaseAll(owner: LeaseOwner) { leases = leases.filter { $0.value.owner != owner } }

    func createRaster(size: PixelSize, owner: LeaseOwner) -> RasterLease {
        let value = RasterLease(
            leaseID: LeaseID(),
            rasterID: RasterID(),
            size: size,
            byteCount: UInt64(size.pixelCount * 4),
            owner: owner
        )
        leases[value.leaseID] = value
        return value
    }

    func pauseNextRetain() { suspendsNextRetain = true }

    func waitForPausedRetain() async {
        guard suspended == nil else { return }
        await withCheckedContinuation { observer = $0 }
    }

    func resumeRetain() {
        suspended?.resume()
        suspended = nil
    }
}
