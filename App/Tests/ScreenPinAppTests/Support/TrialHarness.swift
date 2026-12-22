#if SCREENPIN_BENCHMARK
    import AppKit
    import ScreenPinApplication
    import ScreenPinCore
    import ScreenPinMacPlatform
    import XCTest

    @testable import ScreenPinApp
    @testable import ScreenPinImaging

    enum TrialHarness {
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
            guard ["analysis", "control", "soak"].contains(trial) else {
                return XCTFail("Missing memory mode")
            }
            print("bench_pid", ProcessInfo.processInfo.processIdentifier, trial)
            TrialHarness.run { try await self.memory(trial) }
        }

        @MainActor private func memory(_ trial: String) async throws {
            let fixture = try DocumentOutputFixture(diskFull: false)
            addTeardownBlock { try await fixture.cleanUp() }
            let image = try benchmarkImage(width: 2000, height: 1000)
            print("bench_rss_baseline", try TrialHarness.residentBytes())
            let objects = NSHashTable<AnyObject>.weakObjects()
            for index in 0..<(trial == "soak" ? 105 : 35) {
                let target = try await fixture.openDocument(image: image)
                let coordinator = try XCTUnwrap(target.editor.ocr)
                let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
                objects.add(target.window)
                objects.add(coordinator)
                if trial != "control" {
                    coordinator.toggle(target.id, on: canvas, after: nil)
                    await coordinator.presentation?.value
                    XCTAssertTrue(coordinator.result?.hasText == true)
                    objects.add(try XCTUnwrap(coordinator.view))
                    objects.add(try XCTUnwrap(coordinator.result))
                } else {
                    try await Task.sleep(for: .milliseconds(300))
                }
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
                print("bench_ocr_memory", index, charged, rss, after, leases, remaining)
            }
            try await Task.sleep(for: .seconds(3))
            print("bench_idle", objects.allObjects.count, try TrialHarness.residentBytes())
            XCTAssertTrue(objects.allObjects.isEmpty)
        }
    }
#endif
