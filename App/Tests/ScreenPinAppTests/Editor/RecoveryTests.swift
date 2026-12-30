import AppKit
import ScreenPinCore
import XCTest

@testable import ScreenPinApp

final class RecoveryTests: XCTestCase {
    @MainActor private func controller(_ fixture: DocumentOutputFixture, root: URL) async
        -> SettingsController
    {
        let settings = SettingsController(
            root: root,
            windows: fixture.windows,
            documents: fixture.documents,
            images: fixture.images
        )
        settings.start()
        await settings.transition?.value
        return settings
    }

    @MainActor func testCaptureSettingsRememberExitAndValidateShortcut() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let settings = await controller(fixture, root: fixture.directory)
        let panel = SettingsWindowController(registry: fixture.registry, settings: settings)
        panel.refresh()
        XCTAssertEqual(panel.recorder.title, "F1")
        XCTAssertNil(ShortcutRecorder.shortcut(code: 1, flags: .shift))
        XCTAssertEqual(ShortcutRecorder.shortcut(code: 122, flags: .function), .defaultCapture)
        let custom = try XCTUnwrap(ShortcutRecorder.shortcut(code: 1, flags: [.command, .shift]))
        XCTAssertEqual(ShortcutRecorder.label(custom), "⇧⌘S")
        settings.saveCapture(key: Hotkey(keyCode: 35, modifiers: 6144))
        XCTAssertEqual(settings.captureKey, .defaultCapture)
        XCTAssertFalse(settings.shortcutMessage.isEmpty)
        panel.confirm.performClick(nil)
        await settings.transition?.value
        XCTAssertFalse(settings.confirmExit)
        let restored = await controller(fixture, root: fixture.directory)
        var exited = false
        let target = try await fixture.openDocument()
        restored.requestExit(from: target.window) { exited = true }
        XCTAssertTrue(exited)
        XCTAssertNil(target.window.attachedSheet)
    }

    @MainActor func testRecoveryToggleAndCleanupPreserveWindows() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        let pin = try await fixture.windows.transferToPin(target.window)
        let settings = await controller(fixture, root: fixture.directory)
        let panel = SettingsWindowController(registry: fixture.registry, settings: settings)
        panel.refresh()
        XCTAssertEqual(panel.restore.state, .off)
        panel.restore.performClick(nil)
        await settings.transition?.value
        XCTAssertEqual(panel.restore.state, .on)
        guard case .loaded(let manifest, .current) = try await settings.store.loadRecovery() else {
            return XCTFail("开启后应立即保存")
        }
        XCTAssertEqual(manifest.pins.map(\.pinID), [pin.pinID])
        panel.show()
        panel.restore.performClick(nil)
        let window = try XCTUnwrap(panel.restore.window)
        let cancel = try XCTUnwrap(window.attachedSheet)
        window.endSheet(cancel, returnCode: .alertFirstButtonReturn)
        await Task.yield()
        XCTAssertTrue(settings.enabled)
        panel.restore.performClick(nil)
        let approve = try XCTUnwrap(window.attachedSheet)
        window.endSheet(approve, returnCode: .alertSecondButtonReturn)
        let deadline = ContinuousClock.now + .seconds(2)
        while settings.enabled, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        await settings.transition?.value
        XCTAssertEqual(panel.restore.state, .off)
        XCTAssertTrue(pin.isVisible)
        let result = try await settings.store.loadRecovery()
        XCTAssertEqual(result, .disabled)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: fixture.directory.appending(path: "Recovery/manifest.json").path
            )
        )
        await settings.finish()
    }

    @MainActor func testRecoveryDebounceAndFinalFlush() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        let pin = try await fixture.windows.transferToPin(target.window)
        let settings = await controller(fixture, root: fixture.directory)
        settings.setEnabled(true)
        await settings.transition?.value
        pin.toggleTop()
        pin.editorContent?.canvas.setZoom(2)
        await settings.saving?.value
        guard case .loaded(let saved, .current) = try await settings.store.loadRecovery() else {
            return XCTFail("应保存视口")
        }
        XCTAssertEqual(saved.pins.first?.viewport.zoom, 2)
        XCTAssertEqual(saved.pins.first?.isAlwaysOnTop, false)
        await fixture.windows.close(pin)
        await settings.finish()
        guard case .loaded(let final, .current) = try await settings.store.loadRecovery() else {
            return XCTFail("关闭后应保存空清单")
        }
        XCTAssertTrue(final.pins.isEmpty)
    }
}

