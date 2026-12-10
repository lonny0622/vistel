import Foundation
import ScreenPinCore
import Testing

@testable import ScreenPinImaging

@Test func pngRoundTripPreservesAlphaAndJPEGRendersAWhiteBackground() async throws {
    let pipeline = ImagePipeline(byteLimit: 4096)
    let owner = LeaseOwner.operation(OperationID())
    let size = try PixelSize(width: 2, height: 2)
    let clear = Data(count: 16)
    let held = try await pipeline.reserveBytes(16, owner: owner)
    let source = try await pipeline.adoptRGBA8(clear, size: size, bytesPerRow: 8, reservation: held)
    let png = try await pipeline.encode(source, format: .png, owner: owner)
    #expect(png.bytes.starts(with: [137, 80, 78, 71]))
    #expect(await pipeline.chargedBytes == 16 + UInt64(png.bytes.count))
    let pngPixels = try await pipeline.decode(.external(png.bytes), owner: owner)
    let pngImage = try await pipeline.presentationCGImage(pngPixels)
    #expect(try #require(pngImage.dataProvider?.data) as Data == clear)
    let jpeg = try await pipeline.encode(source, format: .jpeg(quality: 0.9), owner: owner)
    #expect(jpeg.bytes.starts(with: [255, 216, 255]))
    let jpegPixels = try await pipeline.decode(.external(jpeg.bytes), owner: owner)
    let jpegImage = try await pipeline.presentationCGImage(jpegPixels)
    let white = try #require(jpegImage.dataProvider?.data) as Data
    #expect(white.count == 16 && white.allSatisfy { $0 >= 254 })
    #expect(jpegPixels.size == size && pngPixels.size == size)
    await pipeline.releaseAll(owner: owner)
    #expect(await pipeline.chargedBytes == 0)
}

@Test func malformedOversizedAndUnreservedInputsFailWithoutLeakingBudget() async throws {
    let pipeline = ImagePipeline(byteLimit: 4096)
    let owner = LeaseOwner.operation(OperationID())
    let invalid = await #expect(throws: ScreenPinError.self) {
        try await pipeline.decode(.external(Data([0, 1, 2])), owner: owner)
    }
    #expect(invalid?.code == .corruptData)

    // A complete PNG with a single row 60,001 px wide, one pixel over the metadata limit.
    let oversized = try #require(
        Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAA6mEAAAABCAAAAAAuA2QGAAAAUUlEQVR4nO3BMQEAAADCoPVPbQ0PoA"
                + "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADeDOpiAAG2UcEVAAAAAElFTkSuQmCC"
        )
    )
    let oversizedError = await #expect(throws: ScreenPinError.self) {
        try await pipeline.decode(.external(oversized), owner: owner)
    }
    #expect(oversizedError?.code == .resourceLimit)
    #expect(oversizedError?.operation == "pixelSize")
    let reservation = try await pipeline.reserveBytes(2, owner: owner)
    let uncovered = await #expect(throws: ScreenPinError.self) {
        try await pipeline.decode(.reserved(Data([0, 1, 2]), reservation), owner: owner)
    }
    #expect(uncovered?.code == .invalidInput)
    #expect(await pipeline.chargedBytes == 2)
    await pipeline.release(reservation.leaseID)
    #expect(await pipeline.chargedBytes == 0)
}

@Test func encoderRejectsOutputThatCannotFitTheSharedBudget() async throws {
    let pipeline = ImagePipeline(byteLimit: 64)
    let owner = LeaseOwner.operation(OperationID())
    let held = try await pipeline.reserveBytes(16, owner: owner)
    let source = try await pipeline.adoptRGBA8(
        Data(count: 16),
        size: PixelSize(width: 2, height: 2),
        bytesPerRow: 8,
        reservation: held
    )
    let encoded = await #expect(throws: ScreenPinError.self) {
        try await pipeline.encode(source, format: .png, owner: owner)
    }
    #expect(encoded?.code == .resourceLimit)
    #expect(await pipeline.chargedBytes == 16)
    await pipeline.releaseAll(owner: owner)
    #expect(await pipeline.chargedBytes == 0)
}
