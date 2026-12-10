import Foundation
import ScreenPinApplication
import ScreenPinCore
import Testing

@testable import ScreenPinImaging

@Test func borrowedRasterSurvivesIndependentOwnerClosure() async throws {
    let pipeline = ImagePipeline(byteLimit: 16)
    let firstOwner = LeaseOwner.operation(OperationID())
    let secondOwner = LeaseOwner.view(ViewTokenID())
    let size = try PixelSize(width: 2, height: 2)
    let bytes = Data([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 0, 0, 0, 0])
    let held = try await pipeline.reserveBytes(16, owner: firstOwner)
    let first = try await pipeline.adoptRGBA8(bytes, size: size, bytesPerRow: 8, reservation: held)
    await pipeline.release(held.leaseID)
    let second = try await pipeline.retain(first.leaseID, owner: secondOwner)
    #expect(second.leaseID != first.leaseID)
    #expect(second.rasterID == first.rasterID)
    #expect(await pipeline.chargedBytes == 16)
    await pipeline.releaseAll(owner: firstOwner)
    do {
        let image = try await pipeline.presentationCGImage(second)
        let pixels = try #require(image.dataProvider?.data)
        #expect(image.width == 2 && image.height == 2)
        #expect(pixels as Data == bytes)
    }
    await pipeline.release(second.leaseID)
    await pipeline.release(second.leaseID)
    #expect(await pipeline.chargedBytes == 0)
}

@Test func closingOwnerRejectsLateImportAndKeepsProducerReservationCharged() async throws {
    let pipeline = ImagePipeline(byteLimit: 16)
    let producer = LeaseOwner.operation(OperationID())
    let sibling = LeaseOwner.operation(OperationID())
    let size = try PixelSize(width: 2, height: 2)
    let held = try await pipeline.reserveBytes(16, owner: producer)
    await pipeline.releaseAll(owner: producer)
    await pipeline.releaseAll(owner: producer)
    let late = await #expect(throws: ScreenPinError.self) {
        try await pipeline.adoptRGBA8(
            Data(count: 16),
            size: size,
            bytesPerRow: 8,
            reservation: held
        )
    }
    #expect(late?.code == .cancelled)
    let over = await #expect(throws: ScreenPinError.self) {
        try await pipeline.reserveBytes(1, owner: sibling)
    }
    #expect(over?.code == .resourceLimit)
    await pipeline.release(held.leaseID)
    let retried = try await pipeline.reserveBytes(16, owner: sibling)
    let reopened = await #expect(throws: ScreenPinError.self) {
        try await pipeline.reserveBytes(1, owner: producer)
    }
    #expect(reopened?.code == .cancelled)
    await pipeline.release(retried.leaseID)
    #expect(await pipeline.chargedBytes == 0)
}

@Test func invalidImportLeavesReservationAvailableForRetry() async throws {
    let pipeline = ImagePipeline(byteLimit: 16)
    let size = try PixelSize(width: 2, height: 2)
    let held = try await pipeline.reserveBytes(16, owner: .operation(OperationID()))
    let invalid = await #expect(throws: ScreenPinError.self) {
        try await pipeline.adoptRGBA8(
            Data(count: 15),
            size: size,
            bytesPerRow: 8,
            reservation: held
        )
    }
    #expect(invalid?.code == .invalidInput)
    #expect(await pipeline.chargedBytes == 16)
    let valid = try await pipeline.adoptRGBA8(
        Data(count: 16),
        size: size,
        bytesPerRow: 8,
        reservation: held
    )
    #expect(valid.byteCount == 16)
    await pipeline.release(valid.leaseID)
    #expect(await pipeline.chargedBytes == 0)
}

@Test func documentCheckoutRetainsARealRasterUntilItsOwnRelease() async throws {
    let pipeline = ImagePipeline(byteLimit: 16)
    let documentStore = DocumentStore(raster: pipeline)
    let size = try PixelSize(width: 2, height: 2)
    let reserved = try await pipeline.reserveBytes(16, owner: .operation(OperationID()))
    let input = try await pipeline.adoptRGBA8(
        Data(count: 16),
        size: size,
        bytesPerRow: 8,
        reservation: reserved
    )
    let document = try await documentStore.create(image: input, origin: .clipboard)
    await pipeline.releaseAll(owner: input.owner)
    let checkout = try await documentStore.checkout(
        document.documentID,
        owner: .operation(OperationID())
    )
    await documentStore.closeView(document.initialView)
    #expect(checkout.snapshot.id == document.documentID)
    #expect(checkout.source.rasterID == input.rasterID)
    #expect(await pipeline.chargedBytes == 16)
    await pipeline.release(checkout.source.leaseID)
    #expect(await pipeline.chargedBytes == 0)
    let stale = await #expect(throws: ScreenPinError.self) {
        try await pipeline.presentationCGImage(checkout.source)
    }
    #expect(stale?.code == .notFound)
}