extension RecoveryTests {
    @MainActor func testRecoveryRestartsEditedPinWithNoHistory() async throws {
        let initial = try DocumentOutputFixture(diskFull: false)
        let next = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock {
            try await initial.cleanUp()
            try await next.cleanUp()
        }
        let target = try await initial.openDocument()
        let pin = try await initial.windows.transferToPin(target.window)
        let settings = await controller(initial, root: initial.directory)
        settings.setEnabled(true)
        await settings.transition?.value
        let crop = try PixelRect(x: 0, y: 0, width: 1, height: 2)
        let mark = Annotation(kind: .rectangle(rect: crop, stroke: StrokeStyle()))
        pin.commands?.enqueue(.edit(.setCrop(crop)))
        await pin.commands?.pending?.value
        pin.commands?.enqueue(.edit(.add(mark)))
        await pin.commands?.pending?.value
        pin.editorContent?.canvas.setZoom(4)
        pin.toggleTop()
        await settings.finish()
        await initial.windows.closeAll()
        let restarted = await controller(next, root: initial.directory)
        let windows = next.registry.windows(ownedBy: .document(target.id))
        let restored = try XCTUnwrap(windows.first as? PinWindow)
        XCTAssertEqual(restored.pinID, pin.pinID)
        XCTAssertEqual(restored.level, .normal)
        XCTAssertEqual(restored.editorContent?.canvas.zoom, 4)
        let snapshot = try await next.documents.snapshot(target.id)
        XCTAssertEqual(snapshot.origin, .restored)
        XCTAssertEqual(snapshot.annotations, [mark])
        XCTAssertEqual(snapshot.crop, crop)
        XCTAssertEqual(snapshot.contentRevision, 3)
        let history = try await next.documents.historyState(target.id)
        XCTAssertFalse(history.canUndo || history.canRedo)
        await restarted.finish()
    }

    @MainActor func testRecoveryBadBlobIsolatedAndOfflineFrameMapped() async throws {
        let initial = try DocumentOutputFixture(diskFull: false)
        let next = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock {
            try await initial.cleanUp()
            try await next.cleanUp()
        }
        for _ in 0..<2 {
            let target = try await initial.openDocument()
            _ = try await initial.windows.transferToPin(target.window)
        }
        let settings = await controller(initial, root: initial.directory)
        settings.setEnabled(true)
        await settings.transition?.value
        await settings.finish()
        await initial.windows.closeAll()
        let url = initial.directory.appending(path: "Recovery/manifest.json")
        try corruptFirstBlobAndMoveOther(url)
        let data = try Data(contentsOf: url)
        let restarted = await controller(next, root: initial.directory)
        XCTAssertTrue(restarted.message.contains("1 张"))
        let pins = try next.windows.recoveryPins()
        XCTAssertEqual(pins.count, 1)
        let pin = try XCTUnwrap(pins.first)
        let screen = try XCTUnwrap(NSScreen.main)
        let frame = pin.windowFrame
        XCTAssertTrue(
            screen.visibleFrame.contains(
                CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
            )
        )
        await restarted.finish()
        XCTAssertEqual(try Data(contentsOf: url), data)
    }

