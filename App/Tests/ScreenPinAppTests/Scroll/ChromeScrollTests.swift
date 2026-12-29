import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp

final class ChromeScrollTests: XCTestCase {
    func testViewportTelemetry() throws {
        typealias Reading = ChromeScrollFixture.Reading
        XCTAssertNil(Reading("other/1/600/100/1/", marker: "test"))
        XCTAssertNil(Reading("test/120/600/100/1/", marker: "test"))
        XCTAssertNil(Reading("test/90/0/100/1/", marker: "test"))
        let valid = try XCTUnwrap(Reading("test/90/600/100/1/ - Chrome", marker: "test"))
        XCTAssertEqual(valid.offset, 90)
        XCTAssertEqual(valid.viewport, 600)
        XCTAssertEqual(valid.end, 100)
        XCTAssertEqual(valid.wheels, 1)
        let half = try XCTUnwrap(Reading("test/266.5/613/1647/6/", marker: "test"))
        XCTAssertEqual(half.offset, 266.5)
        XCTAssertEqual(Int(exactly: half.offset * 2), 533)
        XCTAssertNil(Reading("test/nan/613/1647/6/", marker: "test"))
    }

    @MainActor func testOptInLiveCapture() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["SCREENPIN_CHROME_TRIAL"] == "1" else { return }
        let path = try XCTUnwrap(env["SCREENPIN_CHROME_PATH"])
        if let value = env["SCREENPIN_CHROME_BOUNDARY"] {
            let scenario = try XCTUnwrap(ChromeBoundaryTrial.Scenario(rawValue: value))
            try await ChromeBoundaryTrial.run(scenario, path: path)
            return
        }
        let fixture = ChromeScrollFixture()
        defer { fixture.close() }
        let region = try await fixture.launch(path: path)
        if env["SCREENPIN_CHROME_COMPATIBILITY"] == "1", env["SCREENPIN_CHROME_PANEL"] == "1" {
            try await ChromeTrial(fixture: fixture, region: region).panelWheel()
            return
        }
        try await ChromeTrial(fixture: fixture, region: region).manual()
        let wheel = env["SCREENPIN_CHROME_COMPATIBILITY"] == "1"
        let trial = try ChromeTrial(fixture: fixture, region: region, chromeWheel: wheel)
        do {
            try await trial.automatic(
                required: wheel || env["SCREENPIN_CHROME_REQUIRE_AUTO"] == "1"
            )
        } catch {
            await trial.session.cancelScroll(trial.request.token)
            throw error
        }
    }
}

@MainActor final class ChromeTrial {
    let fixture: ChromeScrollFixture
    let request: ScrollRequest
    let session: ScrollSession
    let documents: DocumentStore
    private let driver: TrialDriver
    var resolver: ScrollTargetResolver { driver.resolver }
    var deliveries: Int { driver.deliveries }

