import CoreGraphics
import Foundation
import ScreenPinCore

/// Paths use source pixels with a top-left origin for both AppKit and bitmap contexts.
public enum AnnotationRenderer {
    public static func path(for kind: AnnotationKind) -> CGPath {
        let path = CGMutablePath()
        switch kind {
        case .rectangle(let rect, _):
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
            let stroke = annotation.kind.stroke
            let color = stroke.color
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
            context.strokePath()
        }
    }
}
