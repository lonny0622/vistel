import CoreGraphics
import ScreenPinCore

struct SelectionInteraction {
    let item: Annotation
    let anchor: CGPoint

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
        let start = CGPoint(x: firstPoint.x + dx, y: firstPoint.y + dy)
        let end = CGPoint(x: lastPoint.x + dx, y: lastPoint.y + dy)
        let style = item.kind.stroke
        let kind: AnnotationKind
        switch item.kind {
        case .rectangle, .ellipse:
            guard let rect = ShapeInteraction.rect(start, end) else { return nil }
            if case .rectangle = item.kind {
                kind = .rectangle(rect: rect, stroke: style)
            } else {
                kind = .ellipse(rect: rect, stroke: style)
            }
        case .line: kind = .line(start: start.pixelPoint, end: end.pixelPoint, stroke: style)
        case .arrow: kind = .arrow(start: start.pixelPoint, end: end.pixelPoint, stroke: style)
        }
        return Annotation(id: item.id, kind: kind)
    }
}
