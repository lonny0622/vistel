import CoreGraphics
import ScreenPinCore

struct SelectionInteraction {
    let item: Annotation
    let anchor: CGPoint

    private func rectangleKind(_ rect: PixelRect, style: StrokeStyle) -> AnnotationKind {
        if case .rectangle = item.kind { return .rectangle(rect: rect, stroke: style) }
        return .ellipse(rect: rect, stroke: style)
    }

    func moved(to point: CGPoint, in bounds: CGRect) -> Annotation? {
        let handles = AnnotationHitTester.handles(item.kind)
        let firstPoint = handles[0]
        guard let lastPoint = handles.last else { return nil }
        let dx = min(
            max(0, bounds.maxX - max(firstPoint.x, lastPoint.x)),
            max(min(0, bounds.minX - min(firstPoint.x, lastPoint.x)), point.x - anchor.x)
        )
        let dy = min(
            max(0, bounds.maxY - max(firstPoint.y, lastPoint.y)),
            max(min(0, bounds.minY - min(firstPoint.y, lastPoint.y)), point.y - anchor.y)
        )
        guard dx != 0 || dy != 0 else { return item }
        return translated(firstPoint, lastPoint, dx: dx, dy: dy)
    }

    private func translated(_ firstPoint: CGPoint, _ lastPoint: CGPoint, dx: CGFloat, dy: CGFloat)
        -> Annotation?
    {
        let start = CGPoint(x: firstPoint.x + dx, y: firstPoint.y + dy)
        let end = CGPoint(x: lastPoint.x + dx, y: lastPoint.y + dy)
        let style = item.kind.stroke ?? StrokeStyle()
        let kind: AnnotationKind
        switch item.kind {
        case .number(let center, let value, _):
            kind = .number(
                center: PixelPoint(x: center.x + dx, y: center.y + dy),
                value: value,
                stroke: style
            )
        case .highlighter(let points, _):
            kind = .highlighter(
                points: points.map { PixelPoint(x: $0.x + dx, y: $0.y + dy) },
                stroke: style
            )
        case .pen(let points, _):
            kind = .pen(
                points: points.map { PixelPoint(x: $0.x + dx, y: $0.y + dy) },
                stroke: style
            )
        case .text(_, let value, let text):
            kind = .text(origin: start.pixelPoint, value: value, style: text)
        case .mosaic(_, let block):
            let shiftX = dx.rounded()
            let shiftY = dy.rounded()
            guard
                let rect = ShapeInteraction.rect(
                    CGPoint(x: firstPoint.x + shiftX, y: firstPoint.y + shiftY),
                    CGPoint(x: lastPoint.x + shiftX, y: lastPoint.y + shiftY)
                )
            else { return nil }
            kind = .mosaic(rect: rect, blockSize: block)
        case .rectangle, .ellipse:
            guard let rect = ShapeInteraction.rect(start, end) else { return nil }
            kind = rectangleKind(rect, style: style)
        case .line: kind = .line(start: start.pixelPoint, end: end.pixelPoint, stroke: style)
        case .arrow: kind = .arrow(start: start.pixelPoint, end: end.pixelPoint, stroke: style)
        }
        return Annotation(id: item.id, kind: kind)
    }
}
