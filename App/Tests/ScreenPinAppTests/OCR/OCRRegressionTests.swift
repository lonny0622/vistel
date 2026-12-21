import AppKit
import ScreenPinCore
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp
@testable import ScreenPinImaging

@MainActor final class OCRRegressionTests: XCTestCase {
    func testEmptyReturnsToEditingAndFinePrintHasHint() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let empty = try await fixture.openDocument(
            image: OCRImageFixture.page(height: 490, rows: [])
        )
        empty.editor.perform(.ocr)
        await empty.editor.ocr?.presentation?.value
        XCTAssertEqual(empty.editor.ocr?.status, .noText)
        XCTAssertTrue(empty.window.subtitle.contains("未识别到文字"))
        empty.editor.perform(.pen)
        XCTAssertEqual(empty.window.editorContent?.canvas.router.mode, .pen)
        XCTAssertNil(empty.editor.ocr?.view)
        let page = try OCRImageFixture.page(
            height: 5500,
            rows: [(30, "Small text English 2026"), (1045, "屏幕文字识别")],
            fontSize: 14
        )
        let fine = try await fixture.openDocument(image: page)
        fine.editor.perform(.ocr)
        await fine.editor.ocr?.presentation?.value
        let view = try XCTUnwrap(fine.editor.ocr?.view)
        XCTAssertFalse(view.lines.isEmpty)
        XCTAssertTrue(fine.window.subtitle.contains("细字"))
        fine.editor.perform(.zoomOut)
        XCTAssertEqual(view.key, fine.editor.ocr?.snapshot?.key)
        XCTAssertTrue(fine.window.subtitle.contains("细字"))
    }

    func testEditUndoAndCloseWhilePreparingSnapshot() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let page = try OCRImageFixture.page(height: 510, rows: [(50, "Example text")])
        let target = try await fixture.openDocument(image: page)
        let coordinator = try XCTUnwrap(target.editor.ocr)
        let crop = try PixelRect(x: 20, y: 50, width: 430, height: 360)
        for step in 0...2 {
            await fixture.gate.pauseNextCheckout()
            target.editor.perform(.ocr)
            let task = try XCTUnwrap(coordinator.presentation)
            let until = ContinuousClock.now + .seconds(3)
            while !(await fixture.gate.checkoutPaused), ContinuousClock.now < until {
                await Task.yield()
            }
            guard await fixture.gate.checkoutPaused else {
                return XCTFail("Snapshot did not start")
            }
            XCTAssertEqual(coordinator.status, .analyzing)
            switch step {
            case 0: target.editor.enqueue(.edit(.setCrop(crop)))
            case 1: target.editor.perform(.undo)
            default: target.window.close()
            }
            await fixture.gate.resumeCheckout()
            await task.value
            await target.editor.pending?.value
            XCTAssertNil(coordinator.result)
            XCTAssertNil(coordinator.view)
            XCTAssertNil(coordinator.snapshot)
            XCTAssertEqual(coordinator.status, .idle)
            if step < 2 {
                let state = try await fixture.documents.snapshot(target.id)
                XCTAssertEqual(state.contentRevision, UInt64(step + 2))
                XCTAssertEqual(state.crop.width, step == 0 ? 430 : 680)
            }
        }
        await fixture.windows.closeAll()
        let remaining = await fixture.images.chargedBytes
        XCTAssertEqual(remaining, 0)
    }

    func testCompetingWindowsAndCloseDuringVision() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let rows = stride(from: 60, through: 19950, by: 260).map { ($0, "Local example \($0)") }
        let first = try await fixture.openDocument(
            image: OCRImageFixture.page(height: 20000, rows: rows)
        )
        let second = try await fixture.openDocument(
            image: OCRImageFixture.page(height: 480, rows: [(55, "Second window")])
        )
        let ocr = try XCTUnwrap(first.editor.ocr)
        first.window.makeKeyAndOrderFront(nil)
        first.editor.perform(.ocr)
        let task = try XCTUnwrap(ocr.presentation)
        try await waitForQueue(busy: true)
        second.window.makeKeyAndOrderFront(nil)
        second.editor.perform(.ocr)
        await second.editor.ocr?.presentation?.value
        XCTAssertTrue(second.window.subtitle.contains("稍后重试"))
        XCTAssertEqual(second.window.editorContent?.canvas.router.mode, .select)
        XCTAssertNil(second.editor.ocr?.view)
        await fixture.windows.close(first.window)
        await task.value
        try await waitForQueue(busy: false)
        XCTAssertNil(ocr.view)
        XCTAssertNil(ocr.result)
        XCTAssertEqual(ocr.status, .idle)
        second.editor.perform(.ocr)
        await second.editor.ocr?.presentation?.value
        XCTAssertEqual(second.editor.ocr?.status, .ready)
        XCTAssertEqual(second.editor.ocr?.view?.key.documentID, second.id)
        await fixture.windows.closeAll()
        let bytes = await fixture.images.chargedBytes
        XCTAssertEqual(bytes, 0)
    }

    private func waitForQueue(busy: Bool) async throws {
        let until = ContinuousClock.now + .seconds(5)
        while ImageAnalysisQueue.shared.isBusy != busy && ContinuousClock.now < until {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(ImageAnalysisQueue.shared.isBusy, busy)
    }
}
