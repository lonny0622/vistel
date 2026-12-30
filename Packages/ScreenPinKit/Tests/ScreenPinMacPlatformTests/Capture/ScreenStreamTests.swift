import CoreGraphics
import CoreVideo
import Foundation
import ScreenPinCore
import Testing

@testable import ScreenPinImaging
@testable import ScreenPinMacPlatform

@MainActor private final class StreamFixture: StreamDriver {
    let images = ImagePipeline()
    let region: CaptureRegion
    let token: SessionToken
    let image: CGImage
    var sink: AsyncStream<ScreenSample>.Continuation?
    var stops = 0
    var validations = 0
    var denied = false
    var waitForVerify = false
    var awaitingVerify: CheckedContinuation<Void, Never>?

    init() throws {
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 11),
            epoch: 1,
            appKitFrame: try ScreenRect(x: 0, y: 0, width: 10, height: 10),
            pixelSize: try PixelSize(width: 20, height: 20)
        )
        token = try SessionToken(id: SessionID(), generation: 1)
        region = try CaptureRegion(space: space, pixels: PixelRect(x: 2, y: 4, width: 2, height: 2))
        let context = try #require(
            CGContext(
                data: nil,
                width: 2,
                height: 2,
                bitsPerComponent: 8,
                bytesPerRow: 8,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        image = try #require(context.makeImage())
    }

    func start(_ region: CaptureRegion, sink: AsyncStream<ScreenSample>.Continuation)
        async throws(ScreenPinError)
    {
        self.sink = sink
        if denied { throw ScreenPinError(.permissionDenied, operation: "startStream") }
    }

    func validate(_ region: CaptureRegion) throws(ScreenPinError) { validations += 1 }
    func verify(_ region: CaptureRegion) async throws(ScreenPinError) -> CGImage {
        if waitForVerify { await withCheckedContinuation { awaitingVerify = $0 } }
        return image
    }

    func stop() async { stops += 1 }

    func emit(_ content: ScreenSample.Content) { sink?.yield(ScreenSample(content: content)) }

    func open(_ source: ScreenStreamSource, epoch: UInt64 = 1) async throws -> AsyncStream<
        FrameObservation
    > { try await source.startFrames(in: region, token: token, streamEpoch: epoch) }

    func wait(until predicate: @MainActor () async -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            if await predicate() { return }
            await Task.yield()
        }
        throw ScreenPinError(.timeout, operation: "streamTest")
    }
}

@MainActor @Test func screenStreamTransfersOnceAndRejectsOldEpoch() async throws {
    let fixture = try StreamFixture()
    let source = ScreenStreamSource(images: fixture.images, driver: fixture)
    var first = try await fixture.open(source).makeAsyncIterator()
    fixture.emit(.pixels(fixture.image))
    guard case .pixels(let original) = await first.next() else {
        Issue.record("No epoch image")
        return
    }
    let accepted = try await source.accept(original)
    #expect(accepted.image.owner == .session(fixture.token))
    #expect(accepted.image.rasterID == original.image.rasterID)
    #expect(accepted.image.leaseID != original.image.leaseID)
    let duplicate = await #expect(throws: ScreenPinError.self) { try await source.accept(original) }
    #expect(duplicate?.code == .staleRevision)
    await source.stopFrames(fixture.token, streamEpoch: 1)
    #expect(await fixture.images.chargedBytes == 16)
    let old = await #expect(throws: ScreenPinError.self) { try await fixture.open(source) }
    #expect(old?.code == .staleRevision)
    var second = try await fixture.open(source, epoch: 2).makeAsyncIterator()
    await source.stopFrames(fixture.token, streamEpoch: 1)
    fixture.emit(.pixels(fixture.image))
    guard case .pixels(let fresh) = await second.next() else {
        Issue.record("No resumed image")
        return
    }
    #expect(fresh.sequence > accepted.sequence && fresh.streamEpoch == 2)
    #expect(fresh.image.owner != original.image.owner)
    await source.stopFrames(fixture.token, streamEpoch: 2)
    #expect(await fixture.images.activeLeaseCount == 1)
    await fixture.images.release(accepted.image.leaseID)
    #expect(await fixture.images.chargedBytes == 0)
}

