import AppKit
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform
import UniformTypeIdentifiers
import XCTest

@testable import ScreenPinApp
@testable import ScreenPinApplication

final class DocumentOutputTests: XCTestCase {
    @MainActor func testDocumentContextMenuCopiesAndCloses() async throws {
        let fixture = try makeFixture()
        let target = try await fixture.openDocument()
        let menu = try XCTUnwrap(target.window.contentView?.menu)
        let index = try XCTUnwrap(menu.items.firstIndex { $0.title == "复制并关闭" })
        menu.performActionForItem(at: index)
        let deadline = ContinuousClock.now + .seconds(3)
        while target.window.isVisible, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(target.window.isVisible)
        XCTAssertEqual(fixture.clipboard.writes, 1)
        XCTAssertEqual(fixture.board.pasteboardItems?.first?.types, [.png])
    }

    @MainActor func testInlineDoubleClickOnlyClosesAfterWrite() async throws {
        let fixture = try makeFixture()
        let target = try await fixture.openDocument()
        try DocumentImageFixture.installInline(in: target.window)
        let event = try XCTUnwrap(
            NSEvent.mouseEvent(
                with: .leftMouseDown,
                location: CGPoint(x: 170, y: 330),
                modifierFlags: [],
                timestamp: 0,
                windowNumber: target.window.windowNumber,
                context: nil,
                eventNumber: 2,
                clickCount: 2,
                pressure: 1
            )
        )
        fixture.clipboard.rejectsWrites = true
        target.window.sendEvent(event)
        let limit = ContinuousClock.now + .seconds(3)
        while target.window.subtitle.isEmpty && ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(target.window.subtitle.contains("失败"))
        XCTAssertTrue(target.window.isVisible)
        fixture.clipboard.rejectsWrites = false
        target.window.sendEvent(event)
        while target.window.isVisible && ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(target.window.isVisible)
        XCTAssertNotNil(fixture.board.data(forType: .png))
    }

    @MainActor func testCopyAndCloseClosesOnlyTheExportedViewAndKeepsPNG() async throws {
        let fixture = try makeFixture()
        let target = try await fixture.openDocument()
        let other = try await fixture.openDocument()
        let receipt = try await target.editor.copyAndClose(target.request)
        XCTAssertEqual(receipt.revision, 1)
        XCTAssertFalse(target.window.isVisible)
        XCTAssertNil(target.window.contentView)
        XCTAssertTrue(other.window.isVisible)
        let replay = try await fixture.output.copyImage(target.request)
        XCTAssertEqual(receipt, replay)
        XCTAssertEqual(fixture.clipboard.writes, 1)
        let size = try await fixture.clipboardSize()
        XCTAssertEqual(size, try PixelSize(width: 2, height: 2))
    }

    @MainActor func testClipboardAndDiskFullFailuresKeepDocumentsAndPreviousOutputs() async throws {
        let fixture = try makeFixture(diskFull: true)
        let target = try await fixture.openDocument()
        _ = try ClipboardWriter(pasteboard: fixture.board).writeText("previous fixture")
        fixture.clipboard.rejectsWrites = true
        do throws(ScreenPinError) {
            _ = try await target.editor.copyAndClose(target.request)
            XCTFail("Expected the simulated clipboard failure")
        } catch { XCTAssertEqual(error.code, .clipboardFailed) }
        XCTAssertEqual(fixture.board.string(forType: .string), "previous fixture")
        XCTAssertTrue(target.window.isVisible)

        let file = fixture.directory.appendingPathComponent("old.png")
        let old = Data("previous file fixture".utf8)
        try old.write(to: file)
        let save = ImageExportRequest(
            actionID: ActionID(),
            documentID: target.id,
            expectedRevision: 1,
            format: .png
        )
        do throws(ScreenPinError) {
            _ = try await fixture.output.saveImage(save, to: file)
            XCTFail("Expected the simulated out-of-space write to fail")
        } catch {
            XCTAssertEqual(error.code, .ioFailed)
            XCTAssertEqual(error.operation, "injectedDiskFull")
        }
        XCTAssertEqual(try Data(contentsOf: file), old)
        XCTAssertTrue(target.window.isVisible)
        let current = try await fixture.documents.snapshot(target.id)
        XCTAssertEqual(current.contentRevision, 1)
    }

