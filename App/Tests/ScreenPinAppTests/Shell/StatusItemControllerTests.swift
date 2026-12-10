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
        XCTAssertEqual(installed.menu?.items.filter { $0.target === delegate }.count, 3)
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
}
