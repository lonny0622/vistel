import CoreGraphics
import Foundation
import ScreenPinCore

enum ShapeTool { case rectangle, ellipse, line, arrow }

struct ShapeInteraction {
    let tool: ShapeTool
    let start: CGPoint
    let style: StrokeStyle
    var id = AnnotationID()
    var reverse = false

    func shape(to point: CGPoint, shift: Bool, bounds: CGRect) -> Annotation? {
        let end = shift ? constrained(point, in: bounds) : bounds.clamp(point)
        guard start != end else { return nil }
        let kind: AnnotationKind
        switch tool {
        case .rectangle, .ellipse:
            guard let rect = Self.rect(start, end) else { return nil }
            kind =
                tool == .rectangle
                ? .rectangle(rect: rect, stroke: style) : .ellipse(rect: rect, stroke: style)
        case .line, .arrow:
            let first = (reverse ? end : start).pixelPoint
            let last = (reverse ? start : end).pixelPoint
            kind =
                tool == .line
                ? .line(start: first, end: last, stroke: style)
                : .arrow(start: first, end: last, stroke: style)
        }
        return Annotation(id: id, kind: kind)
    }

    static func rect(_ firstPoint: CGPoint, _ lastPoint: CGPoint) -> PixelRect? {
        do {
            return try PixelRect(
                x: min(firstPoint.x, lastPoint.x),
                y: min(firstPoint.y, lastPoint.y),
                width: abs(firstPoint.x - lastPoint.x),
                height: abs(firstPoint.y - lastPoint.y)
            )
        } catch { return nil }
    }

    private func constrained(_ point: CGPoint, in bounds: CGRect) -> CGPoint {
        let dx = point.x - start.x
        let dy = point.y - start.y
        let horizontal = abs(dx)
        let vertical = abs(dy)
        let linear = tool == .line || tool == .arrow
        if linear && vertical < horizontal * tan(.pi / 8) {
            return bounds.clamp(CGPoint(x: point.x, y: start.y))
        }
        if linear && horizontal < vertical * tan(.pi / 8) {
            return bounds.clamp(CGPoint(x: start.x, y: point.y))
        }
        let length = linear ? (horizontal + vertical) / 2 : max(horizontal, vertical)
        let distance = min(
            length,
            dx < 0 ? start.x - bounds.minX : bounds.maxX - start.x,
            dy < 0 ? start.y - bounds.minY : bounds.maxY - start.y
        )
        return CGPoint(
            x: start.x + (dx < 0 ? -distance : distance),
            y: start.y + (dy < 0 ? -distance : distance)
        )
    }
}

extension CGRect {
    func clamp(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(maxX, max(minX, point.x)), y: min(maxY, max(minY, point.y)))
    }
}

extension CGPoint { var pixelPoint: PixelPoint { PixelPoint(x: x, y: y) } }

extension PixelRect { var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) } }
