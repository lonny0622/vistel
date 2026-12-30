import AppKit
import ScreenPinCore

@MainActor enum DimensionBadgeView {
    static func draw(size: PixelRegionSize, by selection: CGRect, in bounds: CGRect) {
        draw(size.label, by: selection, in: bounds)
    }

    static func draw(_ label: String, by selection: CGRect, in bounds: CGRect) {
        let text = label as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let textSize = text.size(withAttributes: attributes)
        let width = ceil(textSize.width) + 20
        let height: CGFloat = 28
        let rect = CGRect(
            x: max(6, min(selection.minX, bounds.maxX - width - 6)),
            y: min(selection.maxY + 5, bounds.maxY - height - 7),
            width: width,
            height: height
        )
        DesignTheme.color(0x102136, 0.86).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).fill()
        text.draw(at: CGPoint(x: rect.minX + 10, y: rect.minY + 6), withAttributes: attributes)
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
