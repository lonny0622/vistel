import AppKit
import XCTest

@MainActor enum OCRImageFixture {
    static func page(height: Int, rows: [(Int, String)], fontSize: CGFloat = 30) throws -> CGImage {
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: 680,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 2720,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 680, height: height))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: NSColor.black,
        ]
        for (top, text) in rows {
            (text as NSString).draw(
                at: CGPoint(x: 32, y: height - top - 40),
                withAttributes: attributes
            )
        }
        return try XCTUnwrap(context.makeImage())
    }
}
