import AppKit
import ScreenPinCore
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp
@testable import ScreenPinImaging

final class ImageAnalysisQueueTests: XCTestCase {
    @MainActor func testRepeatedOCRReleasesOnlyItsOwnBorrow() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(
            image: OCRImageFixture.page(height: 80, rows: [])
        )
        let owner = LeaseOwner.operation(OperationID())
        let read = try await fixture.documents.checkout(target.id, owner: owner)
        let key = OCRSessionKey(documentID: target.id, contentRevision: 1, generation: 1)
        let input = OCRSnapshot(key: key, image: read.source, sourceCrop: read.snapshot.crop)
        let adapter = LiveTextImageAdapter(images: fixture.images)
        let owners = await fixture.images.closedOwnerCount
        let leases = await fixture.images.activeLeaseCount
        for _ in 0..<100 {
            let result = try await adapter.recognize(input)
            XCTAssertFalse(result.hasText)
        }
        let remaining = await fixture.images.activeLeaseCount
        let closed = await fixture.images.closedOwnerCount
        XCTAssertEqual(remaining, leases)
        XCTAssertEqual(closed, owners)
        _ = try await fixture.images.presentationCGImage(read.source)
        await fixture.images.release(read.source.leaseID)
    }

    @MainActor func testTimeoutKeepsSlotUntilLateResultReturns() async throws {
        let queue = ImageAnalysisQueue(timeout: .milliseconds(60))
        let latch = AnalysisLatch()
        do {
            _ = try await queue.analyze { await latch.suspend() }
            XCTFail("timeout expected")
        } catch { XCTAssertEqual(error.code, .timeout) }
        XCTAssertTrue(queue.isBusy)
        do {
            _ = try await queue.analyze { LiveTextResult(lines: []) }
            XCTFail("concurrent request")
        } catch { XCTAssertEqual(error.code, .busy) }
        latch.resume()
        try await waitForRelease(queue)
        let next = try await queue.analyze { LiveTextResult(lines: []) }
        XCTAssertFalse(next.hasText)
    }

    @MainActor func testCancellationDoesNotPublishLateResult() async throws {
        let queue = ImageAnalysisQueue()
        let latch = AnalysisLatch()
        let task = Task { try await queue.analyze { await latch.suspend() } }
        let until = ContinuousClock.now + .seconds(2)
        while !latch.started, ContinuousClock.now < until { await Task.yield() }
        XCTAssertTrue(latch.started)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail()
        } catch { XCTAssertEqual((error as? ScreenPinError)?.code, .cancelled) }
        XCTAssertTrue(queue.isBusy)
        latch.resume()
        try await waitForRelease(queue)
    }

    @MainActor func testRealEmptyImageAndGenerationRejection() async throws {
        try await checkEmpty(alpha: 1)
    }

    @MainActor func testTransparentEmptyImage() async throws { try await checkEmpty(alpha: 0) }

    @MainActor func testNonuniformBlankUsesRealRecognition() async throws {
        try await checkEmpty(alpha: 1, twoTone: true)
    }

    @MainActor private func checkEmpty(alpha: CGFloat, twoTone: Bool = false) async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: 360,
                height: 256,
                bitsPerComponent: 8,
                bytesPerRow: 1440,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(gray: 1, alpha: alpha)
        context.fill(CGRect(x: 0, y: 0, width: 360, height: 256))
        if twoTone {
            context.setFillColor(gray: 0.9, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 360, height: 128))
        }
        let target = try await fixture.openDocument(image: XCTUnwrap(context.makeImage()))
        let owner = LeaseOwner.operation(OperationID())
        let read = try await fixture.documents.checkout(target.id, owner: owner)
        let lease = try await fixture.images.render(read, purpose: .ocr, owner: owner)
        let key = OCRSessionKey(documentID: target.id, contentRevision: 1, generation: 1)
        let input = OCRSnapshot(key: key, image: lease, sourceCrop: read.snapshot.crop)
        let coordinator = OCRCoordinator(documents: fixture.documents, images: fixture.images)
        let bound: OCRSessionKey
        do { bound = try await coordinator.enterOCR(input) } catch {
            return XCTFail("OCR failed \(error.operation) \(error.code)")
        }
        XCTAssertEqual(bound, key)
        XCTAssertEqual(coordinator.status, .noText)
        do {
            _ = try await coordinator.enterOCR(input)
            XCTFail()
        } catch { XCTAssertEqual(error.code, .staleRevision) }
        coordinator.exitOCR(key)
        XCTAssertEqual(coordinator.status, .idle)
        XCTAssertNil(coordinator.result)
        await fixture.images.releaseAll(owner: owner)
    }

    @MainActor private func waitForRelease(_ queue: ImageAnalysisQueue) async throws {
        let until = ContinuousClock.now + .seconds(1)
        while queue.isBusy, ContinuousClock.now < until {
            try await Task.sleep(for: .milliseconds(1))
        }
        XCTAssertFalse(queue.isBusy)
    }
}

@MainActor private final class AnalysisLatch {
    private var continuation: CheckedContinuation<LiveTextResult, Never>?
    var started: Bool { continuation != nil }
    func suspend() async -> LiveTextResult { await withCheckedContinuation { continuation = $0 } }
    func resume() {
        continuation?.resume(returning: LiveTextResult(lines: []))
        continuation = nil
    }
}
