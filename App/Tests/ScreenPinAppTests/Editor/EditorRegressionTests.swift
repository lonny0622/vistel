import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp
@testable import ScreenPinImaging

final class EditorRegressionTests: XCTestCase {
    @MainActor func testHundredEditorPinCleanups() throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try blank(height: 160)
        let initial = fixture.registry.count
        let probes = EditorLifetimeProbes()
        var samples: [[String: UInt64]] = []
        for round in 1...100 {
            try runCycle(fixture, image: image, probes: probes)
            XCTAssertEqual(fixture.registry.count, initial)
            if round % 10 == 0 || round == 1 {
                let displayed = autoreleasepool {
                    NSApp.windows.filter { $0 is EditorWindow && $0.isVisible }.count
                }
                XCTAssertEqual(displayed, 0)
                samples.append(
                    probes.counts.merging([
                        "round": UInt64(round), "rss": try residentBytes(), "charged": probes.bytes,
                        "leases": UInt64(probes.leases), "visible": UInt64(displayed),
                    ]) { first, _ in first }
                )
            }
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
        samples.append(
            probes.counts.merging(["round": 100, "idleMs": 1000, "rss": try residentBytes()]) {
                first,
                _ in first
            }
        )
        XCTAssertTrue(probes.canvases.allObjects.isEmpty)
        XCTAssertTrue(probes.controllers.allObjects.isEmpty)
        XCTAssertTrue(probes.bars.allObjects.isEmpty)
        try attach(samples)
        XCTAssertTrue(
            probes.windows.allObjects.isEmpty,
            "AppKit still retains editor or pin windows"
        )
    }

    // Drain AppKit temporaries after each window lifetime, outside XCTest's asynchronous waiter.
    @MainActor private func runCycle(
        _ fixture: DocumentOutputFixture,
        image: CGImage,
        probes: EditorLifetimeProbes
    ) throws {
        try autoreleasepool {
            let done = XCTestExpectation(description: "one editor and pin closed")
            let task = Task { @MainActor in
                defer { done.fulfill() }
                do {
                    try await self.cycle(fixture, image: image, probes: probes)
                    probes.bytes = await fixture.images.chargedBytes
                    probes.leases = await fixture.images.activeLeaseCount
                    XCTAssertEqual(probes.bytes, 0)
                    XCTAssertEqual(probes.leases, 0)
                } catch { XCTFail("editor cleanup failed: \(error)") }
            }
            guard XCTWaiter.wait(for: [done], timeout: 5) == .completed else {
                task.cancel()
                throw ScreenPinError(.cancelled, operation: "editorCleanup")
            }
        }
    }

    private func attach(_ samples: [[String: UInt64]]) throws {
        let data = try JSONSerialization.data(withJSONObject: samples, options: .sortedKeys)
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "editor-cleanup.json"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor private func cycle(
        _ fixture: DocumentOutputFixture,
        image: CGImage,
        probes: EditorLifetimeProbes
    ) async throws {
        let target = try await fixture.openDocument(image: image)
        probes.track(target.window)
        let rect = try PixelRect(x: 12, y: 10, width: 60, height: 80)
        let item = Annotation(kind: .rectangle(rect: rect, stroke: StrokeStyle()))
        target.editor.enqueue(.edit(.add(item)))
        await target.editor.pending?.value
        let pin = try await fixture.windows.transferToPin(target.window)
        probes.track(pin)
        let canvas = try XCTUnwrap(pin.editorContent?.canvas)
        XCTAssertEqual(canvas.router.visibleObjects, [item])
        let overflow = try XCTUnwrap(pin.editorContent?.toolbar.overflowMenu())
        XCTAssertGreaterThan(overflow.items.count, 0)
        pin.commands?.perform(.crop)
        canvas.cancelOperation(nil)
        XCTAssertNil(canvas.router.crop)
        await fixture.windows.close(pin)
        do {
            _ = try await fixture.documents.snapshot(target.id)
            XCTFail("document retained")
        } catch { XCTAssertEqual(error.code, .notFound) }
    }

    private func residentBytes() throws -> UInt64 {
        var stats = mach_task_basic_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<mach_task_basic_info>.stride / MemoryLayout<integer_t>.stride
        )
        let capacity = Int(count)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        XCTAssertEqual(result, KERN_SUCCESS)
        return stats.resident_size
    }

