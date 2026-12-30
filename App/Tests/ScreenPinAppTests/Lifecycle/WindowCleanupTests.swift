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

    // XCTest's single async wait can retain autoreleased windows throughout the trial.
    // Drain after each main run-loop turn as the application does between events.
    @MainActor func testHundredEditorAndPinCyclesReturnToBaseline() throws {
        var finished = false
        let trial = Task { @MainActor in
            defer { finished = true }
            do { try await exerciseWindows() } catch { XCTFail(String(describing: error)) }
        }
        let deadline = Date().addingTimeInterval(90)
        while !finished && Date() < deadline {
            autoreleasepool {
                _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
            }
        }
        if !finished {
            trial.cancel()
            XCTFail("Timed out waiting for lifecycle test")
        }
    }

    @MainActor private func exerciseWindows() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let baseline = visibleWindows()
        let image = try DocumentImageFixture.make()
        let objects = NSHashTable<NSObject>.weakObjects()
        for index in 1...100 {
            try Task.checkCancellation()
            let target = try await fixture.openDocument(image: image)
            track(target.window, objects)
            let pin = try await fixture.windows.transferToPin(target.window)
            track(pin, objects)
            XCTAssertTrue(pin.isVisible)
            XCTAssertNotNil(pin.editorContent?.canvas.menu)
            pin.editorContent?.canvas.setZoom(index.isMultiple(of: 2) ? 0.1 : 8)
            pin.toggleTop()
            let start = ContinuousClock.now
            await fixture.windows.close(pin)
            await fixture.windows.closeAll()
            XCTAssertLessThan(start.duration(to: .now), .seconds(1))
            XCTAssertEqual(fixture.registry.count, 0)
            XCTAssertEqual(visibleWindows(), baseline)
            XCTAssertNil(pin.contentView)
            await assertDocumentClosed(target.id, in: fixture.documents)
            try await verifyBudget(fixture.images)
            if index.isMultiple(of: 10) {
                try await Task.sleep(for: .milliseconds(150))
                let rss = try residentBytes()
                print("pin_cycle", index, "rss_bytes", rss, "registered", fixture.registry.count)
            }
        }
        let deadline = ContinuousClock.now + .seconds(3)
        while !objects.allObjects.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(
            objects.allObjects.isEmpty,
            "Closed windows, views and menus must be released"
        )
        print("pin_end", objects.allObjects.count, NSApp.windows.count, try residentBytes())
    }

    @MainActor private func verifyBudget(_ images: ImagePipeline) async throws {
        let reserve = try await images.reserveBytes(
            Limits.rasterBudgetBytes,
            owner: .operation(OperationID())
        )
        await images.release(reserve.leaseID)
    }

    @MainActor private func track(_ window: EditorWindow, _ objects: NSHashTable<NSObject>) {
        objects.add(window)
        guard let content = window.editorContent else { return }
        objects.add(content)
        objects.add(content.toolbar)
        objects.add(content.options)
        objects.add(content.canvas)
        objects.add(content.canvas.menu)
        objects.add(content.toolbar.buttons[.close])
    }

    private func residentBytes() throws -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(
            MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size
        )
        let capacity = Int(count)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) { fields in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), fields, &count)
            }
        }
        guard result == KERN_SUCCESS else { throw ScreenPinError(.ioFailed, operation: "taskInfo") }
        return UInt64(info.resident_size)
    }

    @MainActor private func visibleWindows() -> Set<ObjectIdentifier> {
        autoreleasepool {
            Set(NSApplication.shared.windows.filter(\.isVisible).map(ObjectIdentifier.init))
        }
    }

    @MainActor private func assertDocumentClosed(_ id: DocumentID, in store: DocumentStore) async {
        do throws(ScreenPinError) {
            _ = try await store.snapshot(id)
            XCTFail("Expected the document to be closed")
        } catch { XCTAssertEqual(error.code, .notFound) }
    }
}
