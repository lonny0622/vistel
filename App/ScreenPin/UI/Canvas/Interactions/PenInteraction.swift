import ScreenPinCore

final class PenInteraction {
    private let id = AnnotationID()
    private let stroke: StrokeStyle
    private var points: [PixelPoint] = []

    private let highlight: Bool
    init(stroke: StrokeStyle, highlight: Bool = false) {
        self.stroke = stroke
        self.highlight = highlight
    }

    func append(_ point: PixelPoint) -> Annotation {
        if points.last != point {
            if points.count >= 10000 {
                points = stride(from: 0, to: points.count, by: 2).map { points[$0] }
            }
            points.append(point)
        }
        return Annotation(
            id: id,
            kind: highlight
                ? .highlighter(points: points, stroke: stroke)
                : .pen(points: points, stroke: stroke)
        )
    }
}