    @MainActor func testLongPinContextCopyFailureStaleAndSuccess() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let other = try await fixture.openDocument()
        let target = try await fixture.openDocument(image: blank(height: 7600))
        let pin = try await fixture.windows.transferToPin(target.window)
        let menu = try XCTUnwrap(pin.editorContent?.canvas.menu)
        let item = try XCTUnwrap(menu.item(withTitle: "复制并关闭"))
        let index = menu.index(of: item)
        fixture.clipboard.rejectsWrites = true
        menu.performActionForItem(at: index)
        try await wait { pin.subtitle.contains("剪贴板写入失败") }
        XCTAssertTrue(pin.isVisible)
        XCTAssertEqual(fixture.clipboard.writes, 0)
        fixture.clipboard.rejectsWrites = false
        await fixture.gate.pauseNextCheckout()
        menu.performActionForItem(at: index)
        await fixture.gate.waitForCheckout()
        let rect = try PixelRect(x: 5, y: 100, width: 100, height: 7000)
        pin.commands?.enqueue(.edit(.setCrop(rect)))
        await pin.commands?.pending?.value
        await fixture.gate.resumeCheckout()
        try await wait { pin.subtitle.contains("较早版本") }
        XCTAssertTrue(pin.isVisible)
        let old = try await fixture.clipboardSize()
        XCTAssertEqual(old.height, 7600)
        menu.performActionForItem(at: index)
        try await wait { !pin.isVisible }
        let final = try await fixture.clipboardSize()
        XCTAssertEqual(final, try PixelSize(width: 100, height: 7000))
        XCTAssertTrue(other.window.isVisible)
        XCTAssertEqual(fixture.clipboard.writes, 2)
    }

    @MainActor func testCombinedDrawingGoldenPreviewUndoAndPinCopy() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: blank(height: 160))
        let objects = try annotations()
        for item in objects { target.editor.enqueue(.edit(.add(item))) }
        target.editor.perform(.actualSize)
        await target.editor.pending?.value
        target.editor.perform(.undo)
        await target.editor.pending?.value
        let previous = try await fixture.documents.snapshot(target.id)
        XCTAssertEqual(previous.annotations, Array(objects.dropLast()))
        target.editor.perform(.redo)
        await target.editor.pending?.value
        target.editor.perform(.pin)
        try await wait { !target.editor.transferring }
        let pin = try XCTUnwrap(fixture.registry.foremostDocument as? PinWindow)
        let canvas = try XCTUnwrap(pin.editorContent?.canvas)
        XCTAssertEqual(canvas.router.visibleObjects, objects)
        let owner = LeaseOwner.operation(OperationID())
        let read = try await fixture.documents.checkout(target.id, owner: owner)
        let preview = try await fixture.images.render(
            read,
            purpose: .preview(maxLongEdge: 512),
            owner: owner
        )
        let image = try await fixture.images.presentationCGImage(preview)
        let reference = try XCTUnwrap(image.dataProvider?.data) as Data
        XCTAssertEqual(reference[(10 * 128 + 30) * 4], 255)
        XCTAssertEqual(reference[(155 * 128 + 120) * 4 + 3], 0)
        try await verifyPNG(pin: pin, fixture: fixture, reference: reference, owner: owner)
        await fixture.images.releaseAll(owner: owner)
    }

    @MainActor private func verifyPNG(
        pin: PinWindow,
        fixture: DocumentOutputFixture,
        reference: Data,
        owner: LeaseOwner
    ) async throws {
        pin.commands?.perform(.copyImage)
        try await wait { fixture.clipboard.writes == 1 }
        let png = try ClipboardReader(pasteboard: fixture.board).readImageData()
        let decoded = try await fixture.images.decode(.external(png), owner: owner)
        let output = try await fixture.images.presentationCGImage(decoded)
        XCTAssertEqual(try XCTUnwrap(output.dataProvider?.data) as Data, reference)
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = "editor-combination.png"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func annotations() throws -> [Annotation] {
        let style = StrokeStyle()
        let rect = try PixelRect(x: 10, y: 10, width: 84, height: 60)
        let oval = try PixelRect(x: 25, y: 23, width: 35, height: 24)
        let start = PixelPoint(x: 18, y: 58)
        let end = PixelPoint(x: 90, y: 20)
        let kinds: [AnnotationKind] = [
            .rectangle(rect: rect, stroke: style), .ellipse(rect: oval, stroke: style),
            .line(start: start, end: end, stroke: style),
            .arrow(start: end, end: PixelPoint(x: 104, y: 64), stroke: style),
            .pen(
                points: [start, PixelPoint(x: 54, y: 78), PixelPoint(x: 84, y: 54)],
                stroke: StrokeStyle(color: ColorRGBA(red: 0, green: 0.35, blue: 1), width: 4)
            ), .text(origin: PixelPoint(x: 16, y: 84), value: "屏笺\n测试", style: TextStyle()),
            .mosaic(rect: rect, blockSize: 12),
        ]
        return kinds.map { Annotation(kind: $0) }
    }

    private func blank(height: Int) throws -> CGImage {
        let context = CGContext(
            data: nil,
            width: 128,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 512,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        return try XCTUnwrap(context?.makeImage())
    }

    @MainActor private func wait(until condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(10))
        }
        guard condition() else {
            throw ScreenPinError(.invalidInput, operation: "regressionTimeout")
        }
        XCTAssertTrue(condition())
    }
}

@MainActor private final class EditorLifetimeProbes {
    let windows = NSHashTable<NSWindow>.weakObjects()
    var bytes: UInt64 = 0
    var leases: Int = 0
    let canvases = NSHashTable<CanvasView>.weakObjects()
    let controllers = NSHashTable<EditorController>.weakObjects()
    let bars = NSHashTable<EditorToolbarView>.weakObjects()
    func track(_ window: EditorWindow) {
        windows.add(window)
        if let view = window.editorContent {
            canvases.add(view.canvas)
            bars.add(view.toolbar)
        }
        if let commands = window.commands { controllers.add(commands) }
    }
    var counts: [String: UInt64] { autoreleasepool { measure() } }
    private func measure() -> [String: UInt64] {
        return [
            "hasContent": UInt64(windows.allObjects.filter { $0.contentView != nil }.count),
            "listed": UInt64(NSApp.windows.filter { windows.contains($0) }.count),
            "pins": UInt64(windows.allObjects.filter { $0 is PinWindow }.count),
            "windows": UInt64(windows.allObjects.count),
            "canvases": UInt64(canvases.allObjects.count),
            "controllers": UInt64(controllers.allObjects.count),
            "bars": UInt64(bars.allObjects.count),
        ]
    }
}
