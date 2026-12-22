import Foundation
import ScreenPinApplication
import ScreenPinCore
import Testing

@testable import ScreenPinImaging
@testable import ScreenPinMacPlatform

struct RecoveryFixture {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let images = ImagePipeline()
    let store: PinRecoveryStore
    let documents: DocumentStore
    let owner = LeaseOwner.operation(OperationID())
    let source: RasterLease

    init(enabled: Bool = true) async throws {
        store = PinRecoveryStore(root: root, images: images)
        documents = DocumentStore(raster: images)
        var draft = SettingsDraft()
        draft.pin.restorePinsOnLaunch = enabled
        try JSONSettingsStore(paths: ApplicationDataPaths(root: root)).save(
            SettingsV1(validating: draft, generation: 1)
        )
        let charge = try await images.reserveBytes(256, owner: owner)
        source = try await images.adoptRGBA8(
            Data(repeating: 255, count: 256),
            size: PixelSize(width: 8, height: 8),
            bytesPerRow: 32,
            reservation: charge
        )
    }

    func remove() {
        do { try FileManager.default.removeItem(at: root) } catch { Issue.record(error) }
    }

    func pin() async throws -> PersistedPinV1 {
        let handle = try await documents.create(image: source, origin: .screenshot)
        let crop = try PixelRect(x: 1, y: 2, width: 4, height: 4)
        let change = EditTransaction(
            actionID: ActionID(),
            expectedRevision: 1,
            mutations: [.setCrop(crop), .add(Annotation(kind: .mosaic(rect: crop, blockSize: 4)))]
        )
        _ = try await documents.apply(change, to: handle.documentID)
        let state = try PinState(
            id: PinID(),
            documentID: handle.documentID,
            windowFrame: ScreenRect(x: -100, y: 30, width: 500, height: 400),
            viewport: Viewport(zoom: 2, panX: 4, panY: 8)
        )
        let builder = RecoverySnapshotBuilder(documents: documents, images: images, store: store)
        let result = try await builder.snapshot(state, generation: 1)
        await documents.closeView(handle.initialView)
        return result
    }
}

@Test func recoverySnapshotRoundTripAndDeduplication() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let pin = try await fixture.pin()
    let other = try await fixture.pin()
    #expect(pin.document.blob == other.document.blob)
    #expect(pin.document.contentRevision == 2 && pin.document.annotations.count == 1)
    #expect(pin.viewport.zoom == 2 && pin.document.crop.width == 4)
    let data = try JSONEncoder().encode(pin)
    #expect(try JSONDecoder().decode(PersistedPinV1.self, from: data) == pin)
    let json = String(decoding: data, as: UTF8.self)
    for excluded in ["rasterID", "history", "undo", "redo", "origin", "sourceSize"] {
        #expect(!json.contains(excluded))
    }
    let result = try await fixture.store.readBlob(pin.document.blob, owner: fixture.owner)
    let bytes = try await fixture.images.storage(for: result).rows
    #expect(bytes == Data(repeating: 255, count: 256))
    await fixture.images.release(result.leaseID)
    #expect(await fixture.images.activeLeaseCount == 1)
}

@Test func recoveryBlobRejectsCorruptPathSizeHashAndLength() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let ref = try await fixture.pin().document.blob
    let url = fixture.root.appending(path: "Recovery/blobs").appending(path: ref.name)
    let data = try Data(contentsOf: url)
    let json = String(decoding: try JSONEncoder().encode(ref), as: UTF8.self)
    let forged = Data(json.replacingOccurrences(of: ref.name, with: "../image.png").utf8)
    #expect(throws: ScreenPinError.self) { try JSONDecoder().decode(BlobRef.self, from: forged) }
    let wrong = try BlobRef(
        sha256: ref.sha256,
        size: PixelSize(width: 5, height: 8),
        byteLength: ref.byteLength
    )
    await #expect(throws: ScreenPinError.self) {
        try await fixture.store.readBlob(wrong, owner: fixture.owner)
    }
    var changed = data
    changed[12] ^= 1
    for bytes in [changed, data.dropLast()] {
        try bytes.write(to: url)
        await #expect(throws: ScreenPinError.self) {
            try await fixture.store.readBlob(ref, owner: fixture.owner)
        }
    }
    #expect(await fixture.images.activeLeaseCount == 1)
}

@Test func recoveryBlobEnforcesEnabledGenerationAndLivePNG() async throws {
    for enabled in [false, true] {
        let fixture = try await RecoveryFixture(enabled: enabled)
        defer { fixture.remove() }
        let store = fixture.store
        let png = try await fixture.images.encode(
            fixture.source,
            format: .png,
            owner: fixture.owner
        )
        let jpeg = try await fixture.images.encode(
            fixture.source,
            format: .jpeg(quality: 1),
            owner: fixture.owner
        )
        await #expect(throws: ScreenPinError.self) {
            try await store.writeBlob(jpeg, generation: 1)
        }
        await #expect(throws: ScreenPinError.self) {
            try await store.writeBlob(png, generation: enabled ? 2 : 1)
        }
        await fixture.images.release(png.leaseID)
        await #expect(throws: ScreenPinError.self) { try await store.writeBlob(png, generation: 1) }
        #expect(
            !FileManager.default.fileExists(atPath: fixture.root.appending(path: "Recovery").path)
        )
    }
}

@Test func recoveryMemoryExhaustionDoesNotLoseDocumentOrLeakReservations() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let pin = try await fixture.pin()
    try await fixture.store.commit([pin])
    let charge = try await fixture.images.reserveBytes(
        Limits.rasterBudgetBytes - 256,
        owner: fixture.owner
    )
    let ref = pin.document.blob
    do {
        _ = try await fixture.store.readBlob(ref, owner: fixture.owner)
        Issue.record("Expected memory limit")
    } catch { #expect(error.code == .resourceLimit) }
    #expect(await fixture.images.activeLeaseCount == 2)
    await fixture.images.release(charge.leaseID)
    let restored = try await fixture.store.readBlob(ref, owner: fixture.owner)
    await fixture.images.release(restored.leaseID)
    #expect(await fixture.images.activeLeaseCount == 1)
    #expect(await fixture.images.chargedBytes == 256)
}

@Test func recoveryQuotaCountsLogicalBytesAndAllowsReuseAtLimit() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let store = fixture.store
    let png = try await fixture.images.encode(fixture.source, format: .png, owner: fixture.owner)
    let directory = fixture.root.appending(path: "Recovery/blobs")
    let file = directory.appending(path: String(repeating: "0", count: 64) + ".png")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try Data().write(to: file)
    let handle = try FileHandle(forWritingTo: file)
    let remaining = Limits.maxRecoveryBytes - UInt64(png.bytes.count)
    try handle.truncate(atOffset: remaining + 1)
    do {
        _ = try await store.writeBlob(png, generation: 1)
        Issue.record("One byte over quota must be rejected")
    } catch {
        #expect(error.code == .resourceLimit)
        #expect(error.operation == "recoveryCapacity")
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).count == 1)
    #expect(await fixture.images.isActive(png))
    try handle.truncate(atOffset: remaining)
    try handle.close()
    let ref = try await store.writeBlob(png, generation: 1)
    #expect(try await store.writeBlob(png, generation: 1) == ref)
    await fixture.images.release(png.leaseID)
    #expect(await fixture.images.activeLeaseCount == 1)
}
