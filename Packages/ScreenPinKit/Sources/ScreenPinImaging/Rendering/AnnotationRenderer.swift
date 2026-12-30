import CoreGraphics
import Foundation
import ScreenPinCore

/// Paths use source pixels with a top-left origin for both AppKit and bitmap contexts.
public enum AnnotationRenderer {
    public static func path(for kind: AnnotationKind) -> CGPath {
        let path = CGMutablePath()
        switch kind {
        case .text(let origin, let value, let style):
            path.addRect(TextRenderer.bounds(origin: origin, value: value, style: style))
        case .number(let center, _, let stroke):
            let radius = stroke.width
            path.addEllipse(
                in: CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: 2 * radius,
                    height: 2 * radius
                )
            )
        case .pen(let points, let stroke), .highlighter(let points, let stroke):
            if points.count == 1, let point = points.first {
                let radius = stroke.width / 2
                path.addEllipse(
                    in: CGRect(
                        x: point.x - radius,
                        y: point.y - radius,
                        width: stroke.width,
                        height: stroke.width
                    )
                )
            } else {
                path.addLines(between: points.map { CGPoint(x: $0.x, y: $0.y) })
            }
        case .rectangle(let rect, _), .mosaic(let rect, _):
            path.addRect(CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height))
        case .ellipse(let rect, _):
            path.addEllipse(
                in: CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
            )
        case .line(let start, let end, _), .arrow(let start, let end, _):
            let tip = CGPoint(x: end.x, y: end.y)
            path.move(to: CGPoint(x: start.x, y: start.y))
            path.addLine(to: tip)
            if case .arrow(_, _, let stroke) = kind {
                let direction = atan2(start.y - end.y, start.x - end.x)
                let length = max(8, stroke.width * 3)
                for angle in [direction - .pi / 12, direction + .pi / 12] {
                    path.move(to: tip)
                    path.addLine(
                        to: CGPoint(x: end.x + length * cos(angle), y: end.y + length * sin(angle))
                    )
                }
            }
        }
        return path
    }

    public static func draw(_ annotations: [Annotation], in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setBlendMode(.normal)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for annotation in annotations {
            context.setAlpha(1)
            if case .text(let origin, let value, let style) = annotation.kind {
                TextRenderer.draw(origin: origin, value: value, style: style, in: context)
                continue
            }
            guard let stroke = annotation.kind.stroke else { continue }
            if case .number(let point, let value, _) = annotation.kind {
                TextRenderer.drawMarker(value, at: point, style: stroke, in: context)
                continue
            }
            let marker = annotation.kind.isHighlighter
            context.setLineCap(marker ? .square : .round)
            let color = stroke.color
            context.setAlpha(marker ? 0.38 : 1)
            context.setStrokeColor(
                CGColor(
                    srgbRed: color.red,
                    green: color.green,
                    blue: color.blue,
                    alpha: color.alpha
                )
            )
            context.setLineWidth(stroke.width)
            context.addPath(path(for: annotation.kind))
            if annotation.kind.singlePoint {
                context.setFillColor(
                    CGColor(
                        srgbRed: color.red,
                        green: color.green,
                        blue: color.blue,
                        alpha: color.alpha
                    )
                )
                context.fillPath()
            } else {
                context.strokePath()
            }
        }
    }
}