    init(fixture: ChromeScrollFixture, region: CaptureRegion, chromeWheel: Bool = false) throws {
        self.fixture = fixture
        let token = try SessionToken(id: SessionID(), generation: 1)
        request = ScrollRequest(token: token, region: region, mode: .automatic)
        let images = fixture.images
        documents = DocumentStore(raster: images)
        driver = TrialDriver(fixture: fixture)
        driver.resolver.chromeWheelEnabled = chromeWheel
        let input = ScrollLiveInput(
            frames: fixture.capture.makeStreamSource(),
            scroll: driver,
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
        try await wait { panel.heading.stringValue == "长截图" }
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

    func makeReference() throws -> CGImage {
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

    func wait(_ check: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(5)
        while !check() {
            guard ContinuousClock.now < limit else {
                print("trial_timeout", await session.state)
                throw ScreenPinError(.timeout, operation: "panelTrial")
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func advance(_ token: SessionToken) async throws -> Bool {
        var pausedAfterMotion = false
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
                pausedAfterMotion = after == page && page.offset > 0 && page.offset < page.end
                print("trial_pause", page, after, "seconds=5")
                try await session.resumeScroll(token, mode: .automatic)
            }
        }
        return pausedAfterMotion
    }

    func automatic(required: Bool) async throws {
        let token = request.token
        let before = try await fixture.read()
        XCTAssertEqual(before.offset, 0)
        try await session.startScroll(request)
        try await session.confirmScrollTarget(token)
        let pausedAfterMotion = try await advance(token)
        let final = await session.state
        if case .running(let progress) = final, progress.mode == .manual {
            let page = try await fixture.read()
            XCTAssertEqual(page.offset, 0)
            XCTAssertEqual(progress.image.revision, 1)
            print("trial_fallback", progress.image.size, page)
            if required { throw ScreenPinError(.captureFailed, operation: "chromeAutoRequired") }
            try await pageMotion(token)
            return
        }
        print("trial_final", final)
        guard case .finished(_, let reason) = final else {
            throw ScreenPinError(.captureFailed, operation: "chromeBottom")
        }
        XCTAssertTrue(reason == .probableBottom || reason == .confirmedBottom)
        XCTAssertTrue(pausedAfterMotion)
        let last = try await fixture.read()
        XCTAssertEqual(last.offset, last.end)
        let handle = try await session.finishScroll(token)
        let snapshot = try await documents.snapshot(handle.documentID)
        let space = request.region.space
        let scale = Double(space.pixelSize.height) / space.appKitFrame.height
        let expected = Int(request.region.pixels.height + last.offset * scale)
        print("trial_output", snapshot.sourceSize, "expected", expected)
        XCTAssertEqual(snapshot.sourceSize.height, expected)
        try await verifyOutput(handle, scale: scale)
    }

    func verifyOutput(_ handle: DocumentHandle, scale: Double) async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let images = fixture.images
        let clipboard = RecordingClipboardOutput(board: board)
        let output = ExportService(
            documents: documents,
            images: images,
            clipboard: clipboard,
            files: FileImageWriter(protectedDirectory: FileManager.default.temporaryDirectory)
        )
        let windows = WindowCoordinator(
            documents: documents,
            images: images,
            registry: WindowRegistry(),
            output: output
        )
        let opened = try await windows.prepare(handle)
        let window = try XCTUnwrap(opened as? EditorWindow)
        window.makeKeyAndOrderFront(nil)
        let menu = try XCTUnwrap(window.editorContent?.canvas.menu)
        let item = try XCTUnwrap(menu.item(withTitle: "复制并关闭"))
        if ProcessInfo.processInfo.environment["SCREENPIN_CHROME_CONTEXT_MENU"] == "1" {
            try await awaitContextMenu(window)
        } else {
            menu.performActionForItem(at: menu.index(of: item))
        }
        try await wait { !window.isVisible }
        XCTAssertEqual(clipboard.writes, 1)
        let data = try ClipboardReader(pasteboard: board).readImageData()
        try await verifyPNG(data, scale: scale)
        print("trial_copy", clipboard.writes, "closed", !window.isVisible)
    }

    private func verifyPNG(_ data: Data, scale: Double) async throws {
        let images = fixture.images
        let owner = LeaseOwner.operation(OperationID())
        do {
            let decoded = try await images.decode(.external(data), owner: owner)
            let image = try await images.presentationCGImage(decoded)
            try ChromeScrollFixture.verifyRows(image, scale: scale)
            print("trial_decoded", decoded.size)
        } catch {
            await images.releaseAll(owner: owner)
            throw error
        }
        await images.releaseAll(owner: owner)
    }
}

/// Require the isolated process and window in addition to all production binding checks.
@MainActor private final class TrialDriver: ScrollPort {
    let fixture: ChromeScrollFixture
    let resolver: ScrollTargetResolver
    private(set) var deliveries = 0
    init(fixture: ChromeScrollFixture) {
        self.fixture = fixture
        resolver = ScrollTargetResolver(capture: fixture.capture)
    }
    func resolveScrollTarget(for region: CaptureRegion, token: SessionToken)
        async throws(ScreenPinError) -> ScrollTarget?
    {
        let target = try await resolver.resolveScrollTarget(for: region, token: token)
        if resolver.chromeWheelEnabled { XCTAssertEqual(target?.driver, .chromeWheel) }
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
        do {
            if resolver.chromeWheelEnabled { _ = try await fixture.read() }
            try fixture.check(target)
        } catch { throw ScreenPinError(.targetLost, operation: "unexpectedChromeWindow") }
        if target.driver == .directedEvent, fixture.simulateIgnoredWheel { return }
        try await resolver.scrollOnce(target: target, distance: distance, token: token)
        deliveries += 1
        print("trial_delivered", target.driver, distance)
    }
}
