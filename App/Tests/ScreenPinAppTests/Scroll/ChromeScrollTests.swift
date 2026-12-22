import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp

final class ChromeScrollTests: XCTestCase {
    @MainActor func testViewportTelemetryAndOptInLiveCapture() async throws {
        typealias Reading = ChromeScrollFixture.Reading
        XCTAssertNil(Reading("other/1/600/100/1/", marker: "test"))
        XCTAssertNil(Reading("test/120/600/100/1/", marker: "test"))
        XCTAssertNil(Reading("test/90/0/100/1/", marker: "test"))
        let valid = try XCTUnwrap(Reading("test/90/600/100/1/ - Chrome", marker: "test"))
        XCTAssertEqual(valid.offset, 90)
        XCTAssertEqual(valid.viewport, 600)
        XCTAssertEqual(valid.end, 100)
        XCTAssertEqual(valid.wheels, 1)
        let env = ProcessInfo.processInfo.environment
        guard env["SCREENPIN_CHROME_TRIAL"] == "1" else { return }
        let fixture = ChromeScrollFixture()
        defer { fixture.close() }
        let region = try await fixture.launch(path: XCTUnwrap(env["SCREENPIN_CHROME_PATH"]))
        try await ChromeTrial(fixture: fixture, region: region).manual()
        let trial = try ChromeTrial(fixture: fixture, region: region)
        do { try await trial.automatic() } catch {
            await trial.session.cancelScroll(trial.request.token)
            throw error
        }
    }
}

@MainActor private final class ChromeTrial {
    let fixture: ChromeScrollFixture
    let request: ScrollRequest
    let session: ScrollSession
    let documents: DocumentStore

    init(fixture: ChromeScrollFixture, region: CaptureRegion) throws {
        self.fixture = fixture
        let token = try SessionToken(id: SessionID(), generation: 1)
        request = ScrollRequest(token: token, region: region, mode: .automatic)
        let images = fixture.images
        documents = DocumentStore(raster: images)
        let input = ScrollLiveInput(
            frames: fixture.capture.makeStreamSource(),
            scroll: TrialDriver(fixture: fixture),
            raster: images
        )
        let resources = ScrollResources(
            source: input,
            raster: images,
            documents: documents,
            makeEngine: { StitchEngine(images: images) }
        )
        session = ScrollSession(resources: resources)
    }

    func manual() async throws {
        let registry = WindowRegistry()
        let controller = try ScrollController(
            session: session,
            images: fixture.images,
            request: request,
            registry: registry
        )
        let reference = try makeReference()
        let task = Task { try await controller.run(reference: reference) }
        defer { task.cancel() }
        try await wait { registry.count == 5 }
        let panel = try XCTUnwrap(
            registry.windows(ownedBy: .session(request.token.id)).compactMap {
                $0 as? ScrollControlsPanel
            }.first
        )
        try await wait { panel.manual.title == "手动开始" }
        _ = try await fixture.read()
        panel.manual.performClick(nil)
        let height = "已拼 \(Int(request.region.pixels.height)) px"
        try await wait { panel.height.stringValue == height && panel.primary.title == "暂停" }
        XCTAssertFalse(panel.isKeyWindow)
        let view = try XCTUnwrap(panel.preview.subviews.compactMap { $0 as? NSImageView }.first)
        XCTAssertNotNil(view.image)
        panel.primary.performClick(nil)
        try await wait { panel.heading.stringValue == "已暂停" }
        let paused = try await fixture.read()
        try await Task.sleep(for: .seconds(5))
        let current = try await fixture.read()
        XCTAssertEqual(paused, current)
        panel.manual.performClick(nil)
        try await wait { panel.primary.title == "暂停" }
        _ = try await fixture.read()
        panel.finish.performClick(nil)
        try await wait { registry.windows(ownedBy: .session(request.token.id)).isEmpty }
        let handle = try await task.value
        let snapshot = try await documents.snapshot(handle.documentID)
        XCTAssertEqual(snapshot.sourceSize.height, Int(request.region.pixels.height))
        await documents.closeView(handle.initialView)
        print("trial_manual", snapshot.sourceSize, "pause_seconds=5", "remaining", registry.count)
    }

    private func makeReference() throws -> CGImage {
        try XCTUnwrap(
            CGContext(
                data: nil,
                width: 64,
                height: 64,
                bitsPerComponent: 8,
                bytesPerRow: 256,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.makeImage()
        )
    }

    private func wait(_ check: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(5)
        while !check() {
            guard ContinuousClock.now < limit else {
                throw ScreenPinError(.timeout, operation: "panelTrial")
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func advance(_ token: SessionToken) async throws {
        for index in 1...30 {
            guard case .running(let progress) = await session.state, progress.mode == .automatic
            else { break }
            _ = try await fixture.read()
            let start = ContinuousClock.now
            try await session.step(token)
            let elapsed = start.duration(to: .now)
            let page = try await fixture.read()
            let state = await session.state
            print("trial_step", index, page, "elapsed", elapsed, "state", state)
            if index == 2, case .running(let current) = state, current.mode == .automatic {
                await session.pauseScroll(token)
                try await Task.sleep(for: .seconds(5))
                let after = try await fixture.read()
                XCTAssertEqual(after, page)
                try await session.resumeScroll(token, mode: .automatic)
            }
        }
    }

    func automatic() async throws {
        let token = request.token
        let before = try await fixture.read()
        XCTAssertEqual(before.offset, 0)
        try await session.startScroll(request)
        try await session.confirmScrollTarget(token)
        try await advance(token)
        let final = await session.state
        print("trial_final", final)
        guard case .finished(_, let reason) = final else {
            throw ScreenPinError(.captureFailed, operation: "chromeBottom")
        }
        XCTAssertTrue(reason == .probableBottom || reason == .confirmedBottom)
        let last = try await fixture.read()
        XCTAssertEqual(last.offset, last.end)
        let handle = try await session.finishScroll(token)
        let snapshot = try await documents.snapshot(handle.documentID)
        let space = request.region.space
        let scale = Double(space.pixelSize.height) / space.appKitFrame.height
        let expected = Int(request.region.pixels.height + Double(last.offset) * scale)
        print("trial_output", snapshot.sourceSize, "expected", expected)
        XCTAssertEqual(snapshot.sourceSize.height, expected)
        await documents.closeView(handle.initialView)
    }
}

/// Require the isolated process and window in addition to all production binding checks.
@MainActor private final class TrialDriver: ScrollPort {
    let fixture: ChromeScrollFixture
    let resolver: ScrollTargetResolver
    init(fixture: ChromeScrollFixture) {
        self.fixture = fixture
        resolver = ScrollTargetResolver(capture: fixture.capture)
    }
    func resolveScrollTarget(for region: CaptureRegion, token: SessionToken)
        async throws(ScreenPinError) -> ScrollTarget?
    {
        let target = try await resolver.resolveScrollTarget(for: region, token: token)
        print("trial_driver", String(describing: target?.driver))
        return target
    }
    func position(of target: ScrollTarget, token: SessionToken) throws(ScreenPinError)
        -> ScrollPosition
    { try resolver.position(of: target, token: token) }
    func releaseTarget(_ id: ScrollTargetToken) async { await resolver.releaseTarget(id) }
    func scrollOnce(target: ScrollTarget, distance: Double, token: SessionToken)
        async throws(ScreenPinError)
    {
        do { try fixture.check(target) } catch {
            throw ScreenPinError(.targetLost, operation: "unexpectedChromeWindow")
        }
        print("trial_distance", distance)
        try await resolver.scrollOnce(target: target, distance: distance, token: token)
    }
}
