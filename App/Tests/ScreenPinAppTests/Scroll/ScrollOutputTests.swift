import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import XCTest

@testable import ScreenPinApp
@testable import ScreenPinMacPlatform

extension ChromeScrollFixture {
    var simulateIgnoredWheel: Bool {
        ProcessInfo.processInfo.environment["SCREENPIN_CHROME_INPUT"] == "recover"
    }
}

final class ScrollOutputTests: XCTestCase {
    @MainActor func testLarkWheelTargetsTheVerifiedWindowWithoutPosting() throws {
        let height = CGDisplayBounds(CGMainDisplayID()).height
        let point = CGPoint(x: 989, y: 480)
        let frame = CGRect(x: 234, y: height - 1019, width: 1686, height: 989)
        let source = try XCTUnwrap(DirectedScrollDriver.event(at: point, distance: 227.5))
        func routed(_ bundle: String, _ number: Int) -> CGEvent? {
            DirectedScrollDriver.routedWheel(
                source,
                frame: frame,
                number: number,
                bundleIdentifier: bundle
            )
        }
        let wheel = try XCTUnwrap(routed("com.electron.lark", 4321))
        XCTAssertEqual(NSEvent(cgEvent: wheel)?.windowNumber, 4321)
        XCTAssertEqual(wheel.location, CGPoint(x: 755, y: 450))
        XCTAssertEqual(wheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), -227)
        XCTAssertNil(routed("com.electron.lark", 0))
        XCTAssertTrue(routed("example.other", 4321) === source)
        XCTAssertEqual(source.location, point)
    }

    @MainActor func testChromeWheelCarriesWindowAndLocalPointWithoutPosting() throws {
        let height = CGDisplayBounds(CGMainDisplayID()).height
        let point = CGPoint(x: -360, y: 260.5)
        let frame = CGRect(x: -600, y: height - 425.5, width: 480, height: 362)
        let source = try XCTUnwrap(DirectedScrollDriver.event(at: point, distance: 42.8))
        let wheel = try XCTUnwrap(
            DirectedScrollDriver.windowWheel(source, frame: frame, number: 54321)
        )
        let event = try XCTUnwrap(NSEvent(cgEvent: wheel))
        XCTAssertEqual(event.type, .scrollWheel)
        XCTAssertEqual(event.windowNumber, 54321)
        XCTAssertEqual(event.scrollingDeltaY, -42)
        XCTAssertEqual(event.scrollingDeltaX, 0)
        XCTAssertEqual(wheel.location, CGPoint(x: 240, y: 197))
        XCTAssertEqual(source.location, point)
        XCTAssertNil(DirectedScrollDriver.windowWheel(source, frame: frame, number: 0))
        XCTAssertNil(DirectedScrollDriver.windowWheel(source, frame: .zero, number: 54321))
    }

    @MainActor func testChromeFallbackOffersCompatibilityWithoutStartingInput() throws {
        let panel = ScrollControlsPanel(origin: .zero)
        defer { panel.close() }
        let image = try CommittedImage(revision: 1, size: PixelSize(width: 400, height: 800))
        let progress = RunningProgress(mode: .manual, image: image, activeDurationNanos: 1)
        let manual = ScrollViewState(state: .running(progress))
        panel.setTarget(nil, mode: .manual)
        panel.update(manual, shortcut: true)
        XCTAssertTrue(panel.chromeWheel.isHidden)
        XCTAssertTrue(panel.detail.stringValue.contains("自动继续"))
        panel.setTarget("com.electron.lark", mode: .automatic)
        panel.update(manual, shortcut: true)
        XCTAssertEqual(panel.heading.stringValue, "已切换到手动")
        XCTAssertTrue(panel.chromeWheel.isHidden)
        panel.setTarget("com.google.Chrome", mode: .automatic)
        panel.update(manual, shortcut: true)
        XCTAssertEqual(panel.heading.stringValue, "已切换到手动")
        XCTAssertFalse(panel.chromeWheel.isHidden)
        XCTAssertEqual(panel.chromeWheel.state, .off)
        var actions: [ScrollControlsPanel.Action] = []
        panel.invoke = { actions.append($0) }
        panel.chromeWheel.performClick(nil)
        panel.update(manual, shortcut: true)
        panel.update(.init(state: .paused(progress: progress, reason: .user)), shortcut: true)
        XCTAssertEqual(actions, [.pause])
        XCTAssertEqual(panel.chromeWheel.state, .on)
        XCTAssertTrue(panel.detail.stringValue.contains("误投"))
        panel.primary.performClick(nil)
        XCTAssertEqual(actions, [.pause, .automatic])
        panel.update(
            .init(state: .paused(progress: progress, reason: .targetChanged)),
            shortcut: true
        )
        XCTAssertEqual(panel.chromeWheel.state, .off)
    }

    @MainActor func testInlineTargetAlreadyFocusedWhenControlsAppear() async throws {
        let trial = try ScrollPanelFixture()
        let area = ScrollControlsPanel.frame(for: trial.request.region)
        trial.controller.manualTarget = 42_424
        trial.controller.selectionPointer = { CGPoint(x: area.midX, y: area.midY) }
        let task = Task { try await trial.controller.run(reference: trial.reference) }
        defer { task.cancel() }
        let panel = try await trial.panel()
        try await trial.wait { panel.height.stringValue == "已拼 24 px" }
        XCTAssertEqual(panel.heading.stringValue, "向下滚动")
        XCTAssertEqual(panel.chromeWheel.state, .off)
        panel.discard.performClick(nil)
        _ = await task.result
        XCTAssertEqual(trial.registry.count, 0)
    }

    @MainActor func testStitchedDocumentContextMenuHandlesFailureRevisionRaceAndClose() async throws
    {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let other = try await fixture.openDocument()
        let trial = try await OutputTrial(fixture)
        for index in 1...6 {
            try await trial.append(offset: index * 280, revision: UInt64(index + 1))
        }
        let window = try await trial.finish(height: 2480)
        let menu = try XCTUnwrap(window.editorContent?.canvas.menu)
        let item = try XCTUnwrap(menu.item(withTitle: "复制并关闭"))
        let index = menu.index(of: item)
        fixture.clipboard.rejectsWrites = true
        menu.performActionForItem(at: index)
        try await wait { window.subtitle.contains("剪贴板写入失败") }
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(fixture.clipboard.writes, 0)
        fixture.clipboard.rejectsWrites = false
        await fixture.gate.pauseNextCheckout()
        menu.performActionForItem(at: index)
        await fixture.gate.waitForCheckout()
        let crop = try PixelRect(x: 4, y: 30, width: 120, height: 2400)
        window.commands?.enqueue(.edit(.setCrop(crop)))
        await window.commands?.pending?.value
        await fixture.gate.resumeCheckout()
        try await wait { window.subtitle.contains("较早版本") }
        XCTAssertTrue(window.isVisible)
        let old = try await fixture.clipboardSize()
        XCTAssertEqual(old, try PixelSize(width: 128, height: 2480))
        menu.performActionForItem(at: index)
        try await wait { !window.isVisible }
        let final = try await fixture.clipboardSize()
        XCTAssertEqual(final, try PixelSize(width: 120, height: 2400))
        XCTAssertTrue(other.window.isVisible)
        XCTAssertEqual(fixture.clipboard.writes, 2)
    }

    @MainActor func testLostWindowPausesAndCanExportLastCommit() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let trial = try await OutputTrial(fixture)
        try await trial.append(offset: 280, revision: 2)
        trial.ports.loseWindow()
        let paused = try await trial.observePause()
        XCTAssertEqual(paused, .targetChanged)
        let window = try await trial.finish(height: 1080)
        XCTAssertTrue(window.isVisible)
    }

    @MainActor func testJumpWithoutOverlapPausesAndPreservesCommittedRows() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let trial = try await OutputTrial(fixture)
        try await trial.append(offset: 280, revision: 2)
        try await trial.ports.emit(OutputTrial.image(offset: 2100), sequence: 3)
        let paused = try await trial.observePause()
        XCTAssertEqual(paused, .ambiguousAlignment)
        let window = try await trial.finish(height: 1080)
        XCTAssertTrue(window.isVisible)
    }

    @MainActor private func wait(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(4)
        while ContinuousClock.now < deadline {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw ScreenPinError(.timeout, operation: "scrollOutput")
    }
}

