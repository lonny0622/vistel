import Foundation
import ScreenPinApplication
import ScreenPinCore
import Testing

@testable import ScreenPinImaging

@Test func imageCapacityValidatesPixelEdgeAndEncodedLimitsBeforeAllocation() throws {
    #expect(try PixelSize(width: 8000, height: 5000).pixelCount == 40_000_000)
    #expect(try PixelSize(width: 60000, height: 1).width == 60000)
    let area = #expect(throws: ScreenPinError.self) { try PixelSize(width: 8000, height: 5001) }
    let edge = #expect(throws: ScreenPinError.self) { try PixelSize(width: 60001, height: 1) }
    #expect(area?.code == .resourceLimit && edge?.code == .resourceLimit)
    let maximum = 192 * 1024 * 1024
    try ImageCodec.validateInputSize(maximum)
    let encoded = #expect(throws: ScreenPinError.self) {
        try ImageCodec.validateInputSize(maximum + 1)
    }
    #expect(encoded?.code == .resourceLimit)
}

@Test func imageCapacityTracksRawAndEncodedReservations() async throws {
    let images = ImagePipeline()
    let owner = LeaseOwner.operation(OperationID())
    let budget: UInt64 = 512 * 1024 * 1024
    let source = try await images.reserveBytes(160_000_000, owner: owner)
    let first = try await images.reserveBytes(160_000_000, owner: owner)
    let second = try await images.reserveBytes(160_000_000, owner: owner)
    let remainder = try await images.reserveBytes(budget - 480_000_000, owner: owner)
    #expect(await images.chargedBytes == budget)
    let overflow = await #expect(throws: ScreenPinError.self) {
        try await images.reserveBytes(1, owner: owner)
    }
    #expect(overflow?.code == .resourceLimit)
    #expect(await images.activeLeaseCount == 4)
    for charge in [source, first, second, remainder] { await images.release(charge.leaseID) }
    #expect(await images.chargedBytes == 0)
    #expect(await images.activeLeaseCount == 0)
}

/// Run separately with SNAPRILL_ENCODING_TRIAL=1 to avoid measuring concurrent test suites.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SNAPRILL_ENCODING_TRIAL"] == "1"))
func previewLatencyDuringPNGEncoding() async throws {
    let images = ImagePipeline()
    let owner = LeaseOwner.operation(OperationID())
    let size = try PixelSize(width: 4000, height: 3000)
    let charge = try await images.reserveBytes(UInt64(size.pixelCount * 4), owner: owner)
    let input = try await images.adoptRGBA8(
        Data(repeating: 255, count: size.pixelCount * 4),
        size: size,
        bytesPerRow: size.width * 4,
        reservation: charge
    )
    let documents = DocumentStore(raster: images)
    let crop = try PixelRect(x: 0, y: 0, width: 640, height: 480)
    let small = try await images.crop(input, to: crop, owner: owner)
    let handle = try await documents.create(image: small, origin: .screenshot)
    let read = try await documents.checkout(handle.documentID, owner: owner)
    for _ in 0..<7 {
        let start = ContinuousClock.now
        let encoding = Task { try await images.encode(input, format: .png, owner: owner) }
        try await Task.sleep(for: .milliseconds(20))
        let before = ContinuousClock.now
        let preview = try await images.render(
            read,
            purpose: .preview(maxLongEdge: 320),
            owner: owner
        )
        let latency = before.duration(to: .now)
        let png = try await encoding.value
        print("encodingTrial", latency, start.duration(to: .now), png.bytes.count)
        #expect(preview.size.width == 320)
        await images.release(preview.leaseID)
        await images.release(png.leaseID)
    }
    await documents.closeView(handle.initialView)
    await images.releaseAll(owner: owner)
    #expect(await images.chargedBytes == 0)
}

@Test func closedOwnersCollectExpiredIdentitiesWithoutRevivingLateTokens() async throws {
    let images = ImagePipeline()
    let operation = LeaseOwner.operation(OperationID())
    let view = LeaseOwner.view(ViewTokenID())
    let session = SessionID()
    let first = try SessionToken(id: session, generation: 1)
    let document = DocumentID()
    for owner in [operation, view, .session(first), .document(document)] {
        await images.releaseAll(owner: owner)
    }
    for _ in 0..<5000 {
        await images.releaseAll(owner: .operation(OperationID()))
        await images.releaseAll(owner: .view(ViewTokenID()))
        let token = try SessionToken(id: SessionID(), generation: 1)
        await images.releaseAll(owner: .session(token))
    }
    #expect(await images.closedOwnerCount <= 65)
    let restored = DocumentID(rawValue: document.rawValue)
    for owner in [operation, view, .session(first), .document(restored)] {
        let late = await #expect(throws: ScreenPinError.self) {
            try await images.reserveBytes(1, owner: owner)
        }
        #expect(late?.code == .cancelled)
    }
    let second = try SessionToken(id: session, generation: 2)
    let fresh = try await images.reserveBytes(1, owner: .session(second))
    await images.release(fresh.leaseID)
    #expect(await images.chargedBytes == 0)
}

@Test func documentOwnersTrackOnlyOpenDocumentsUnderLoad() async throws {
    let images = ImagePipeline()
    let owner = LeaseOwner.operation(OperationID())
    let budget = try await images.reserveBytes(16, owner: owner)
    let source = try await images.adoptRGBA8(
        Data(count: 16),
        size: PixelSize(width: 2, height: 2),
        bytesPerRow: 8,
        reservation: budget
    )
    let store = DocumentStore(raster: images)
    for _ in 0..<10000 {
        let document = try await store.create(image: source, origin: .screenshot)
        await store.closeView(document.initialView)
    }
    #expect(await images.closedOwnerCount == 0)
    #expect(await images.activeLeaseCount == 1)
    let id = DocumentID()
    await #expect(throws: ScreenPinError.self) {
        try await images.openDocument(id, source: LeaseID())
    }
    #expect(await images.closedOwnerCount == 0)
    await images.release(source.leaseID)
    #expect(await images.chargedBytes == 0)
}

@Test func encoderGrowsOnlyAsOutputArrivesWithinLimit() throws {
    let bytes = try EncodedByteBuffer(capacity: Limits.maxEncodedBytes)
    #expect(bytes.allocated == 0)
    let chunk = Data(repeating: 19, count: 40_000)
    for _ in 0..<3 {
        let written = try chunk.withUnsafeBytes { input in
            bytes.append(try #require(input.baseAddress), count: input.count)
        }
        #expect(written == chunk.count)
    }
    #expect(bytes.allocated < 200_000)
    #expect(try bytes.finish() == chunk + chunk + chunk)
    let small = try EncodedByteBuffer(capacity: 100)
    let rejected = try chunk.withUnsafeBytes { input in
        small.append(try #require(input.baseAddress), count: input.count)
    }
    #expect(rejected == 0 && small.exceededCapacity)
}
