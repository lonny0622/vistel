import AppKit
import ScreenPinCore
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp
@testable import ScreenPinImaging

final class OCRMappingTests: XCTestCase {
    @MainActor func testInlineEnglishReviewKeepsBothLinesAndReleasesBuffer() async throws {
        let images = ImagePipeline()
        let input = try await inlineInput(images, height: 241)
        let adapter = LiveTextImageAdapter(images: images)
        let result = try await adapter.recognize(input, inlineSelection: true)
        XCTAssertEqual(result.lines.map(\.text), ["Northern range", "Southern range"])
        await images.release(input.image.leaseID)
        let remaining = await images.chargedBytes
        XCTAssertEqual(remaining, 0)
    }

    @MainActor func testInlineOddStridePreservesCoordinatesAcrossTiles() async throws {
        let images = ImagePipeline()
        let input = try await inlineInput(images, height: 1317)
        let adapter = LiveTextImageAdapter(images: images)
        let prior = await images.chargedBytes
        let result = try await adapter.recognize(input, inlineSelection: true)
        XCTAssertFalse(result.usesNativeOverlay)
        let first = try XCTUnwrap(result.lines.first { $0.text.contains("Northern") })
        let last = try XCTUnwrap(result.lines.first { $0.text.contains("Southern") })
        XCTAssertLessThan(first.rect.midY, 110)
        XCTAssertGreaterThan(last.rect.midY, 1150)
        XCTAssertEqual(result.lines.filter { $0.text.contains("Southern") }.count, 1)
        let remaining = await images.chargedBytes
        XCTAssertEqual(remaining, prior)
        await images.release(input.image.leaseID)
    }

    @MainActor func testInlineBufferReservesPaddingAndReleasesOnRefusal() async throws {
        let bytes = UInt64(663 * 1317 * 4)
        // First tile has 1024 core rows plus 120 overlap rows.
        let images = ImagePipeline(byteLimit: bytes + UInt64(663 * 1144 * 4))
        let input = try await inlineInput(images, height: 1317)
        let adapter = LiveTextImageAdapter(images: images)
        do {
            _ = try await adapter.recognize(input, inlineSelection: true)
            XCTFail("An unpadded tile budget must not admit a padded buffer")
        } catch { XCTAssertEqual(error.code, .resourceLimit) }
        let remaining = await images.chargedBytes
        let leases = await images.activeLeaseCount
        XCTAssertEqual(remaining, bytes)
        XCTAssertEqual(leases, 1)
        _ = try await images.presentationCGImage(input.image)
        await images.release(input.image.leaseID)
    }

