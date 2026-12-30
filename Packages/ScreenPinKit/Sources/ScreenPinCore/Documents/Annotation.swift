public enum AnnotationKind: Codable, Sendable, Equatable {
    case rectangle(rect: PixelRect, stroke: StrokeStyle)
    case ellipse(rect: PixelRect, stroke: StrokeStyle)
    case line(start: PixelPoint, end: PixelPoint, stroke: StrokeStyle)
    case arrow(start: PixelPoint, end: PixelPoint, stroke: StrokeStyle)

    case number(center: PixelPoint, value: Int, stroke: StrokeStyle)
    case highlighter(points: [PixelPoint], stroke: StrokeStyle)
    case pen(points: [PixelPoint], stroke: StrokeStyle)
    case text(origin: PixelPoint, value: String, style: TextStyle)
    case mosaic(rect: PixelRect, blockSize: Int)

    public var isMosaic: Bool {
        if case .mosaic = self { return true }
        return false
    }

    public var stroke: StrokeStyle? {
        switch self {
        case .rectangle(_, let style), .ellipse(_, let style), .line(_, _, let style),
            .arrow(_, _, let style), .pen(_, let style), .highlighter(_, let style),
            .number(_, _, let style):
            style
        case .text, .mosaic: nil
        }
    }

    public func styled(_ stroke: StrokeStyle) -> AnnotationKind {
        switch self {
        case .number(let center, let value, _):
            .number(center: center, value: value, stroke: stroke)
        case .highlighter(let points, _): .highlighter(points: points, stroke: stroke)
        case .pen(let points, _): .pen(points: points, stroke: stroke)
        case .text, .mosaic: self
        case .rectangle(let rect, _): .rectangle(rect: rect, stroke: stroke)
        case .ellipse(let rect, _): .ellipse(rect: rect, stroke: stroke)
        case .line(let start, let end, _): .line(start: start, end: end, stroke: stroke)
        case .arrow(let start, let end, _): .arrow(start: start, end: end, stroke: stroke)
        }
    }
}

public struct Annotation: Codable, Sendable, Equatable {
    public let id: AnnotationID
    public let kind: AnnotationKind

    public init(id: AnnotationID = AnnotationID(), kind: AnnotationKind) {
        self.id = id
        self.kind = kind
    }
}

extension AnnotationKind {
    public var isHighlighter: Bool {
        if case .highlighter = self { return true }
        return false
    }
    public var singlePoint: Bool {
        switch self {
        case .pen(let points, _), .highlighter(let points, _): points.count == 1
        default: false
        }
    }
}
