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
        panel.restore.performClick(nil)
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
        try await Task.sleep(for: .milliseconds(800))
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