    @MainActor private func inlineInput(_ images: ImagePipeline, height: Int) async throws
        -> OCRSnapshot
    {
        let image = try OCRImageFixture.page(
            height: height,
            rows: [(32, "Northern range"), (height - 98, "Southern range")]
        )
        let crop = try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: 0, width: 663, height: height)))
        let owner = LeaseOwner.operation(OperationID())
        let source = try await images.importImage(crop, owner: owner)
        let key = OCRSessionKey(documentID: DocumentID(), contentRevision: 1, generation: 1)
        let rect = try PixelRect(x: 0, y: 0, width: 663, height: Double(height))
        return OCRSnapshot(key: key, image: source, sourceCrop: rect)
    }

    @MainActor func testInlineMixedListKeepsNumberedLinesAndOriginalCoordinates() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: OCRImageFixture.mixedList())
        try DocumentImageFixture.installInline(in: target.window)
        let ocr = try XCTUnwrap(target.editor.ocr)
        let before = await fixture.images.chargedBytes
        target.editor.perform(.ocr)
        await ocr.presentation?.value
        let view = try XCTUnwrap(ocr.view)
        XCTAssertNil(view.native)
        var selection = OCRLineSelection(lines: view.lines)
        selection.selectAll()
        let rows = selection.text.components(separatedBy: "\n")
        XCTAssertEqual(rows.count, 5)
        for (offset, line) in rows.enumerated() {
            let index = offset + 1
            XCTAssertTrue(line.hasPrefix("00\(index) 屏笺"), line)
            XCTAssertTrue(line.contains("Mountains and rivers"), line)
            XCTAssertTrue(line.hasSuffix("0\(512 + index * index)"), line)
        }
        selection.begin(CGPoint(x: 229, y: 50))
        selection.extend(to: CGPoint(x: 680, y: 256))
        XCTAssertEqual(selection.text.components(separatedBy: "\n").count, 3)
        XCTAssertTrue(selection.text.contains("002 屏笺"))
        let after = await fixture.images.chargedBytes
        XCTAssertEqual(after, before)
        ocr.stop()
        XCTAssertNil(ocr.view)
    }

    func testCopyKeepsListNumberWithTextButSeparatesRowsAndDistantColumns() {
        let number = CGRect(x: 8, y: 10, width: 30, height: 20)
        let label = CGRect(x: 64, y: 8, width: 180, height: 24)
        XCTAssertEqual(OCRLineSelection.separator(number, label), " ")
        XCTAssertEqual(OCRLineSelection.separator(number, label.offsetBy(dx: 0, dy: 28)), "\n")
        XCTAssertEqual(OCRLineSelection.separator(number, label.offsetBy(dx: 80, dy: 0)), "\n")
        XCTAssertEqual(OCRLineSelection.separator(label, number), "\n")
    }

    @MainActor func testNativeOverlayUsesFlattenedRevisionAndCrop() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(
            height: 520,
            rows: [
                (4, "OUTSIDE HEADER"), (150, "Screen notes 2026"), (218, "Local text selection"),
            ]
        )
        let target = try await fixture.openDocument(image: image)
        let crop = try PixelRect(x: 10, y: 85, width: 610, height: 330)
        let item = Annotation(
            kind: .rectangle(
                rect: try PixelRect(x: 30, y: 100, width: 80, height: 20),
                stroke: StrokeStyle()
            )
        )
        target.editor.enqueue(.edit(.setCrop(crop)))
        target.editor.enqueue(.edit(.add(item)))
        await target.editor.pending?.value
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        let ocr = try XCTUnwrap(target.editor.ocr)
        let key = try await ocr.present(target.id, on: canvas)
        XCTAssertEqual(key.contentRevision, 3)
        let bound = try XCTUnwrap(ocr.view)
        let native = try XCTUnwrap(bound.native)
        XCTAssertTrue(native.supplementalHidden)
        let lease = try XCTUnwrap(ocr.snapshot?.image)
        let output = try await fixture.images.presentationCGImage(lease)
        XCTAssertEqual(output.width, 610)
        let bytes = try XCTUnwrap(output.dataProvider?.data) as Data
        XCTAssertEqual(bytes[output.bytesPerRow * 15 + 40 * 4 + 1], 0)
        canvas.setZoom(1)
        target.window.contentView?.layoutSubtreeIfNeeded()
        let rect = bound.map.imageFrame
        XCTAssertEqual(native.contents.width, rect.width / bound.bounds.width, accuracy: 0.001)
        XCTAssertEqual(ocr.snapshot?.key, key)
        target.editor.perform(.undo)
        await target.editor.pending?.value
        XCTAssertNil(canvas.ocr)
        XCTAssertNil(ocr.result)
    }

    @MainActor func testOverlapCentersAndCharges() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(
            height: 5200,
            rows: [
                (32, "Header line"), (1004, "Boundary Alpha"), (2028, "Boundary Beta"),
                (4750, "Footer line"),
            ]
        )
        let target = try await fixture.openDocument(image: image)
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        let ocr = try XCTUnwrap(target.editor.ocr)
        let before = await fixture.images.chargedBytes
        let key = try await ocr.present(target.id, on: canvas)
        let bound = try XCTUnwrap(ocr.view)
        XCTAssertNil(bound.native)
        let lines = bound.lines
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines.filter { abs($0.rect.midY - 1024) < 20 }.count, 1)
        XCTAssertEqual(lines.filter { abs($0.rect.midY - 2048) < 20 }.count, 1)
        XCTAssertTrue(
            lines.allSatisfy {
                $0.text.count + 1 == $0.carets.count && $0.carets == $0.carets.sorted()
            }
        )
        let after = await fixture.images.chargedBytes
        XCTAssertEqual(before, after)
        ocr.exitOCR(key)
        XCTAssertNil(canvas.ocr)
    }

    func testLongVisibleTilesAndScaledCoordinates() throws {
        let size = try PixelSize(width: 680, height: 20000)
        let crop = try PixelRect(x: 14, y: 83, width: 1360, height: 40000)
        for zoom in [0.1, 1, 8] {
            let map = CanvasTransform(
                crop: crop,
                viewport: CGSize(width: 600, height: 500),
                backingScale: 2,
                zoom: zoom
            )
            let rect = CGRect(x: 36, y: 1120, width: 72, height: 34)
            let frame = map.analysisFrame(rect, size: size)
            let point = map.analysisPoint(frame.origin, size: size)
            XCTAssertEqual(point.x, rect.minX, accuracy: 0.0001)
            XCTAssertEqual(point.y, rect.minY, accuracy: 0.0001)
            let tiles = map.visibleTiles(
                in: CGRect(x: 0, y: frame.minY, width: 600, height: 500),
                size: size,
                backing: 2
            )
            XCTAssertFalse(tiles.isEmpty)
            for tile in tiles {
                let view = map.analysisFrame(tile, size: size)
                XCTAssertLessThanOrEqual(max(view.width, view.height) * 2, 2048)
                XCTAssertLessThanOrEqual(max(tile.width, tile.height), 2048)
            }
        }
    }
}
