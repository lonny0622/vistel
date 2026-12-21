import AppKit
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