@MainActor final class OutputTrial {
    let fixture: DocumentOutputFixture
    let session: ScrollSession
    let ports: PanelPorts
    let token: SessionToken

    init(_ fixture: DocumentOutputFixture) async throws {
        self.fixture = fixture
        token = try SessionToken(id: SessionID(), generation: 1)
        let size = try PixelSize(width: 128, height: 800)
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 14),
            epoch: 1,
            appKitFrame: try ScreenRect(x: 0, y: 0, width: 128, height: 800),
            pixelSize: size
        )
        let region = try CaptureRegion(space: space, pixels: PixelRect(size: size))
        let request = ScrollRequest(token: token, region: region, mode: .manual)
        let images = fixture.images
        ports = PanelPorts(request: request, image: try Self.image(offset: 0), images: images)
        let source = ScrollLiveInput(frames: ports, scroll: ports, raster: images)
        let resources = ScrollResources(
            source: source,
            raster: images,
            documents: fixture.documents,
            makeEngine: { StitchEngine(images: images) }
        )
        session = ScrollSession(resources: resources)
        try await session.startScroll(request)
        try await session.confirmScrollTarget(token)
    }

    static func image(offset: Int) throws -> CGImage {
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: 128,
                height: 800,
                bitsPerComponent: 8,
                bytesPerRow: 512,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        let buffer = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt32.self)
        for row in 0..<800 {
            for column in 0..<128 {
                let index = row + offset
                let raw = (index + 3) * (index + 109) * (column + 7) + 13 * column * column
                let level = UInt32(truncatingIfNeeded: raw ^ (raw >> 8) ^ (raw >> 19)) & 255
                buffer[row * 128 + column] = 0xFF00_0000 | (level * 0x0001_0101)
            }
        }
        return try XCTUnwrap(context.makeImage())
    }

    func append(offset: Int, revision: UInt64) async throws {
        try await ports.emit(Self.image(offset: offset), sequence: revision)
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            try await session.step(token)
            guard case .running(let progress) = await session.state else { break }
            if progress.image.revision == revision {
                XCTAssertEqual(progress.image.size.height, 800 + offset)
                return
            }
        }
        throw ScreenPinError(.timeout, operation: "testAppend")
    }

    func observePause() async throws -> ScrollPauseReason {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            do { try await session.step(token) } catch  where error.code != .targetLost {
                throw error
            } catch { XCTAssertEqual(error.code, .targetLost) }
            if case .paused(let progress, let reason) = await session.state {
                XCTAssertEqual(progress.image.revision, 2)
                return reason
            }
        }
        throw ScreenPinError(.timeout, operation: "testPause")
    }

    func finish(height: Int) async throws -> EditorWindow {
        let handle = try await session.finishScroll(token)
        let snapshot = try await fixture.documents.snapshot(handle.documentID)
        XCTAssertEqual(snapshot.origin, .scrollCapture)
        XCTAssertEqual(snapshot.sourceSize, try PixelSize(width: 128, height: height))
        let result = try await fixture.windows.prepare(handle)
        let window = try XCTUnwrap(result as? EditorWindow)
        window.makeKeyAndOrderFront(nil)
        return window
    }
}

extension ChromeTrial {
    func verifyDefaultFallback(_ panel: ScrollControlsPanel) async throws {
        panel.primary.performClick(nil)
        try await wait { panel.heading.stringValue == "已切换到手动" }
        let page = try await fixture.read()
        guard case .running(let manual) = await session.state, manual.mode == .manual,
            page.wheels == 0, page.offset == 0, manual.image.revision == 1,
            !panel.chromeWheel.isHidden, panel.chromeWheel.state == .off,
            !resolver.chromeWheelEnabled
        else { throw ScreenPinError(.targetLost, operation: "verifyFallback") }
        print("trial_recovered_manual", page, manual.image.revision)
    }

    func verifyExplicitOptIn(_ panel: ScrollControlsPanel) async throws {
        try await wait { panel.heading.stringValue == "已暂停" }
        try await Task.sleep(for: .milliseconds(550))
        let page = try await fixture.read()
        guard page.wheels == 0, page.offset == 0, !resolver.chromeWheelEnabled,
            panel.chromeWheel.state == .on, panel.detail.stringValue.contains("误投")
        else { throw ScreenPinError(.targetLost, operation: "noPrematureWheel") }
        print("trial_explicit_confirmation", page, panel.detail.stringValue)
    }
}