@MainActor @Test func screenStreamLatestIdleReleasesOverwrittenPixels() async throws {
    let fixture = try StreamFixture()
    let source = ScreenStreamSource(images: fixture.images, driver: fixture)
    let stream = try await fixture.open(source)
    fixture.emit(.pixels(fixture.image))
    try await fixture.wait { await fixture.images.chargedBytes == 16 }
    fixture.emit(.idle)
    try await fixture.wait { await fixture.images.chargedBytes == 0 }
    var iterator = stream.makeAsyncIterator()
    guard case .idle(let heartbeat) = await iterator.next() else {
        Issue.record("Expected an idle heartbeat")
        return
    }
    #expect(heartbeat.sequence == 2 && heartbeat.space == fixture.region.space)
    await source.stopFrames(fixture.token, streamEpoch: 1)
    #expect(await iterator.next() == nil)
}

@MainActor @Test func screenStreamStopReleasesUnclaimedBufferAndJoinsOnce() async throws {
    let fixture = try StreamFixture()
    let source = ScreenStreamSource(images: fixture.images, driver: fixture)
    let stream = try await fixture.open(source)
    fixture.emit(.pixels(fixture.image))
    try await fixture.wait { await fixture.images.chargedBytes == 16 }
    let stop = Task { await source.stopFrames(fixture.token, streamEpoch: 1) }
    await source.stopFrames(fixture.token, streamEpoch: 1)
    await stop.value
    #expect(fixture.stops == 1)
    #expect(await fixture.images.activeLeaseCount == 0)
    var iterator = stream.makeAsyncIterator()
    if case .pixels(let late) = await iterator.next() {
        let error = await #expect(throws: ScreenPinError.self) { try await source.accept(late) }
        #expect(error?.code == .staleRevision)
    }
    #expect(await fixture.images.chargedBytes == 0)
}

@MainActor @Test func screenStreamConsumerCancellationReleasesUnacceptedFrame() async throws {
    let fixture = try StreamFixture()
    let source = ScreenStreamSource(images: fixture.images, driver: fixture)
    let stream = try await fixture.open(source)
    let consumer = Task { for await _ in stream { withUnsafeCurrentTask { $0?.cancel() } } }
    fixture.emit(.pixels(fixture.image))
    await consumer.value
    try await fixture.wait { await fixture.images.chargedBytes == 0 && fixture.stops == 1 }
    #expect(await fixture.images.activeLeaseCount == 0)
}

@MainActor @Test func screenStreamFailedStartAndInterruptionReleaseEpoch() async throws {
    let fixture = try StreamFixture()
    let source = ScreenStreamSource(images: fixture.images, driver: fixture)
    fixture.denied = true
    let failure = await #expect(throws: ScreenPinError.self) { try await fixture.open(source) }
    #expect(failure?.code == .permissionDenied)
    #expect(fixture.stops == 1)
    fixture.denied = false
    var iterator = try await fixture.open(source, epoch: 2).makeAsyncIterator()
    let error = ScreenPinError(.captureFailed, operation: "testInterruption")
    fixture.emit(.interrupted(error))
    #expect(await iterator.next() == .interrupted(error))
    #expect(await iterator.next() == nil)
    await source.stopFrames(fixture.token, streamEpoch: 2)
    #expect(fixture.stops == 2)
    #expect(await fixture.images.chargedBytes == 0)
}

@MainActor @Test func screenStreamVerificationIsIndependentAndLateResultIsDiscarded() async throws {
    let fixture = try StreamFixture()
    let source = ScreenStreamSource(images: fixture.images, driver: fixture)
    let stream = try await fixture.open(source)
    let check = try await source.verifyFrame(
        in: fixture.region,
        token: fixture.token,
        streamEpoch: 1
    )
    #expect(check.image.owner == .session(fixture.token))
    fixture.waitForVerify = true
    let late = Task {
        try await source.verifyFrame(in: fixture.region, token: fixture.token, streamEpoch: 1)
    }
    try await fixture.wait { fixture.awaitingVerify != nil }
    await source.stopFrames(fixture.token, streamEpoch: 1)
    fixture.awaitingVerify?.resume()
    let failure = await #expect(throws: ScreenPinError.self) { try await late.value }
    #expect(failure?.code == .cancelled)
    var iterator = stream.makeAsyncIterator()
    #expect(await iterator.next() == nil)
    #expect(await fixture.images.activeLeaseCount == 1)
    await fixture.images.release(check.image.leaseID)
    #expect(await fixture.images.chargedBytes == 0)
}

