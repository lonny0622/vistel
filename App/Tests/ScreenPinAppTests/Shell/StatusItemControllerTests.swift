import AppKit
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp

final class StatusItemControllerTests: XCTestCase {
    @MainActor func testInstallsOneQuitMenuAndReleasesItOnRemoval() throws {
        let controller = StatusItemController()
        let delegate = AppDelegate()
        defer { controller.remove() }
        let menu = delegate.makeStatusMenu()
        controller.install(menu: menu)
        let installed = try XCTUnwrap(controller.item)
        let action = try XCTUnwrap(installed.menu?.items.last)
        XCTAssertEqual(action.action, #selector(NSApplication.terminate(_:)))
        XCTAssertTrue(action.target === NSApplication.shared)
        XCTAssertEqual(installed.menu?.items.filter { $0.target === delegate }.count, 7)
        XCTAssertNotNil(menu.item(withTitle: "长截图"))
        controller.install(menu: NSMenu())
        XCTAssertTrue(controller.item === installed)
        controller.remove()
        controller.remove()
        XCTAssertNil(controller.item)
        XCTAssertNil(installed.menu)
    }

    @MainActor private final class AccessState {
        var requests = 0
        var links: [String] = []
        var granted = false
    }

    @MainActor private func verifyDeniedAccess(
        _ panel: SettingsWindowController,
        state: AccessState
    ) {
        XCTAssertTrue(panel.request.isEnabled)
        XCTAssertTrue(panel.status.stringValue.contains("未允许"))
        XCTAssertEqual(state.requests, 0)
        XCTAssertTrue(state.links.isEmpty)
        panel.request.performClick(nil)
        XCTAssertEqual(state.requests, 1)
        XCTAssertTrue(state.links.isEmpty)
        panel.recordingSettings.performClick(nil)
        XCTAssertTrue(panel.guidance.stringValue.contains("无法直接打开"))
        XCTAssertTrue(panel.guidance.stringValue.contains("隐私与安全性 → 屏幕录制"))
        panel.scrollSettings.performClick(nil)
        XCTAssertEqual(
            state.links,
            [
                "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            ]
        )
        XCTAssertTrue(panel.scrollStatus.stringValue.contains("未允许"))
    }

    @MainActor func testPermissionLinksRequireClickAndRecoverAfterDenial() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let settings = SettingsController(
            root: fixture.directory,
            windows: fixture.windows,
            documents: fixture.documents,
            images: fixture.images
        )
        let state = AccessState()
        let access = SettingsWindowController.Access(
            recording: { state.granted },
            accessibility: { state.granted },
            events: { false },
            request: { state.requests += 1 },
            open: { pane in
                state.links.append(pane.url?.absoluteString ?? "")
                return pane == .accessibility
            }
        )
        let panel = SettingsWindowController(
            registry: fixture.registry,
            settings: settings,
            access: access
        )
        panel.show()
        defer { panel.request.window?.close() }
        verifyDeniedAccess(panel, state: state)
        state.granted = true
        panel.refresh()
        XCTAssertFalse(panel.request.isEnabled)
        XCTAssertTrue(panel.status.stringValue.contains("已允许"))
        XCTAssertTrue(panel.scrollStatus.stringValue.contains("事件投递受限"))
        XCTAssertEqual(state.requests, 1)
        XCTAssertEqual(state.links.count, 2)
        let content = try XCTUnwrap(panel.request.window?.contentView)
        content.layoutSubtreeIfNeeded()
        for button in [panel.request, panel.recordingSettings, panel.scrollSettings] {
            XCTAssertTrue(content.bounds.contains(button.convert(button.bounds, to: content)))
            XCTAssertGreaterThanOrEqual(button.frame.width, button.intrinsicContentSize.width)
        }
    }

    @MainActor func testReopenAndSettingsReuseTheirWindows() throws {
        let application = NSApplication.shared
        let delegate = try XCTUnwrap(application.delegate as? AppDelegate)
        XCTAssertFalse(
            delegate.applicationShouldHandleReopen(application, hasVisibleWindows: false)
        )
        let panel = try XCTUnwrap(application.windows.first { $0.isVisible && $0.title == "屏笺" })
        XCTAssertFalse(delegate.applicationShouldHandleReopen(application, hasVisibleWindows: true))
        XCTAssertTrue(application.windows.first { $0.isVisible && $0.title == "屏笺" } === panel)

        let menu = delegate.makeStatusMenu()
        let index = try XCTUnwrap(menu.items.firstIndex { $0.title == "设置…" })
        menu.performActionForItem(at: index)
        let settings = try XCTUnwrap(
            application.windows.first { $0.isVisible && $0.title == "屏笺设置" }
        )
        defer { settings.close() }
        menu.performActionForItem(at: index)
        XCTAssertTrue(application.windows.first { $0.isVisible && $0.title == "屏笺设置" } === settings)
    }

    @MainActor func testNativeMenuTrackingCancelsAndLeavesTheMainPanelUsable() throws {
        let app = NSApplication.shared
        let delegate = try XCTUnwrap(app.delegate as? AppDelegate)
        _ = delegate.applicationShouldHandleReopen(app, hasVisibleWindows: true)
        let panel = try XCTUnwrap(app.windows.first { $0.isVisible && $0.title == "屏笺" })
        let content = try XCTUnwrap(panel.contentView)
        let menu = delegate.makeStatusMenu()
        let tracking = NativeMenuTrackingTrial()
        menu.delegate = tracking
        menu.popUp(positioning: nil, at: NSPoint(x: 10, y: 10), in: content)
        XCTAssertTrue(tracking.didStart)
        XCTAssertTrue(tracking.didEnd)
        XCTAssertTrue(panel.isVisible)
    }
}

@MainActor private final class NativeMenuTrackingTrial: NSObject, NSMenuDelegate {
    private(set) var didStart = false
    private(set) var didEnd = false

    func menuWillOpen(_ menu: NSMenu) {
        didStart = true
        let cancel = Timer(
            timeInterval: 0.05,
            target: self,
            selector: #selector(cancelTracking(_:)),
            userInfo: menu,
            repeats: false
        )
        RunLoop.main.add(cancel, forMode: .eventTracking)
        RunLoop.main.add(cancel, forMode: .common)
    }

    func menuDidClose(_ menu: NSMenu) { didEnd = true }

    @objc private func cancelTracking(_ timer: Timer) {
        (timer.userInfo as? NSMenu)?.cancelTracking()
    }
}
