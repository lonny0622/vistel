import AppKit
import ScreenPinCore

@MainActor enum DimensionBadgeView {
    static func draw(size: PixelRegionSize, by selection: CGRect, in bounds: CGRect) {
        draw(size.label, by: selection, in: bounds)
    }

    static func draw(_ label: String, by selection: CGRect, in bounds: CGRect) {
        let text = label as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let textSize = text.size(withAttributes: attributes)
        let width = ceil(textSize.width) + 14
        let height: CGFloat = 22
        let rect = CGRect(
            x: max(0, min(selection.minX, bounds.maxX - width)),
            y: min(selection.maxY + 5, bounds.maxY - height),
            width: width,
            height: height
        )
        NSColor.black.withAlphaComponent(0.84).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        text.draw(at: CGPoint(x: rect.minX + 7, y: rect.minY + 4), withAttributes: attributes)
    }

    struct PixelRegionSize {
        let width: Int
        let height: Int
        var label: String { "\(width) × \(height) px" }

        init(_ region: CaptureRegion) { self.init(region.pixels) }

        init(_ pixels: PixelRect) {
            width = Int(pixels.width)
            height = Int(pixels.height)
        }
    }
}
