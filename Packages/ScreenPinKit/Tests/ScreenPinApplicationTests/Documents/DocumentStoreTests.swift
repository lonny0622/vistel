import ScreenPinApplication
import ScreenPinCore
import Testing

@Test func documentClosesAfterLastViewWhileCheckoutKeepsPixels() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    let document = try await store.create(image: raster.source, origin: .clipboard)
    let secondView = try await store.openView(of: document.documentID)
    let checkoutOwner = LeaseOwner.operation(OperationID())
    let checkout = try await store.checkout(document.documentID, owner: checkoutOwner)
    #expect(checkout.snapshot.contentRevision == 1)
    #expect(checkout.snapshot.crop == PixelRect(size: raster.source.size))
    #expect(checkout.source.owner == checkoutOwner)
    #expect(checkout.source.leaseID != raster.source.leaseID)
    await store.closeView(ViewToken(documentID: document.documentID))
    await store.closeView(document.initialView)
    await store.closeView(document.initialView)
    #expect(try await store.snapshot(document.documentID).source == raster.source.rasterID)
    await store.closeView(secondView)
    let closed = await #expect(throws: ScreenPinError.self) {
        try await store.openView(of: document.documentID)
    }
    #expect(closed?.code == .notFound)
    #expect(await raster.activeLeaseIDs == [raster.source.leaseID, checkout.source.leaseID])
    await raster.release(checkout.source.leaseID)
    await raster.release(raster.source.leaseID)
    #expect(await raster.activeLeaseIDs.isEmpty)
}

@Test func lastViewCloseDiscardsCheckoutThatReturnsLate() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    let document = try await store.create(image: raster.source, origin: .screenshot)
    await raster.pauseNextRetain()
    let checkout = Task {
        try await store.checkout(document.documentID, owner: .operation(OperationID()))
    }
    await raster.waitForPausedRetain()
    await store.closeView(document.initialView)
    await raster.resumeRetain()
    let failure = await #expect(throws: ScreenPinError.self) { try await checkout.value }
    #expect(failure?.code == .cancelled)
    #expect(await raster.activeLeaseIDs == [raster.source.leaseID])
}

@Test func cancelledCreateReleasesSourceAndKeepsOriginalOwner() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    await raster.pauseNextRetain()
    let creation = Task { try await store.create(image: raster.source, origin: .clipboard) }
    await raster.waitForPausedRetain()
    creation.cancel()
    await raster.resumeRetain()
    let failure = await #expect(throws: ScreenPinError.self) { try await creation.value }
    #expect(failure?.code == .cancelled)
    #expect(await raster.activeLeaseIDs == [raster.source.leaseID])
    let retry = try await store.create(image: raster.source, origin: .clipboard)
    await store.closeView(retry.initialView)
    #expect(await raster.activeLeaseIDs == [raster.source.leaseID])
}

private actor DocumentTestRaster: RasterPort {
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
