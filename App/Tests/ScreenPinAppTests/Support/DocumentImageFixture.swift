import AppKit
import CoreGraphics
import Foundation
import ScreenPinCore
import XCTest

@testable import ScreenPinApp

enum DocumentImageFixture {
    @MainActor static func installInline(in window: EditorWindow, isLong: Bool = false) throws {
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 1),
            epoch: 1,
            appKitFrame: try ScreenRect(x: 0, y: 0, width: 900, height: 650),
            pixelSize: try PixelSize(width: 900, height: 650)
        )
        let region = try CaptureRegion(
            space: space,
            pixels: PixelRect(x: 100, y: 100, width: 680, height: 480)
        )
        let desktop = QuickSelectionView.Desktop(
            image: NSImage(size: CGSize(width: 900, height: 650)),
            space: space,
            windows: []
        )
        let inline = InlineEditor(desktop: desktop, region: region, isLong: isLong)
        inline.install(in: window)
    }

    static var bytes: Data {
        Data([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255])
    }

    static func make() throws -> CGImage {
        let provider = try XCTUnwrap(CGDataProvider(data: bytes as CFData))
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
