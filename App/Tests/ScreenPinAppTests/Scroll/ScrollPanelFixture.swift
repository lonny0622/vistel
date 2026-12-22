import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import XCTest

@testable import ScreenPinApp

@MainActor final class ScrollPanelFixture {
    let registry = WindowRegistry()
    let request: ScrollRequest
    let reference: CGImage
    let documents: DocumentStore
    let ports: PanelPorts
    let controller: ScrollController

    init() throws {
        let screen = try XCTUnwrap(NSScreen.main?.frame)
        let size = try PixelSize(width: Int(screen.width), height: Int(screen.height))
        let rect = try ScreenRect(
            x: screen.minX,
            y: screen.minY,
            width: screen.width,
            height: screen.height
        )
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 10),
            epoch: 1,
            appKitFrame: rect,
            pixelSize: size
        )
        let region = try CaptureRegion(
            space: space,
            pixels: PixelRect(x: 80, y: 140, width: 32, height: 24)
        )
        let token = try SessionToken(id: SessionID(), generation: 1)
        request = ScrollRequest(token: token, region: region, mode: .automatic)
        reference = try Self.makeReference()
        let images = ImagePipeline()
        documents = DocumentStore(raster: images)
        ports = PanelPorts(request: request, image: reference, images: images)
        let input = ScrollLiveInput(frames: ports, scroll: ports, raster: images)
        let resources = ScrollResources(
            source: input,
            raster: images,
            documents: documents,
            makeEngine: { StitchEngine(images: images) }
        )
        controller = try ScrollController(
            session: ScrollSession(resources: resources),
            images: images,
            request: request,
            registry: registry
        )
        controller.frontmost = { 42_424 }
    }

    private static func makeReference() throws -> CGImage {
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: 32,
                height: 24,
                bitsPerComponent: 8,
                bytesPerRow: 128,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 24))
        return try XCTUnwrap(context.makeImage())
    }

    func panel() async throws -> ScrollControlsPanel {
        try await wait { self.registry.count == 5 }
        let windows = registry.windows(ownedBy: .session(request.token.id))
        return try XCTUnwrap(windows.compactMap { $0 as? ScrollControlsPanel }.first)
    }

    func wait(_ predicate: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(4)
        while ContinuousClock.now < end {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw ScreenPinError(.timeout, operation: "testScrollPanel")
    }
}

@MainActor final class PanelPorts: FrameStreamPort, ScrollPort {
    private let request: ScrollRequest
    private let image: CGImage
    private let images: ImagePipeline
    private var sink: AsyncStream<FrameObservation>.Continuation?
    private(set) var epochs: [UInt64] = []
    private(set) var firstAvailable: ContinuousClock.Instant?
    private(set) var stops: [UInt64] = []

    init(request: ScrollRequest, image: CGImage, images: ImagePipeline) {
        self.request = request
        self.image = image
        self.images = images
    }

    func validate(_ region: CaptureRegion) throws(ScreenPinError) {
        guard region == request.region else {
            throw ScreenPinError(.displayChanged, operation: "fixture")
        }
    }

    func startFrames(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        async throws(ScreenPinError) -> AsyncStream<FrameObservation>
    {
        let pair = AsyncStream<FrameObservation>.makeStream(bufferingPolicy: .bufferingNewest(1))
        sink = pair.continuation
        epochs.append(streamEpoch)
        let stamp = try FrameHeartbeat(
            request: request,
            sequence: streamEpoch,
            monotonicNanos: streamEpoch,
            streamEpoch: streamEpoch
        )
        let lease = try await images.importImage(image, owner: .session(token))
        firstAvailable = .now
        sink?.yield(.pixels(try CapturedFrame(stamp: stamp, region: region, image: lease)))
        return pair.stream
    }

    func emit(_ pixels: CGImage, sequence: UInt64) async throws {
        let stamp = try FrameHeartbeat(
            request: request,
            sequence: sequence,
            monotonicNanos: sequence,
            streamEpoch: 1
        )
        let lease = try await images.importImage(pixels, owner: .session(request.token))
        let frame = try CapturedFrame(stamp: stamp, region: request.region, image: lease)
        guard case .enqueued = sink?.yield(.pixels(frame)) else {
            await images.release(lease.leaseID)
            throw ScreenPinError(.cancelled, operation: "fixtureStream")
        }
    }

    func loseWindow() {
        sink?.yield(.interrupted(ScreenPinError(.targetLost, operation: "fixtureWindow")))
    }

    func accept(_ frame: CapturedFrame) -> CapturedFrame { frame }

    func stopFrames(_ token: SessionToken, streamEpoch: UInt64) {
        stops.append(streamEpoch)
        sink?.finish()
        sink = nil
    }

    func verifyFrame(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        throws(ScreenPinError) -> CapturedFrame
    { throw ScreenPinError(.unsupported, operation: "unexpectedVerification") }

    func resolveScrollTarget(for region: CaptureRegion, token: SessionToken) throws(ScreenPinError)
        -> ScrollTarget?
    { throw ScreenPinError(.unsupported, operation: "unexpectedTargetResolution") }

    func releaseTarget(_ id: ScrollTargetToken) { XCTFail("No target was requested") }

    func position(of target: ScrollTarget, token: SessionToken) throws(ScreenPinError)
        -> ScrollPosition
    { throw ScreenPinError(.unsupported, operation: "unexpectedPosition") }

    func scrollOnce(target: ScrollTarget, distance: Double, token: SessionToken)
        throws(ScreenPinError)
    { throw ScreenPinError(.unsupported, operation: "unexpectedDelivery") }
}
