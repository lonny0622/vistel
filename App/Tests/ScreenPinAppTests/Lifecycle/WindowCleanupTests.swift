import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp

final class WindowCleanupTests: XCTestCase {
    @MainActor func testRepeatedOpenAndCloseReturnsVisibleWindowsToBaseline() async throws {
        let composition = CompositionRoot()
        let image = try DocumentImageFixture.make()
        let baseline = visibleWindows()
        for _ in 0..<12 {
            let window = try await composition.presentImage(image, origin: .screenshot)
            XCTAssertTrue(window.isVisible)
            XCTAssertTrue(composition.registry.foremostDocument === window)
            await composition.windows.close(window)
            XCTAssertNil(window.contentView)
            XCTAssertNil(composition.registry.foremostDocument)
            XCTAssertEqual(visibleWindows(), baseline)
        }
    }

    @MainActor func testClosingAllDocumentWindowsReleasesEntireImageBudget() async throws {
        let images = ImagePipeline()
        let documents = DocumentStore(raster: images)
        let registry = WindowRegistry()
        let output = ExportService(
            documents: documents,
            images: images,
            clipboard: ClipboardWriter(),
            files: FileImageWriter(protectedDirectory: .applicationSupportDirectory)
        )
        let coordinator = WindowCoordinator(
            documents: documents,
            images: images,
            registry: registry,
            output: output
        )
        let owner = LeaseOwner.operation(OperationID())
        let source = try await images.importImage(DocumentImageFixture.make(), owner: owner)
        let first = try await documents.create(image: source, origin: .clipboard)
        let second = try await documents.create(image: source, origin: .screenshot)
        await images.releaseAll(owner: owner)
        let firstWindow = try await coordinator.prepare(first)
        let secondWindow = try await coordinator.prepare(second)
        firstWindow.orderFront(nil)
        secondWindow.orderFront(nil)

        await coordinator.closeAll()
        XCTAssertFalse(firstWindow.isVisible)
        XCTAssertFalse(secondWindow.isVisible)
        XCTAssertTrue(registry.windows(ownedBy: .document(first.documentID)).isEmpty)
        XCTAssertTrue(registry.windows(ownedBy: .document(second.documentID)).isEmpty)
        await assertDocumentClosed(first.documentID, in: documents)
        await assertDocumentClosed(second.documentID, in: documents)
        let reusable = try await images.reserveBytes(
            Limits.rasterBudgetBytes,
            owner: .operation(OperationID())
        )
        XCTAssertEqual(reusable.byteCount, Limits.rasterBudgetBytes)
        await images.release(reusable.leaseID)
    }

    @MainActor private func visibleWindows() -> Set<ObjectIdentifier> {
        Set(NSApplication.shared.windows.filter(\.isVisible).map(ObjectIdentifier.init))
    }

    @MainActor private func assertDocumentClosed(_ id: DocumentID, in store: DocumentStore) async {
        do throws(ScreenPinError) {
            _ = try await store.snapshot(id)
            XCTFail("Expected the document to be closed")
        } catch { XCTAssertEqual(error.code, .notFound) }
    }
}
