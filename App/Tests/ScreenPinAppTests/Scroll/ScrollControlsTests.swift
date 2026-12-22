import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp

final class ScrollControlsTests: XCTestCase {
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
        XCTAssertTrue(panel.detail.stringValue.contains("快捷键不可用"))
        XCTAssertEqual(panel.height.stringValue, "已拼 1120 px")
        var action: ScrollControlsPanel.Action?
        panel.invoke = { action = $0 }
        panel.primary.performClick(nil)
        XCTAssertEqual(action, .pause)
        panel.update(
            ScrollViewState(state: .paused(progress: running, reason: .targetChanged)),
            shortcut: false
        )
        XCTAssertTrue(panel.finish.isEnabled)
        XCTAssertEqual(panel.manual.title, "手动继续")
        XCTAssertTrue(panel.detail.stringValue.contains("原窗口"))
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

    @MainActor func testManualFlowPreviewsPausesResumesAndCreatesDocument() async throws {
        let trial = try ScrollPanelFixture()
        let task = Task { try await trial.controller.run(reference: trial.reference) }
        defer { task.cancel() }
        let panel = try await trial.panel()
        XCTAssertEqual(panel.heading.stringValue, ScrollViewState(state: .awaitingTarget).title)
        XCTAssertEqual(panel.height.stringValue, "选区参考")
        panel.manual.performClick(nil)
        try await trial.wait {
            panel.height.stringValue == "已拼 24 px" && panel.primary.title == "暂停"
        }
        let view = try XCTUnwrap(panel.preview.subviews.compactMap { $0 as? NSImageView }.first)
        XCTAssertNotNil(view.image)
        panel.primary.performClick(nil)
        try await trial.wait { panel.manual.title == "手动继续" && !panel.manual.isHidden }
        panel.manual.performClick(nil)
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
        panel.manual.performClick(nil)
        try await trial.wait { panel.height.stringValue == "已拼 24 px" }
        trial.controller.frontmost = { 42_425 }
        try await trial.wait { panel.heading.stringValue == "已暂停" }
        XCTAssertEqual(trial.ports.stops, [1])
        XCTAssertTrue(panel.detail.stringValue.contains("目标已变化"))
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
