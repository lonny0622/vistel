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

@Test func invalidEditLeavesCropRevisionAndUndoHistoryUntouched() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    let document = try await store.create(image: raster.source, origin: .clipboard)
    let id = document.documentID
    let original = try await store.snapshot(id)
    let valid = try PixelRect(x: 1, y: 0, width: 1, height: 2)
    let outside = try PixelRect(x: 1, y: 0, width: 2, height: 2)
    let failed = EditTransaction(
        actionID: ActionID(),
        expectedRevision: 1,
        mutations: [.setCrop(valid), .setCrop(outside)]
    )
    let error = await #expect(throws: ScreenPinError.self) { try await store.apply(failed, to: id) }
    #expect(error?.code == .invalidInput)
    #expect(try await store.snapshot(id) == original)
    let undo = await #expect(throws: ScreenPinError.self) {
        try await store.undo(id, actionID: ActionID(), expectedRevision: 1)
    }
    #expect(undo?.code == .notFound)
    await store.closeView(document.initialView)
}

@Test func conflictingAndStaleActionsLeaveTheCommittedCropUntouched() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    let document = try await store.create(image: raster.source, origin: .screenshot)
    let id = document.documentID
    let originalCrop = PixelRect(size: raster.source.size)
    let crop = try PixelRect(x: 1, y: 0, width: 1, height: 2)
    let first = EditTransaction(
        actionID: ActionID(),
        expectedRevision: 1,
        mutations: [.setCrop(crop)]
    )
    let edited = try await store.apply(first, to: id)
    #expect(edited.contentRevision == 2 && edited.crop == crop)
    let conflicting = EditTransaction(
        actionID: first.actionID,
        expectedRevision: 1,
        mutations: [.setCrop(originalCrop)]
    )
    let collision = await #expect(throws: ScreenPinError.self) {
        try await store.apply(conflicting, to: id)
    }
    #expect(collision?.code == .invalidInput)
    let stale = EditTransaction(
        actionID: ActionID(),
        expectedRevision: 1,
        mutations: [.setCrop(originalCrop)]
    )
    let outdated = await #expect(throws: ScreenPinError.self) {
        try await store.apply(stale, to: id)
    }
    #expect(outdated?.code == .staleRevision)
    #expect(try await store.snapshot(id) == edited)
    await store.closeView(document.initialView)
}

@Test func actionReceiptsAndUndoRedoPreserveMonotonicRevisions() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    let document = try await store.create(image: raster.source, origin: .screenshot)
    let id = document.documentID
    let originalCrop = PixelRect(size: raster.source.size)
    let crop = try PixelRect(x: 1, y: 0, width: 1, height: 2)
    let first = EditTransaction(
        actionID: ActionID(),
        expectedRevision: 1,
        mutations: [.setCrop(crop)]
    )
    let edited = try await store.apply(first, to: id)
    let undoID = ActionID()
    let undone = try await store.undo(id, actionID: undoID, expectedRevision: 2)
    #expect(undone.contentRevision == 3 && undone.crop == originalCrop)
    #expect(try await store.apply(first, to: id) == edited)
    #expect(try await store.snapshot(id) == undone)
    let redone = try await store.redo(id, actionID: ActionID(), expectedRevision: 3)
    #expect(redone.contentRevision == 4 && redone.crop == crop)
    #expect(try await store.undo(id, actionID: undoID, expectedRevision: 2) == undone)
    _ = try await store.undo(id, actionID: ActionID(), expectedRevision: 4)
    let replacement = EditTransaction(
        actionID: ActionID(),
        expectedRevision: 5,
        mutations: [.setCrop(crop)]
    )
    _ = try await store.apply(replacement, to: id)
    let missing = await #expect(throws: ScreenPinError.self) {
        try await store.redo(id, actionID: ActionID(), expectedRevision: 6)
    }
    #expect(missing?.code == .notFound)
    await store.closeView(document.initialView)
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
