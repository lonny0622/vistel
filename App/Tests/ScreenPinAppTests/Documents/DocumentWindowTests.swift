import AppKit
import CoreGraphics
import ScreenPinCore
import XCTest

@testable import ScreenPinApp

final class DocumentWindowTests: XCTestCase {
    @MainActor func testSyntheticPixelsOpenAndCloseAnOwnedWindow() async throws {
        let composition = CompositionRoot()
        let image = try fixtureImage()
        let window = try await composition.presentImage(image, origin: .screenshot)
        XCTAssertTrue(window.isVisible)
        do {
            let imageView = try XCTUnwrap(window.contentView as? NSImageView)
            let displayed = try XCTUnwrap(imageView.image)
            XCTAssertEqual(displayed.size, NSSize(width: 2, height: 2))
            let cgImage = try XCTUnwrap(
                displayed.cgImage(forProposedRect: nil, context: nil, hints: nil)
            )
            let pixels = try XCTUnwrap(cgImage.dataProvider?.data)
            XCTAssertEqual(pixels as Data, fixtureBytes)
        } catch {
            await composition.windows.close(window)
            throw error
        }
        await composition.windows.close(window)
        await composition.windows.close(window)
        XCTAssertFalse(window.isVisible)
        XCTAssertNil(window.contentView)
    }

    @MainActor func testInvalidCaptureSpaceFailsBeforeReadingDesktopPixels() async throws {
        let composition = CompositionRoot()
        let screen = try ScreenRect(x: 0, y: 0, width: 2, height: 2)
        let pixels = try PixelSize(width: 2, height: 2)
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 0),
            epoch: 0,
            appKitFrame: screen,
            pixelSize: pixels
        )
        let token = try SessionToken(id: SessionID(), generation: 1)
        let expected: ErrorCode =
            CGPreflightScreenCaptureAccess() ? .displayChanged : .permissionDenied
        do throws(ScreenPinError) {
            let window = try await composition.prepareDisplay(in: space, token: token)
            await composition.windows.close(window)
            XCTFail("An invalid display unexpectedly reached the window path")
        } catch {
            XCTAssertEqual(error.code, expected)
            print("snaprill_capture_preflight_result=\(error.code.rawValue)")
        }
    }

    @MainActor func testCancellingSessionClosesTransientWindowsAndDropsLateDocument() async throws {
        let composition = CompositionRoot()
        let image = try fixtureImage()
        let kept = try await composition.presentImage(image, origin: .clipboard)
        let late = try await composition.prepareImage(image, origin: .screenshot)
        let source = DelayedDocumentWindow()
        let coordinator = SessionCoordinator(
            prepareWindow: source.prepare(in:token:),
            windows: composition.windows,
            registry: composition.registry
        )
        let screen = try ScreenRect(x: 0, y: 0, width: 2, height: 2)
        let size = try PixelSize(width: 2, height: 2)
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 1),
            epoch: 1,
            appKitFrame: screen,
            pixelSize: size
        )
        let token = try coordinator.start(in: space) { _ in
            XCTFail("Cancelled session reported a failure")
        }
        let transient = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        transient.isReleasedWhenClosed = false
        composition.registry.register(transient, owner: .session(token.id))
        transient.orderFront(nil)
        await source.waitForRequest()
        coordinator.cancelActive()
        XCTAssertFalse(transient.isVisible)
        XCTAssertTrue(composition.registry.windows(ownedBy: .session(token.id)).isEmpty)
        source.deliver(late)
        await coordinator.cancelAndWait()
        XCTAssertFalse(late.isVisible)
        XCTAssertNil(late.contentView)
        XCTAssertTrue(kept.isVisible)
        await composition.windows.closeAll()
    }

    private var fixtureBytes: Data {
        Data([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255])
    }

    private func fixtureImage() throws -> CGImage {
        let provider = try XCTUnwrap(CGDataProvider(data: fixtureBytes as CFData))
        return try XCTUnwrap(
            CGImage(
                width: 2,
                height: 2,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: 8,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: [
                    .byteOrder32Big,
                    CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                ],
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        )
    }
}

@MainActor private final class DelayedDocumentWindow {
    private var reply: CheckedContinuation<NSWindow, Never>?
    private var observer: CheckedContinuation<Void, Never>?

    func prepare(in space: CaptureSpace, token: SessionToken) async throws(ScreenPinError)
        -> NSWindow
    {
        await withCheckedContinuation { continuation in
            reply = continuation
            observer?.resume()
            observer = nil
        }
    }

    func waitForRequest() async {
        guard reply == nil else { return }
        await withCheckedContinuation { observer = $0 }
    }

    func deliver(_ window: NSWindow) {
        reply?.resume(returning: window)
        reply = nil
    }
}
