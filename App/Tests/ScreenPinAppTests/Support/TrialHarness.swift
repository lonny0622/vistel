#if SCREENPIN_BENCHMARK
    import AppKit
    import ScreenPinApplication
    import ScreenPinCore
    import ScreenPinMacPlatform
    import XCTest

    @testable import ScreenPinApp
    @testable import ScreenPinImaging

    enum TrialHarness {
        static func sampleMemory(_ index: Int) throws {
            var info = task_vm_info_data_t()
            let capacity = MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size
            var count = mach_msg_type_number_t(capacity)
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) { buffer in
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), buffer, &count)
                }
            }
            guard result == KERN_SUCCESS else {
                throw ScreenPinError(.ioFailed, operation: "taskVMInfo")
            }
            print(
                "bench_vm",
                index,
                info.phys_footprint,
                info.resident_size,
                info.internal,
                info.external,
                info.compressed,
                info.reusable,
                info.device,
                info.purgeable_volatile_resident,
                info.purgeable_volatile_pmap,
                info.ledger_purgeable_volatile,
                info.ledger_phys_footprint_peak
            )
        }

        @MainActor static func run(_ operation: @escaping @MainActor () async throws -> Void) {
            var done = false
            let run = Task { @MainActor in
                defer { done = true }
                do { try await operation() } catch { XCTFail(String(describing: error)) }
            }
            let deadline = Date().addingTimeInterval(160)
            while !done && Date() < deadline {
                autoreleasepool {
                    _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
                }
            }
            if !done {
                run.cancel()
                XCTFail("Memory trial timed out")
            }
        }
        static func residentBytes() throws -> UInt64 {
            var info = mach_task_basic_info()
            var count = mach_msg_type_number_t(
                MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size
            )
            let capacity = Int(count)
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) { buffer in
                    task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), buffer, &count)
                }
            }
            guard result == KERN_SUCCESS else {
                throw ScreenPinError(.ioFailed, operation: "taskInfo")
            }
            return UInt64(info.resident_size)
        }
    }

    extension PerformanceTrialTests {
        @MainActor func testMemory() throws {
            let trial = try XCTUnwrap(ProcessInfo.processInfo.environment["SCREENPIN_BENCHMARK"])
            guard
                [
                    "analysis", "control", "soak", "windows", "recognition", "overlay", "inline",
                    "inlineControl", "inlineRecognition",
                ].contains(trial)
            else { return XCTFail("Missing memory mode") }
            print("bench_pid", ProcessInfo.processInfo.processIdentifier, trial)
            TrialHarness.run { try await self.memory(trial) }
        }

        @MainActor private func memory(_ trial: String) async throws {
            let fixture = try DocumentOutputFixture(diskFull: false)
            addTeardownBlock { try await fixture.cleanUp() }
            let image = try benchmarkImage(width: 2000, height: 1000)
            print("bench_rss_baseline", try TrialHarness.residentBytes())
            let objects = NSHashTable<AnyObject>.weakObjects()
            let count = ["analysis", "control"].contains(trial) ? 35 : 105
            for index in 0..<count {
                let target = try await fixture.openDocument(image: image)
                if trial.hasPrefix("inline") {
                    try DocumentImageFixture.installInline(in: target.window)
                }
                let coordinator = try XCTUnwrap(target.editor.ocr)
                objects.add(target.window)
                objects.add(coordinator)
                try await exerciseOCR(trial, target: target, fixture: fixture, objects: objects)
                target.window.displayIfNeeded()
                let charged = await fixture.images.chargedBytes
                let rss = try TrialHarness.residentBytes()
                coordinator.stop()
                try await waitForQueue(busy: false)
                await fixture.windows.close(target.window)
                XCTAssertEqual(fixture.registry.count, 0)
                let after = await fixture.images.chargedBytes
                let leases = await fixture.images.activeLeaseCount
                XCTAssertEqual(after, 0)
                XCTAssertEqual(leases, 0)
                let remaining = try TrialHarness.residentBytes()
                try TrialHarness.sampleMemory(index)
                print("bench_ocr_memory", index, charged, rss, after, leases, remaining)
            }
            try await Task.sleep(for: .seconds(3))
            try TrialHarness.sampleMemory(count)
            print("bench_idle", objects.allObjects.count, try TrialHarness.residentBytes())
            XCTAssertTrue(objects.allObjects.isEmpty)
        }

        @MainActor private func exerciseOCR(
            _ trial: String,
            target: DocumentOutputFixture.Target,
            fixture: DocumentOutputFixture,
            objects: NSHashTable<AnyObject>
        ) async throws {
            if trial == "control" || trial == "windows" || trial == "inlineControl" {
                try await Task.sleep(for: .milliseconds(300))
                return
            }
            let coordinator = try XCTUnwrap(target.editor.ocr)
            if ["inlineRecognition", "recognition", "overlay"].contains(trial) {
                let inline = trial == "inlineRecognition"
                let result = try await analyze(
                    target,
                    fixture: fixture,
                    coordinator: inline ? nil : coordinator
                )
                if let result {
                    XCTAssertTrue(result.hasText)
                    XCTAssertFalse(result.usesNativeOverlay)
                    objects.add(result)
                }
                XCTAssertNil(coordinator.view)
                if inline { return }
            } else {
                let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
                coordinator.toggle(target.id, on: canvas, after: nil)
                await coordinator.presentation?.value
                objects.add(try XCTUnwrap(coordinator.view))
            }
            let result = try XCTUnwrap(coordinator.result)
            XCTAssertTrue(result.hasText)
            if trial == "inline" { XCTAssertFalse(result.usesNativeOverlay) }
            objects.add(result)
            if trial == "overlay" {
                let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
                try testOverlay(result, on: canvas, objects: objects)
            }
            print("bench_native", result.usesNativeOverlay)
        }

        @MainActor private func analyze(
            _ target: DocumentOutputFixture.Target,
            fixture: DocumentOutputFixture,
            coordinator: OCRCoordinator?
        ) async throws -> LiveTextResult? {
            // Analyze first, independently of the editor’s OCR presentation.
            let owner = LeaseOwner.operation(OperationID())
            do {
                let read = try await fixture.documents.checkout(target.id, owner: owner)
                let lease = try await fixture.images.render(read, purpose: .ocr, owner: owner)
                await fixture.images.release(read.source.leaseID)
                let key = OCRSessionKey(documentID: target.id, contentRevision: 1, generation: 1)
                let input = OCRSnapshot(key: key, image: lease, sourceCrop: read.snapshot.crop)
                if let coordinator {
                    _ = try await coordinator.enterOCR(input)
                    return nil
                }
                let adapter = LiveTextImageAdapter(images: fixture.images)
                let result = try await adapter.recognize(input, inlineSelection: true)
                await fixture.images.release(lease.leaseID)
                return result
            } catch {
                await fixture.images.releaseAll(owner: owner)
                throw error
            }
        }

        // Isolate the native overlay from OCRViewState drawing and first-responder changes.
        @MainActor private func testOverlay(
            _ result: LiveTextResult,
            on canvas: CanvasView,
            objects: NSHashTable<AnyObject>
        ) throws {
            let host = NSView(frame: canvas.bounds)
            canvas.addSubview(host)
            defer { host.removeFromSuperview() }
            let controller = try XCTUnwrap(LiveTextController(result: result, host: host))
            defer { controller.clear() }
            objects.add(controller)
            objects.add(host)
            controller.update(imageFrame: canvas.transform.imageFrame)
            canvas.window?.displayIfNeeded()
        }
    }
#endif
