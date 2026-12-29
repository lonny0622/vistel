import Foundation
import ScreenPinApplication
import ScreenPinCore
import Testing

@testable import ScreenPinImaging

@Test func bgraTilePreservesPremultiplicationAndPaddedRows() throws {
    let bytes = Data([
        5, 4, 3, 6, 1, 2, 3, 7, 4, 5, 6, 8, 0, 0, 0, 0, 9, 8, 7, 9, 20, 30, 40, 50, 0, 0, 0, 0, 1,
        1, 1, 1, 3, 2, 1, 3, 255, 0, 2, 255, 11, 9, 7, 12, 2, 2, 2, 2,
    ])
    let source = try RasterStorage(
        size: PixelSize(width: 3, height: 3),
        bytesPerRow: 16,
        data: bytes
    )
    let tile = CGRect(x: 1, y: 1, width: 2, height: 2)
    var target = Data(repeating: 99, count: 24)
    let copied = target.withUnsafeMutableBytes {
        source.copyBGRA(tile: tile, into: $0, bytesPerRow: 12)
    }
    #expect(copied)
    #expect(
        target
            == Data([
                40, 30, 20, 50, 0, 0, 0, 0, 99, 99, 99, 99, 2, 0, 255, 255, 7, 9, 11, 12, 99, 99,
                99, 99,
            ])
    )
    #expect(source.rows == bytes)
}

@Test func bgraTileRejectsInvalidRegionsAndBuffersWithoutWriting() throws {
    let source = try RasterStorage(
        size: PixelSize(width: 2, height: 2),
        bytesPerRow: 8,
        data: Data(repeating: 0, count: 16)
    )
    let full = CGRect(x: 0, y: 0, width: 2, height: 2)
    let invalid: [(CGRect, Int)] = [
        (.zero, 8), (full.offsetBy(dx: -1, dy: 0), 8), (full.offsetBy(dx: 0, dy: 1), 8),
        (CGRect(x: 0.5, y: 0, width: 1, height: 1), 8), (full, 7), (full, 0), (full, 12),
    ]
    for (tile, stride) in invalid {
        var target = Data(repeating: 99, count: 16)
        let copied = target.withUnsafeMutableBytes {
            source.copyBGRA(tile: tile, into: $0, bytesPerRow: stride)
        }
        #expect(!copied)
        #expect(target == Data(repeating: 99, count: 16))
    }
}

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

@Test func previewExportAndOCRRenderTheSameOffOriginCrop() async throws {
    let pipeline = ImagePipeline(byteLimit: 64)
    let store = DocumentStore(raster: pipeline)
    let inputOwner = LeaseOwner.operation(OperationID())
    let renderOwner = LeaseOwner.operation(OperationID())
    let size = try PixelSize(width: 2, height: 2)
    let expectedPixel = Data([0, 255, 0, 255])
    let bytes = Data([255, 0, 0, 255]) + expectedPixel + Data([0, 0, 255, 255]) + expectedPixel
    let held = try await pipeline.reserveBytes(16, owner: inputOwner)
    let input = try await pipeline.adoptRGBA8(bytes, size: size, bytesPerRow: 8, reservation: held)
    let document = try await store.create(image: input, origin: .screenshot)
    await pipeline.releaseAll(owner: inputOwner)
    let crop = try PixelRect(x: 1, y: 0, width: 1, height: 2)
    let edit = EditTransaction(
        actionID: ActionID(),
        expectedRevision: 1,
        mutations: [.setCrop(crop)]
    )
    _ = try await store.apply(edit, to: document.documentID)
    let read = try await store.checkout(document.documentID, owner: renderOwner)
    for purpose: RenderPurpose in [.preview(maxLongEdge: 2), .export, .ocr] {
        let rendered = try await pipeline.render(read, purpose: purpose, owner: renderOwner)
        let image = try await pipeline.presentationCGImage(rendered)
        let output = try #require(image.dataProvider?.data) as Data
        #expect(image.width == 1 && image.height == 2)
        #expect(output == expectedPixel + expectedPixel)
    }
    let preview = try await pipeline.render(
        read,
        purpose: .preview(maxLongEdge: 1),
        owner: renderOwner
    )
    let image = try await pipeline.presentationCGImage(preview)
    #expect(image.width == 1 && image.height == 1)
    #expect(try #require(image.dataProvider?.data) as Data == expectedPixel)
    await pipeline.releaseAll(owner: renderOwner)
    await store.closeView(document.initialView)
    #expect(await pipeline.chargedBytes == 0)
}

@Test func longCaptureKeepsSinglePixelLinesOnCanvasAndInPNG() async throws {
    let pipeline = ImagePipeline()
    let store = DocumentStore(raster: pipeline)
    let owner = LeaseOwner.operation(OperationID())
    let size = try PixelSize(width: 64, height: 3260)
    let row = Data(Array(repeating: [UInt8(0), 0, 0, 255, 255, 255, 255, 255], count: 32).joined())
    var lines = Data()
    for _ in 0..<size.height { lines.append(row) }
    let held = try await pipeline.reserveBytes(UInt64(lines.count), owner: owner)
    let source = try await pipeline.adoptRGBA8(
        lines,
        size: size,
        bytesPerRow: 256,
        reservation: held
    )
    let document = try await store.create(image: source, origin: .scrollCapture)
    let read = try await store.checkout(document.documentID, owner: owner)
    let canvas = try await pipeline.canvasBackground(read, owner: owner)
    let output = try await pipeline.render(read, purpose: .export, owner: owner)
    let png = try await pipeline.encode(output, format: .png, owner: owner)
    let decoded = try await pipeline.decode(.external(png.bytes), owner: owner)
    for raster in [canvas, decoded] {
        #expect(raster.size == size)
        let image = try await pipeline.presentationCGImage(raster)
        let pixels = try #require(image.dataProvider?.data) as Data
        #expect(pixels == lines)
    }
    await store.closeView(document.initialView)
    await pipeline.releaseAll(owner: owner)
    #expect(await pipeline.chargedBytes == 0)
}

@Test func uniformPixelsIgnorePaddingButPreserveEveryChannel() throws {
    let size = try PixelSize(width: 2, height: 2)
    var data = Data(repeating: 255, count: 24)
    data[8] = 0
    #expect(try RasterStorage(size: size, bytesPerRow: 12, data: data).isUniform)
    for offset in [0, 5, 14, 19] {
        data[offset] = 254
        #expect(try !RasterStorage(size: size, bytesPerRow: 12, data: data).isUniform)
        data[offset] = 255
    }
    let single = try PixelSize(width: 1, height: 1)
    #expect(try RasterStorage(size: single, bytesPerRow: 4, data: Data(count: 4)).isUniform)
}