    private func corruptFirstBlobAndMoveOther(_ url: URL) throws {
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        )
        var pins = try XCTUnwrap(json["pins"] as? [[String: Any]])
        guard pins.count == 2 else { return XCTFail("Missing pins") }
        var doc = try XCTUnwrap(pins[0]["document"] as? [String: Any])
        var blob = try XCTUnwrap(doc["blob"] as? [String: Any])
        let name = String(repeating: "a", count: 64)
        blob["sha256"] = name
        blob["name"] = name + ".png"
        let bad = url.deletingLastPathComponent().appending(path: "blobs").appending(
            path: name + ".png"
        )
        try Data([0]).write(to: bad)
        doc["blob"] = blob
        pins[0]["document"] = doc
        pins[1]["displayHint"] = UUID().uuidString
        pins[1]["windowFrame"] = ["x": -9000, "y": 4100, "width": 510, "height": 420]
        json["pins"] = pins
        try JSONSerialization.data(withJSONObject: json).write(to: url)
    }
}

extension RecoveryTests {
    @MainActor func testFinishDrainsCancelledSaveBeforeFinalSnapshot() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        let pin = try await fixture.windows.transferToPin(target.window)
        let settings = await controller(fixture, root: fixture.directory)
        settings.setEnabled(true)
        await settings.transition?.value
        await fixture.gate.pauseNextCheckout()
        pin.toggleTop()
        let deadline = ContinuousClock.now + .seconds(3)
        while await !fixture.gate.checkoutPaused {
            guard ContinuousClock.now < deadline else { return XCTFail("Save did not start") }
            try await Task.sleep(for: .milliseconds(10))
        }
        pin.editorContent?.canvas.setZoom(2)
        pin.editorContent?.canvas.setZoom(3)
        var finished = false
        let finish = Task {
            await settings.finish()
            finished = true
        }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(finished)
        let paused = await fixture.gate.checkoutPaused
        XCTAssertTrue(paused)
        await fixture.gate.resumeCheckout()
        await finish.value
        guard case .loaded(let result, .current) = try await settings.store.loadRecovery() else {
            return XCTFail("Missing final snapshot")
        }
        XCTAssertEqual(result.generation, 2)
        XCTAssertEqual(result.pins.first?.viewport.zoom, 3)
        XCTAssertEqual(result.pins.first?.isAlwaysOnTop, false)
    }

    @MainActor func testFinishWaitsForPendingPinEdits() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        let pin = try await fixture.windows.transferToPin(target.window)
        let settings = await controller(fixture, root: fixture.directory)
        settings.setEnabled(true)
        await settings.transition?.value
        let crop = try PixelRect(x: 0, y: 0, width: 1, height: 2)
        pin.commands?.enqueue(.edit(.setCrop(crop)))
        await settings.finish()
        guard case .loaded(let result, .current) = try await settings.store.loadRecovery() else {
            return XCTFail("Missing edited snapshot")
        }
        XCTAssertEqual(result.pins.first?.document.crop, crop)
    }
}

extension RecoveryTests {
    @MainActor func testSuppressionSurvivesTransitionWithoutReencodingUnchangedPins() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let settings = await controller(fixture, root: fixture.directory)
        let target = try await fixture.openDocument()
        let pin = try await fixture.windows.transferToPin(target.window)
        settings.setEnabled(true)
        settings.suppressExitConfirmation()
        await settings.transition?.value
        await settings.transition?.value
        XCTAssertFalse(settings.confirmExit)
        let manifest = fixture.directory.appending(path: "Recovery/manifest.json")
        let before = try Data(contentsOf: manifest)
        settings.saveCapture(confirm: true)
        await settings.transition?.value
        await settings.saving?.value
        XCTAssertEqual(try Data(contentsOf: manifest), before)
        settings.saveCapture(confirm: true)
        pin.toggleTop()
        settings.suppressExitConfirmation()
        await settings.finish()
        guard case .ready(let saved) = try await settings.store.loadSettings(),
            case .loaded(let final, .current) = try await settings.store.loadRecovery()
        else { return XCTFail("Missing committed settings") }
        XCTAssertFalse(saved.draft.capture.confirmCaptureExit)
        XCTAssertEqual(final.pins.first?.isAlwaysOnTop, false)
        XCTAssertEqual(final.generation, 2)
    }
}
