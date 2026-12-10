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
            let window = try await composition.presentDisplay(in: space, token: token)
            await composition.windows.close(window)
            XCTFail("An invalid display unexpectedly reached the window path")
        } catch {
            XCTAssertEqual(error.code, expected)
            print("snaprill_capture_preflight_result=\(error.code.rawValue)")
        }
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
