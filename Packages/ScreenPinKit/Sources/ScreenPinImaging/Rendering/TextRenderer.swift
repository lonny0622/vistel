import CoreGraphics
import CoreText
import Foundation
import ScreenPinCore

enum TextRenderer {
    private static func lines(_ value: String, style: TextStyle) -> [CTLine] {
        let color = style.color
        let font =
            CTFontCreateUIFontForLanguage(.emphasizedSystem, style.size, nil)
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
            height: Double(rows.count) * style.size * 1.35
        )
    }

    static func draw(origin: PixelPoint, value: String, style: TextStyle, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: origin.x, y: origin.y + style.size)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        for (index, line) in lines(value, style: style).enumerated() {
            context.textPosition = CGPoint(x: 0, y: -Double(index) * style.size * 1.35)
            CTLineDraw(line, context)
        }
    }
}

extension TextRenderer {
    static func drawMarker(
        _ value: Int,
        at point: PixelPoint,
        style: StrokeStyle,
        in context: CGContext
    ) {
        context.saveGState()
        defer { context.restoreGState() }
        let radius = style.width
        let tint = style.color
        let light = tint.red * 0.299 + tint.green * 0.587 + tint.blue * 0.114 > 0.45
        let circle = CGRect(
            x: point.x - radius * 0.94,
            y: point.y - radius * 0.94,
            width: radius * 1.88,
            height: radius * 1.88
        )
        context.setFillColor(
            CGColor(srgbRed: tint.red, green: tint.green, blue: tint.blue, alpha: tint.alpha)
        )
        context.fillEllipse(in: circle)
        context.setStrokeColor(gray: tint.blue > 0.9 && tint.red > 0.9 ? 0.2 : 1, alpha: 0.8)
        context.setLineWidth(radius * 0.09)
        context.strokeEllipse(in: circle)
        let text = String(value)
        let size = min(1.1 * radius, 2.38 * radius / Double(text.count))
        let font =
            CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let textColor =
            light
            ? CGColor(srgbRed: 0.067, green: 0.125, blue: 0.224, alpha: 1)
            : CGColor(gray: 1, alpha: 1)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(
                string: text,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor,
                ]
            )
        )
        context.translateBy(x: point.x, y: point.y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
        CTLineDraw(line, context)
    }
}
