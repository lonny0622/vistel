import CoreGraphics
import ScreenPinCore
import ScreenPinImaging

enum AnnotationHitTester {
    static func hit(_ point: CGPoint, in objects: [Annotation], scale: CGFloat) -> Annotation? {
        objects.last { item in
            let path = AnnotationRenderer.path(for: item.kind)
            return path.copy(
                strokingWithWidth: item.kind.stroke.width + 8 / scale,
                lineCap: .round,
                lineJoin: .round,
                miterLimit: 1
            ).contains(point)
        }
    }

    static func handles(_ kind: AnnotationKind) -> [CGPoint] {
        switch kind {
        case .rectangle(let rect, _), .ellipse(let rect, _):
            let box = rect.cgRect
            return [
                CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
                CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY),
            ]
        case .line(let firstPoint, let lastPoint, _), .arrow(let firstPoint, let lastPoint, _):
            return [
                CGPoint(x: firstPoint.x, y: firstPoint.y), CGPoint(x: lastPoint.x, y: lastPoint.y),
            ]
        }
    }

    static func resize(_ item: Annotation, at point: CGPoint, scale: CGFloat) -> ShapeInteraction? {
        let points = handles(item.kind)
        let distances = points.map { hypot($0.x - point.x, $0.y - point.y) }
        guard let index = distances.indices.min(by: { distances[$0] < distances[$1] }),
            distances[index] * scale <= 6
        else { return nil }
        let tool: ShapeTool =
            switch item.kind {
            case .rectangle: .rectangle
            case .ellipse: .ellipse
            case .line: .line
            case .arrow: .arrow
            }
        return ShapeInteraction(
            tool: tool,
            start: points[points.count - 1 - index],
            style: item.kind.stroke,
            id: item.id,
            reverse: index == 0
        )
    }
}
