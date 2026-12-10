import AppKit
import XCTest

@testable import ScreenPinApp

final class StatusItemControllerTests: XCTestCase {
    @MainActor func testInstallsOneQuitMenuAndReleasesItOnRemoval() throws {
        let controller = StatusItemController()
        defer { controller.remove() }
        controller.install()
        let installed = try XCTUnwrap(controller.item)
        let action = try XCTUnwrap(installed.menu?.items.first)
        XCTAssertEqual(action.action, #selector(NSApplication.terminate(_:)))
        XCTAssertTrue(action.target === NSApplication.shared)
        controller.install()
        XCTAssertTrue(controller.item === installed)
        controller.remove()
        controller.remove()
        XCTAssertNil(controller.item)
        XCTAssertNil(installed.menu)
    }
}