    @MainActor func testEditDuringExportKeepsTheNewVersionAndMergesDuplicateActions() async throws {
        let fixture = try makeFixture()
        let target = try await fixture.openDocument()
        let crop = try PixelRect(x: 1, y: 0, width: 1, height: 2)
        let edit = EditTransaction(
            actionID: ActionID(),
            expectedRevision: 1,
            mutations: [.setCrop(crop)]
        )
        await fixture.gate.pauseNextCheckout()
        let copying = Task { try await target.editor.copyAndClose(target.request) }
        await fixture.gate.waitForCheckout()
        let duplicate = Task { try await fixture.output.copyImage(target.request) }
        let committed: DocumentSnapshot
        do { committed = try await fixture.documents.apply(edit, to: target.id) } catch {
            await fixture.gate.resumeCheckout()
            throw error
        }
        await fixture.gate.resumeCheckout()
        let first = try await copying.value
        let second = try await duplicate.value
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.revision, 1)
        XCTAssertEqual(fixture.clipboard.writes, 1)
        XCTAssertTrue(target.window.isVisible)
        XCTAssertEqual(target.window.subtitle, "已复制较早版本，当前图像保持打开。")
        let current = try await fixture.documents.snapshot(target.id)
        XCTAssertEqual(current, committed)
        XCTAssertEqual(committed.contentRevision, 2)
        let copiedSize = try await fixture.clipboardSize()
        XCTAssertEqual(copiedSize, try PixelSize(width: 2, height: 2))
    }

    @MainActor func testSaveWritesTheGoldenCroppedPNGWithoutClosing() async throws {
        let fixture = try makeFixture()
        let target = try await fixture.openDocument()
        let crop = try PixelRect(x: 1, y: 0, width: 1, height: 2)
        let edit = EditTransaction(
            actionID: ActionID(),
            expectedRevision: 1,
            mutations: [.setCrop(crop)]
        )
        _ = try await fixture.documents.apply(edit, to: target.id)
        let request = ImageExportRequest(
            actionID: ActionID(),
            documentID: target.id,
            expectedRevision: 2,
            format: .png
        )
        let file = fixture.directory.appendingPathComponent("crop.png")
        let receipt = try await fixture.output.saveImage(request, to: file)
        XCTAssertEqual(receipt.destination, .file(file))
        XCTAssertEqual(receipt.revision, 2)
        let owner = LeaseOwner.operation(OperationID())
        let decoded = try await fixture.images.decode(
            .external(Data(contentsOf: file)),
            owner: owner
        )
        let image = try await fixture.images.presentationCGImage(decoded)
        XCTAssertEqual(
            try XCTUnwrap(image.dataProvider?.data) as Data,
            Data([0, 255, 0, 255, 255, 255, 255, 255])
        )
        XCTAssertEqual(decoded.size, try PixelSize(width: 1, height: 2))
        await fixture.images.releaseAll(owner: owner)
        XCTAssertTrue(target.window.isVisible)
    }

    @MainActor func testCancellingNativeSavePanelLeavesTheDocumentOpen() async throws {
        let fixture = try makeFixture()
        let target = try await fixture.openDocument()
        let choosing = Task {
            await target.editor.chooseDestination(type: .png, directory: fixture.directory)
        }
        let deadline = ContinuousClock.now + .seconds(3)
        while target.editor.savePanel == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        guard let panel = target.editor.savePanel else {
            choosing.cancel()
            XCTFail("Save panel did not open")
            return
        }
        XCTAssertTrue(fixture.windows.hasSavePanel)
        panel.cancel(nil)
        let destination = await choosing.value
        XCTAssertNil(destination)
        XCTAssertFalse(fixture.windows.hasSavePanel)
        XCTAssertTrue(target.window.isVisible)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: fixture.directory.path),
            []
        )
    }

    @MainActor private func makeFixture(diskFull: Bool = false) throws -> DocumentOutputFixture {
        let fixture = try DocumentOutputFixture(diskFull: diskFull)
        addTeardownBlock { try await fixture.cleanUp() }
        return fixture
    }
}

extension DocumentOutputTests {
    @MainActor func testPrivateEditorExportsReleaseFinishedReceipts() async throws {
        let fixture = try makeFixture()
        let target = try await fixture.openDocument()
        let replayable = try await fixture.output.copyImage(target.request)
        for count in 2...51 {
            target.editor.copyImage(nil)
            await target.editor.action?.value
            XCTAssertEqual(fixture.clipboard.writes, count)
            let retained = await fixture.output.actionCount
            XCTAssertEqual(retained, 1)
        }
        let replay = try await fixture.output.copyImage(target.request)
        XCTAssertEqual(replayable, replay)
        XCTAssertEqual(fixture.clipboard.writes, 51)
        fixture.clipboard.rejectsWrites = true
        target.editor.copyImage(nil)
        await target.editor.action?.value
        let afterFailure = await fixture.output.actionCount
        XCTAssertEqual(afterFailure, 1)
        await fixture.output.finishAction(target.request.actionID)
        let retained = await fixture.output.actionCount
        XCTAssertEqual(retained, 0)
    }
}

extension DocumentOutputTests {
    @MainActor func testExportLimitRetainsRetriesAndResumesAfterAcknowledgement() async throws {
        let fixture = try makeFixture()
        let target = try await fixture.openDocument()
        let receipt = try await fixture.output.copyImage(target.request)
        let missing = DocumentID()
        for _ in 1..<Limits.maxPendingReceipts {
            let request = ImageExportRequest(
                actionID: ActionID(),
                documentID: missing,
                expectedRevision: 1,
                format: .png
            )
            do {
                _ = try await fixture.output.copyImage(request)
                XCTFail("Unexpected export")
            } catch { XCTAssertEqual(error.code, .notFound) }
        }
        let next = ImageExportRequest(
            actionID: ActionID(),
            documentID: target.id,
            expectedRevision: 1,
            format: .png
        )
        do {
            _ = try await fixture.output.copyImage(next)
            XCTFail("Expected pending limit")
        } catch { XCTAssertEqual(error.code, .resourceLimit) }
        let duplicate = try await fixture.output.copyImage(target.request)
        XCTAssertEqual(duplicate, receipt)
        XCTAssertEqual(fixture.clipboard.writes, 1)
        await fixture.output.finishAction(target.request.actionID)
        _ = try await fixture.output.copyImage(next)
        XCTAssertEqual(fixture.clipboard.writes, 2)
        await fixture.output.cancelAndWait()
        let count = await fixture.output.actionCount
        XCTAssertEqual(count, 0)
    }
}
