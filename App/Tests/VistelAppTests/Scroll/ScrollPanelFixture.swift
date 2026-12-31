import AppKit
import VistelApplication
import VistelCore
import VistelImaging
import VistelMacPlatform
import XCTest

@testable import VistelApp

@MainActor final class ScrollPanelFixture {
    let registry = WindowRegistry()
    let request: ScrollRequest
    let reference: CGImage
    let documents: DocumentStore
    let ports: PanelPorts
    let controller: ScrollController

    init(picture: CGImage? = nil) throws {
        reference = try picture ?? Self.makeReference()
        let region = try Self.region(for: reference)
        let token = try SessionToken(id: SessionID(), generation: 1)
        request = ScrollRequest(token: token, region: region, mode: .automatic)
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

    private static func region(for reference: CGImage) throws -> CaptureRegion {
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
        return try CaptureRegion(
            space: space,
            pixels: PixelRect(
                x: 80,
                y: 140,
                width: Double(reference.width),
                height: Double(reference.height)
            )
        )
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
        throw VistelError(.timeout, operation: "testScrollPanel")
    }
}

@MainActor final class PanelPorts: FrameStreamPort, ScrollPort {
    private let request: ScrollRequest
    private let image: CGImage
    private let images: ImagePipeline
    private var sink: AsyncStream<FrameObservation>.Continuation?
    var failFirstStart = false
    private(set) var resolutions = 0
    private(set) var epochs: [UInt64] = []
    private(set) var firstAvailable: ContinuousClock.Instant?
    private(set) var stops: [UInt64] = []

    init(request: ScrollRequest, image: CGImage, images: ImagePipeline) {
        self.request = request
        self.image = image
        self.images = images
    }

    func validate(_ region: CaptureRegion) throws(VistelError) {
        guard region == request.region else {
            throw VistelError(.displayChanged, operation: "fixture")
        }
    }

    func startFrames(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        async throws(VistelError) -> AsyncStream<FrameObservation>
    {
        let pair = AsyncStream<FrameObservation>.makeStream(bufferingPolicy: .bufferingNewest(1))
        sink = pair.continuation
        epochs.append(streamEpoch)
        if failFirstStart && streamEpoch == 1 {
            throw VistelError(.captureFailed, operation: "testStart", retryable: true)
        }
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
            throw VistelError(.cancelled, operation: "fixtureStream")
        }
    }

    func loseWindow() {
        sink?.yield(.interrupted(VistelError(.targetLost, operation: "fixtureWindow")))
    }

    func accept(_ frame: CapturedFrame) -> CapturedFrame { frame }

    func stopFrames(_ token: SessionToken, streamEpoch: UInt64) {
        stops.append(streamEpoch)
        sink?.finish()
        sink = nil
    }

    func verifyFrame(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        throws(VistelError) -> CapturedFrame
    { throw VistelError(.unsupported, operation: "unexpectedVerification") }

    func resolveScrollTarget(for region: CaptureRegion, token: SessionToken) throws(VistelError)
        -> ScrollTarget?
    {
        resolutions += 1
        return nil
    }

    func releaseTarget(_ id: ScrollTargetToken) { XCTFail("No target was requested") }

    func position(of target: ScrollTarget, token: SessionToken) throws(VistelError)
        -> ScrollPosition
    { throw VistelError(.unsupported, operation: "unexpectedPosition") }

    func scrollOnce(target: ScrollTarget, distance: Double, token: SessionToken) throws(VistelError)
    { throw VistelError(.unsupported, operation: "unexpectedDelivery") }
}

extension ChromeTrial {
    /// Explicit test-only system events. The production controller never posts keyboard events.
    func postInput(_ events: [CGEvent], panel: ScrollControlsPanel) async throws -> Int {
        let guardResolver = ScrollTargetResolver(capture: fixture.capture)
        guardResolver.chromeWheelEnabled = true
        let binding = try await guardResolver.resolveScrollTarget(
            for: request.region,
            token: request.token
        )
        print(
            "trial_input_guard",
            binding != nil,
            ScrollControlsPanel.frame(for: request.region).contains(NSEvent.mouseLocation)
        )
        guard let target = binding else {
            throw VistelError(.targetLost, operation: "inputGuardBinding")
        }
        _ = try await fixture.read()
        try fixture.check(target)
        guard !Task.isCancelled, panel.isVisible, !panel.isKeyWindow, CGPreflightPostEventAccess(),
            target.driver == .chromeWheel, panel.primary.title == "暂停"
        else { throw VistelError(.targetLost, operation: "inputGuard") }
        for event in events where event.type == .scrollWheel {
            event.location = try XCTUnwrap(CGEvent(source: nil)).location
        }
        _ = try guardResolver.position(of: target, token: request.token)
        let sent = deliveries
        print("trial_posts_before_input", sent)
        for event in events { event.post(tap: .cghidEventTap) }
        print("trial_system_input", events.count)
        await guardResolver.releaseTarget(target.id)
        return sent
    }

