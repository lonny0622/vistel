import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp

final class ScrollControlsTests: XCTestCase {
    @MainActor func testInlineControlsUseShallowClearance() throws {
        let screen = CGRect(x: 0, y: 0, width: 1024, height: 760)
        let area = CGRect(x: 20, y: 140, width: 980, height: 600)
        let panel = try XCTUnwrap(
            ScrollControlsPanel.make(avoiding: area, visible: screen, inline: true)
        )
        defer { panel.close() }
        XCTAssertTrue(screen.contains(panel.frame))
        XCTAssertFalse(panel.frame.intersects(area))
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertNil(ScrollControlsPanel.make(avoiding: screen, visible: screen, inline: true))
    }

    @MainActor func testAnyKeyPausesAndEscapeExitsPausedPreview() async throws {
        let trial = try ScrollPanelFixture()
        var exitRequested = false
        trial.controller.onEscape = { exitRequested = true }
        let task = Task { try await trial.controller.run(reference: trial.reference) }
        defer { task.cancel() }
        let panel = try await trial.panel()
        panel.primary.performClick(nil)
        try await trial.wait { panel.progressLabel == "已拼 24 px" }
        let view = try XCTUnwrap(panel.contentView)
        let controls = view.subviews.compactMap { $0 as? NSButton }
        XCTAssertEqual(controls.map(\.title), ["继续", "完成", "取消"])
        XCTAssertTrue(controls.allSatisfy { $0.frame.maxY < panel.preview.frame.minY })
        XCTAssertTrue(panel.dimensions.stringValue.hasSuffix(" × 24 px"))
        XCTAssertTrue(view.subviews.contains(panel.stateLabel))
        XCTAssertTrue(view.subviews.contains(panel.dimensions))
        XCTAssertGreaterThan(panel.stateLabel.frame.minY, panel.preview.frame.maxY)
        XCTAssertTrue(panel.preview.subviews.allSatisfy { $0 is NSImageView })
        trial.controller.keyPressed(escape: false)
        try await trial.wait { panel.heading == "已暂停" }
        XCTAssertFalse(exitRequested)
        trial.controller.keyPressed(escape: true)
        _ = await task.result
        XCTAssertTrue(exitRequested)
        XCTAssertFalse(panel.isVisible)
        XCTAssertEqual(trial.registry.count, 0)
    }

    @MainActor func testChromeCompatibilityRequiresOptIn() {
        let panel = ScrollControlsPanel(origin: .zero)
        defer { panel.close() }
        panel.update(ScrollViewState(state: .awaitingTarget), shortcut: false)
        XCTAssertEqual(panel.chromeWheel.state, .off)
        XCTAssertFalse(panel.chromeWheel.isHidden)
        panel.toggleCompatibility()
        XCTAssertEqual(panel.chromeWheel.state, .on)
        XCTAssertTrue(panel.detail.contains("误投"))
        panel.toggleCompatibility()
        XCTAssertEqual(panel.chromeWheel.state, .off)
    }

    @MainActor func testPanelAndOutlineStayOutsideCaptureAndDoNotBecomeKey() throws {
        let screen = try XCTUnwrap(NSScreen.main?.visibleFrame)
        let area = CGRect(x: screen.minX + 60, y: screen.midY, width: 160, height: 100)
        let point = try XCTUnwrap(ScrollControlsPanel.origin(avoiding: area, visible: screen))
        let controls = ScrollControlsPanel(origin: point)
        let edges = ScrollControlsPanel.outline(area)
        let key = NSApp.keyWindow
        defer { for panel in edges + [controls] { panel.close() } }
        for panel in edges + [controls] {
            panel.orderFrontRegardless()
            XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
            XCTAssertFalse(area.intersects(panel.frame), "\(area) vs \(panel.frame)")
            XCTAssertFalse(panel.isKeyWindow)
        }
        XCTAssertTrue(NSApp.keyWindow === key)
        XCTAssertFalse(controls.canBecomeKey)
        XCTAssertFalse(controls.canBecomeMain)
        XCTAssertTrue(screen.contains(controls.frame))
        XCTAssertTrue(edges.allSatisfy(\.ignoresMouseEvents))
        XCTAssertNil(ScrollControlsPanel.origin(avoiding: screen, visible: screen))
    }

    @MainActor func testNoShortcutKeepsPauseAvailableWithCommittedHeight() throws {
        let panel = ScrollControlsPanel(origin: .zero)
        defer { panel.close() }
        let image = try CommittedImage(revision: 3, size: PixelSize(width: 400, height: 1120))
        let running = RunningProgress(mode: .automatic, image: image, activeDurationNanos: 100)
        panel.update(ScrollViewState(state: .running(running)), shortcut: false)
        XCTAssertEqual(panel.primary.title, "暂停")
        XCTAssertTrue(panel.primary.isEnabled)
        XCTAssertTrue(panel.detail.contains("快捷键不可用"))
        XCTAssertEqual(panel.progressLabel, "已拼 1120 px")
        var action: ScrollControlsPanel.Action?
        panel.invoke = { action = $0 }
        panel.primary.performClick(nil)
        XCTAssertEqual(action, .pause)
        panel.update(
            ScrollViewState(state: .paused(progress: running, reason: .targetChanged)),
            shortcut: false
        )
        XCTAssertTrue(panel.finish.isEnabled)
        XCTAssertEqual(panel.primary.title, "继续")
        XCTAssertTrue(panel.detail.contains("原窗口"))
    }

