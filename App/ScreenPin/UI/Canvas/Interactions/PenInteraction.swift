import ScreenPinCore

final class PenInteraction {
    private let id = AnnotationID()
    private let stroke: StrokeStyle
    private var points: [PixelPoint] = []

    init(stroke: StrokeStyle) { self.stroke = stroke }

    func append(_ point: PixelPoint) -> Annotation {
        if points.last != point {
            if points.count >= 10000 {
                points = stride(from: 0, to: points.count, by: 2).map { points[$0] }
            }
            points.append(point)
        }
        return Annotation(id: id, kind: .pen(points: points, stroke: stroke))
    }
}
