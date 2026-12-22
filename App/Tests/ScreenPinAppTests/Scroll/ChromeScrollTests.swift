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
        let path = try XCTUnwrap(env["SCREENPIN_CHROME_PATH"])
        if let value = env["SCREENPIN_CHROME_BOUNDARY"] {
            let scenario = try XCTUnwrap(ChromeBoundaryTrial.Scenario(rawValue: value))
            try await ChromeBoundaryTrial.run(scenario, path: path)
            return
        }
        let fixture = ChromeScrollFixture()
        defer { fixture.close() }
        let region = try await fixture.launch(path: path)
        try await ChromeTrial(fixture: fixture, region: region).manual()
        let trial = try ChromeTrial(fixture: fixture, region: region)
        do { try await trial.automatic() } catch {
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
        try await wait { panel.heading.stringValue == "从当前起点向下截取" }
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

    private func wait(_ check: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(5)
        while !check() {
            guard ContinuousClock.now < limit else {
                print("trial_timeout", await session.state)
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

    private func pageMotion(_ token: SessionToken) async throws {
        let scale =
            Double(request.region.space.pixelSize.height) / request.region.space.appKitFrame.height
        for index in 1...24 {
            let page = try await fixture.animate(step: index)
            XCTAssertEqual(page.wheels, 0)
            let expected = Int(request.region.pixels.height + Double(page.offset) * scale)
            let limit = ContinuousClock.now + .seconds(3)
            var height = 0
            while ContinuousClock.now < limit {
                try await session.step(token)
                guard case .running(let current) = await session.state else {
                    print("trial_interrupted", index, page, await session.state)
                    throw ScreenPinError(.captureFailed, operation: "manualMotion")
                }
                height = current.image.size.height
                if height >= expected { break }
            }
            print("trial_motion", index, page, height, expected)
            XCTAssertEqual(height, expected)
            if page.offset == page.end { break }
        }
        let last = try await fixture.read()
        XCTAssertEqual(last.offset, last.end)
        let handle = try await session.finishScroll(token)
        let snapshot = try await documents.snapshot(handle.documentID)
        let expected = Int(request.region.pixels.height + Double(last.offset) * scale)
        print("trial_output", snapshot.sourceSize, "expected", expected, "page_motion")
        XCTAssertEqual(snapshot.sourceSize.height, expected)
        try await verifyOutput(handle, scale: scale)
    }

    func automatic() async throws {
        let token = request.token
        let before = try await fixture.read()
        XCTAssertEqual(before.offset, 0)
        try await session.startScroll(request)
        try await session.confirmScrollTarget(token)
        try await advance(token)
        let final = await session.state
        if case .running(let progress) = final, progress.mode == .manual {
            let page = try await fixture.read()
            XCTAssertEqual(page.offset, 0)
            XCTAssertEqual(progress.image.revision, 1)
            print("trial_fallback", progress.image.size, page)
            try await pageMotion(token)
            return
        }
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
        try await verifyOutput(handle, scale: scale)
    }

    private func verifyOutput(_ handle: DocumentHandle, scale: Double) async throws {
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
        menu.performActionForItem(at: menu.index(of: item))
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
        try await resolver.scrollOnce(target: target, distance: distance, token: token)
        print("trial_delivered", target.driver, distance)
    }
}