    @MainActor func testToolbarStartsNewSelectionWithoutReplacingDocument() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        var count = 0
        fixture.windows.startScroll = { count += 1 }
        let target = try await fixture.openDocument()
        let content = try XCTUnwrap(target.window.editorContent)
        XCTAssertTrue(content.toolbar.isEnabled(.scrollCapture))
        target.editor.perform(.scrollCapture)
        XCTAssertEqual(count, 1)
        XCTAssertTrue(target.window.isVisible)
        let pin = try await fixture.windows.transferToPin(target.window)
        let commands = try XCTUnwrap(pin.commands)
        commands.perform(.scrollCapture)
        XCTAssertEqual(count, 2)
        XCTAssertTrue(pin.isVisible)
    }

    @MainActor func testFailedStreamStartKeepsPanelForExplicitRetry() async throws {
        let trial = try ScrollPanelFixture()
        trial.ports.failFirstStart = true
        let task = Task { try await trial.controller.run(reference: trial.reference) }
        defer { task.cancel() }
        let panel = try await trial.panel()
        panel.primary.performClick(nil)
        try await trial.wait { panel.detail.contains("录屏权限") && trial.ports.stops == [1] }
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.primary.title, "开始")
        XCTAssertFalse(panel.finish.isEnabled)
        XCTAssertEqual(trial.ports.epochs, [1])
        panel.primary.performClick(nil)
        try await trial.wait { panel.progressLabel == "已拼 24 px" }
        panel.finish.performClick(nil)
        try await trial.wait {
            trial.registry.windows(ownedBy: .session(trial.request.token.id)).isEmpty
        }
        let handle = try await task.value
        XCTAssertEqual(trial.ports.epochs, [1, 2])
        XCTAssertEqual(trial.ports.stops, [1, 2])
        await trial.documents.closeView(handle.initialView)
    }

    @MainActor func testManualFlowPreviewsPausesResumesAndCreatesDocument() async throws {
        let trial = try ScrollPanelFixture()
        let task = Task { try await trial.controller.run(reference: trial.reference) }
        defer { task.cancel() }
        let panel = try await trial.panel()
        XCTAssertEqual(panel.heading, ScrollViewState(state: .awaitingTarget).title)
        XCTAssertEqual(panel.progressLabel, "选区参考")
        panel.invoke?(.manual)
        try await trial.wait { panel.progressLabel == "已拼 24 px" && panel.primary.title == "暂停" }
        let view = try XCTUnwrap(panel.preview.subviews.compactMap { $0 as? NSImageView }.first)
        XCTAssertNotNil(view.image)
        panel.primary.performClick(nil)
        try await trial.wait { panel.heading == "已暂停" }
        panel.invoke?(.manual)
        try await trial.wait { panel.primary.title == "暂停" }
        panel.finish.performClick(nil)
        try await trial.wait {
            trial.registry.windows(ownedBy: .session(trial.request.token.id)).isEmpty
        }
        let handle = try await task.value
        let snapshot = try await trial.documents.snapshot(handle.documentID)
        XCTAssertEqual(snapshot.sourceSize.height, 24)
        XCTAssertEqual(trial.ports.epochs, [1, 2])
        XCTAssertEqual(trial.ports.stops, [1, 2])
        XCTAssertFalse(panel.isVisible)
        await trial.documents.closeView(handle.initialView)
    }

    @MainActor func testFocusChangePausesAndCancellationReclaimsPanels() async throws {
        let trial = try ScrollPanelFixture()
        let task = Task { try await trial.controller.run(reference: trial.reference) }
        defer { task.cancel() }
        let panel = try await trial.panel()
        panel.invoke?(.manual)
        try await trial.wait { panel.progressLabel == "已拼 24 px" }
        trial.controller.frontmost = { 42_425 }
        try await trial.wait { panel.heading == "已暂停" }
        XCTAssertEqual(trial.ports.stops, [1])
        XCTAssertTrue(panel.detail.contains("目标已变化"))
        XCTAssertTrue(panel.finish.isEnabled)
        task.cancel()
        try await trial.wait {
            trial.registry.windows(ownedBy: .session(trial.request.token.id)).isEmpty
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled capture produced a document")
        } catch { XCTAssertEqual((error as? ScreenPinError)?.code, .cancelled) }
    }

    @MainActor func testDiscardBeforeConfirmationClosesEveryPanelWithoutFrames() async throws {
        let trial = try ScrollPanelFixture()
        let task = Task { try await trial.controller.run(reference: trial.reference) }
        defer { task.cancel() }
        let panel = try await trial.panel()
        panel.discard.performClick(nil)
        try await trial.wait {
            trial.registry.windows(ownedBy: .session(trial.request.token.id)).isEmpty
        }
        do {
            _ = try await task.value
            XCTFail("Discarded selection produced a document")
        } catch { XCTAssertEqual((error as? ScreenPinError)?.code, .cancelled) }
        XCTAssertTrue(trial.ports.epochs.isEmpty)
        XCTAssertFalse(panel.isVisible)
    }
}