@Test func screenStreamBGRAProviderSurvivesCallbackAndPreservesColors() async throws {
    let image = try autoreleasepool {
        var result: CVPixelBuffer?
        let status = CVPixelBufferCreate(nil, 2, 2, kCVPixelFormatType_32BGRA, nil, &result)
        try #require(status == kCVReturnSuccess)
        let buffer = try #require(result)
        try #require(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
        let base = try #require(CVPixelBufferGetBaseAddress(buffer))
        for row in 0..<2 {
            let offset = row * CVPixelBufferGetBytesPerRow(buffer)
            for column in 0..<2 {
                base.storeBytes(
                    of: UInt32(0xFFFF_0000),
                    toByteOffset: offset + column * 4,
                    as: UInt32.self
                )
            }
        }
        try #require(CVPixelBufferUnlockBaseAddress(buffer, []) == kCVReturnSuccess)
        return try #require(ScreenStreamOutput.image(buffer))
    }
    let images = ImagePipeline()
    let lease = try await images.importImage(image, owner: .operation(OperationID()))
    let raster = try await images.presentationCGImage(lease)
    let bytes = try #require(raster.dataProvider?.data)
    #expect(
        Array(bytes as Data) == Array(repeating: [UInt8(255), 0, 0, 255], count: 4).flatMap { $0 }
    )
    await images.release(lease.leaseID)
    #expect(await images.chargedBytes == 0)
}

@MainActor @Test func screenStreamSourceTeardownClosesAbandonedEpoch() async throws {
    let fixture = try StreamFixture()
    var source: ScreenStreamSource? = ScreenStreamSource(images: fixture.images, driver: fixture)
    let stream = try await fixture.open(#require(source))
    fixture.emit(.pixels(fixture.image))
    try await fixture.wait { await fixture.images.chargedBytes == 16 }
    source = nil
    try await fixture.wait { await fixture.images.chargedBytes == 0 && fixture.stops == 1 }
    withExtendedLifetime(stream) {}
}

@MainActor @Test func scrollCaptureWindowTracksMovementWithoutAuthorizingInput() throws {
    let box = CGRect(x: 20, y: 40, width: 300, height: 500)
    let center = CGPoint(x: 100, y: 100)
    func row(_ pid: Int32, _ number: UInt32, _ rect: CGRect, _ layer: Int = 0) -> [String: Any] {
        [
            kCGWindowBounds as String: rect.dictionaryRepresentation,
            kCGWindowOwnerPID as String: pid, kCGWindowNumber as String: number,
            kCGWindowLayer as String: layer,
        ]
    }
    let full = row(101, 7, box)
    let cover = row(102, 8, box, 8)
    func passive(_ rows: [[String: Any]]) -> ForegroundTargetValidator.Row? {
        ForegroundTargetValidator.captureWindow(in: rows, center: center, pid: 101)
    }
    let original = try #require(passive([cover, full]))
    #expect(original.id.rawValue == 7)
    #expect(ForegroundTargetValidator.firstHit(in: [cover, full], selection: box, pid: 101) == nil)
    #expect(passive([cover]) == nil)
    #expect(passive([row(101, 7, box.offsetBy(dx: 10, dy: 0))]) != original)
    #expect(passive([row(101, 9, box), full]) != original)
    #expect(passive([row(102, 9, box), full]) == nil)
}

@MainActor @Test func manualStreamBindsWhenWindowFirstBecomesObservable() throws {
    var binding = StreamWindowBinding()
    try binding.observe(nil)
    let frame = CGRect(x: 10, y: 20, width: 300, height: 400)
    let original = ForegroundTargetValidator.Row(
        id: SystemWindowID(rawValue: 7),
        pid: 15,
        bounds: frame
    )
    try binding.observe(original)
    try binding.observe(original)
    let moved = ForegroundTargetValidator.Row(
        id: original.id,
        pid: 15,
        bounds: frame.offsetBy(dx: 1, dy: 0)
    )
    #expect(throws: ScreenPinError.self) { try binding.observe(moved) }
    #expect(throws: ScreenPinError.self) { try binding.observe(nil) }
    try binding.observe(original)
}

@MainActor @Test func scrollbarClassificationAndInvalidTargetAreConservative() {
    #expect(AXScrollDriver.position(nil) == .unknown)
    #expect(AXScrollDriver.position(1.0.nextDown, minimum: 0, maximum: 1) == .belowMaximum)
    #expect(AXScrollDriver.position(0.99, minimum: 0, maximum: 1) == .belowMaximum)
    #expect(AXScrollDriver.position(1, minimum: 0, maximum: 1) == .maximum)
    #expect(AXScrollDriver.position(.nan, minimum: 0, maximum: 1) == .unknown)
    #expect(AXScrollDriver.position(0, minimum: 0, maximum: 0) == .unknown)
}
