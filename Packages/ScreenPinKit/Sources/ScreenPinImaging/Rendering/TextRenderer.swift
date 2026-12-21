import CoreGraphics
import CoreText
import Foundation
import ScreenPinCore

enum TextRenderer {
    private static func lines(_ value: String, style: TextStyle) -> [CTLine] {
        let color = style.color
        let font =
            CTFontCreateUIFontForLanguage(.system, style.size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, style.size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(
                srgbRed: color.red,
                green: color.green,
                blue: color.blue,
                alpha: color.alpha
            ),
        ]
        return value.components(separatedBy: "\n").map {
            CTLineCreateWithAttributedString(NSAttributedString(string: $0, attributes: attributes))
        }
    }

    static func bounds(origin: PixelPoint, value: String, style: TextStyle) -> CGRect {
        let rows = lines(value, style: style)
        let width = rows.map { CTLineGetTypographicBounds($0, nil, nil, nil) }.max() ?? 0
        return CGRect(
            x: origin.x,
            y: origin.y,
            width: max(width, 1),
            height: Double(rows.count) * style.size * 1.25
        )
    }

    static func draw(origin: PixelPoint, value: String, style: TextStyle, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: origin.x, y: origin.y + style.size)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        for (index, line) in lines(value, style: style).enumerated() {
            context.textPosition = CGPoint(x: 0, y: -Double(index) * style.size * 1.25)
            CTLineDraw(line, context)
        }
    }
}