extension ChromeTrial {
    // macOS virtual key codes from HIToolbox Events.h. Exercise the default physical chord
    // independently of the production hotkey registration.
    private enum TestKey {
        static let ansiP: CGKeyCode = 0x23
        static let option: CGKeyCode = 0x3A
        static let control: CGKeyCode = 0x3B
    }

    func verifyPauseKey(_ panel: ScrollControlsPanel) async throws {
        try await wait {
            panel.progressLabel != "已拼 \(Int(request.region.pixels.height)) px"
                && panel.progressLabel.hasPrefix("已拼 ")
        }
        let before = try await fixture.read()
        let conflict = HotkeyService()
        defer { conflict.remove() }
        guard before.wheels > 0, before.offset < before.end, panel.detail.contains("⌃⌥P"),
            !conflict.registerPause({})
        else { throw ScreenPinError(.invalidInput, operation: "hotkeyNotRegistered") }
        let keys = try [true, false].map { down in
            let event = try XCTUnwrap(
                CGEvent(keyboardEventSource: nil, virtualKey: TestKey.ansiP, keyDown: down)
            )
            event.flags = [.maskControl, .maskAlternate]
            return event
        }
        if ProcessInfo.processInfo.environment["SCREENPIN_CHROME_INPUT"] == "hotkey" {
            try await waitForReceipt()
        }
        let sent = try await postInput(keys + releaseKeys(), panel: panel)
        try await wait { NSEvent.modifierFlags.intersection([.control, .option]).isEmpty }
        print("trial_modifiers_clear")
        try await checkStill(panel, sent: sent, before: before)
        panel.toggleCompatibility()
        panel.primary.performClick(nil)
        try await wait { panel.heading == "自动滚动中" }
        XCTAssertTrue(panel.detail.contains("⌃⌥P"))
        XCTAssertFalse(conflict.registerPause({}))
    }

    private func waitForReceipt() async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline {
            let reading = try await fixture.read()
            if reading.wheels == deliveries, deliveries >= 2, reading.offset > 0 { return }
            try await Task.sleep(for: .milliseconds(15))
        }
        throw ScreenPinError(.timeout, operation: "wheelReceipt")
    }

    private func checkStill(
        _ panel: ScrollControlsPanel,
        sent: Int,
        before: ChromeScrollFixture.Reading
    ) async throws {
        try await wait { panel.heading == "已暂停" }
        guard case .paused(let progress, .user) = await session.state else {
            throw ScreenPinError(.targetLost, operation: "notHotkeyPause")
        }
        try checkPauseReleased()
        let immediate = try await fixture.read()
        var paused = immediate
        if ProcessInfo.processInfo.environment["SCREENPIN_CHROME_INPUT"] == "inflight" {
            let deadline = ContinuousClock.now + .milliseconds(500)
            while paused.wheels < sent, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
                paused = try await fixture.read()
            }
        }
        print("trial_at_pause", sent, immediate, paused)
        XCTAssertEqual(paused.wheels, sent)
        XCTAssertEqual(deliveries, sent)
        try await Task.sleep(for: .seconds(5))
        let after = try await fixture.read()
        print("trial_hotkey", before, paused, after, progress.image, "seconds=5")
        guard paused == after, case .paused(let still, .user) = await session.state,
            still.image == progress.image
        else { throw ScreenPinError(.captureFailed, operation: "pauseMovement") }
        XCTAssertEqual(deliveries, sent)
        print("trial_stopped_posts", sent, deliveries)
    }

    func checkPauseReleased() throws {
        let probe = HotkeyService()
        defer { probe.remove() }
        guard probe.registerPause({}) else {
            throw ScreenPinError(.invalidInput, operation: "pauseNotReleased")
        }
        print("trial_hotkey_released")
    }
}

extension ChromeTrial {
    private func releaseKeys() throws -> [CGEvent] {
        try [TestKey.option, TestKey.control].map { code in
            let event = try XCTUnwrap(
                CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
            )
            event.flags = code == TestKey.option ? [.maskControl] : []
            return event
        }
    }
}

extension ChromeTrial {
    /// Independent 2× page motion with an odd backing-pixel displacement. No wheel is posted.
    func verifyFractionalScroll(_ panel: ScrollControlsPanel) async throws {
        panel.invoke?(.manual)
        try await wait { panel.heading == "向下滚动" }
        let start = try await fixture.read()
        XCTAssertEqual(start.offset, 0)
        try fixture.signal(step: 1)
        let limit = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(80))
            let page = try await fixture.read()
            if page.offset == 266.5, case .running(let progress) = await session.state,
                progress.image.revision > 1
            {
                print("trial_fractional", page, progress.image)
                panel.finish.performClick(nil)
                return
            }
        }
        throw ScreenPinError(.timeout, operation: "halfPointScroll")
    }
}