    func manualWheel(_ panel: ScrollControlsPanel, external: Bool) async throws {
        if fixture.fractionalProbe { return try await verifyFractionalScroll(panel) }
        panel.invoke?(.manual)
        try await wait { panel.heading == "向下滚动" }
        print("trial_manual_ready", panel.primary.title)
        let start = try await fixture.read()
        XCTAssertEqual(start.wheels, 0)
        XCTAssertFalse(resolver.chromeWheelEnabled)
        if external {
            print("trial_waiting_external_wheel")
        } else {
            let wheel = try XCTUnwrap(
                CGEvent(
                    scrollWheelEvent2Source: nil,
                    units: .line,
                    wheelCount: 1,
                    wheel1: -2,
                    wheel2: 0,
                    wheel3: 0
                )
            )
            wheel.flags = []
            _ = try await postInput([wheel], panel: panel)
        }
        try await observeWheel(panel, external: external, start: start)
    }

    private func observeWheel(
        _ panel: ScrollControlsPanel,
        external: Bool,
        start: ChromeScrollFixture.Reading
    ) async throws {
        let deadline = ContinuousClock.now + .seconds(external ? 60 : 6)
        var last = start
        defer { print("trial_last_wheel", last) }
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(120))
            let page = try await fixture.read()
            guard case .running(let progress) = await session.state, progress.mode == .manual else {
                print("trial_manual_interruption", page, await session.state)
                throw VistelError(.captureFailed, operation: "manualWheelInterrupted")
            }
            if page.wheels != last.wheels || page.offset != last.offset {
                print("trial_wheel_change", page, progress.image.revision)
                last = page
            }
            if page.wheels > 0, page.offset > 0, progress.image.revision > 1 {
                try await Task.sleep(for: .milliseconds(600))
                let settled = try await fixture.read()
                guard settled == page else { continue }
                print("trial_manual_input", external ? "external" : "line", start, settled)
                panel.finish.performClick(nil)
                return
            }
        }
        throw VistelError(.timeout, operation: "manualWheel")
    }
}

extension ChromeScrollFixture {
    var fractionalProbe: Bool {
        ProcessInfo.processInfo.environment["VISTEL_CHROME_INPUT"] == "fractional"
    }

    var trialWindowPosition: String {
        guard ProcessInfo.processInfo.environment["VISTEL_CHROME_INPUT"] != nil,
            let screen = NSScreen.main
        else { return "--window-position=820,80" }
        let point = NSEvent.mouseLocation
        let left = max(0, min(Int(screen.frame.width) - 880, Int(point.x) - 240))
        let top = max(
            35,
            min(Int(screen.frame.height) - 700, Int(screen.frame.maxY - point.y) - 380)
        )
        return "--window-position=\(left),\(top)"
    }
}

extension ChromeScrollFixture {
    func reportReadiness(_ windows: [WindowDescriptor], app: NSRunningApplication, marker: String) {
        let candidates = windows.filter { $0.pid == app.processIdentifier }
        print(
            "trial_readiness",
            app.isActive,
            candidates.count,
            candidates.map { Reading($0.title, marker: marker) != nil }
        )
    }
}
