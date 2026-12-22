import Foundation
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
