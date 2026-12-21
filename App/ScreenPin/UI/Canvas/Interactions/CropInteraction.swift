import CoreGraphics
import ScreenPinCore

struct CropInteraction {
    private enum Gesture {
        case create
        case move
        case resize(Int)
    }
    private var gesture: Gesture?
    private var origin = CGPoint.zero
    private var initial = CGRect.zero
    private let bounds: CGRect
    private(set) var box: CGRect
    var result: PixelRect? {
        guard box != bounds, !box.isEmpty else { return nil }
        return ShapeInteraction.rect(box.origin, CGPoint(x: box.maxX, y: box.maxY))
    }

    init(crop: PixelRect) {
        bounds = crop.cgRect
        box = bounds
    }

    var handles: [CGPoint] {
        [box.minY, box.midY, box.maxY].flatMap { row in
            [box.minX, box.midX, box.maxX].map { CGPoint(x: $0, y: row) }
        }
    }

    mutating func begin(_ point: CGPoint, scale: CGFloat) {
        initial = box
        origin = bounds.clamp(point)
        let distances = handles.map { hypot($0.x - point.x, $0.y - point.y) }
        let indices = distances.indices.filter { $0 != 4 }
        if let index = indices.min(by: { distances[$0] < distances[$1] }),
            distances[index] * scale <= 7
        {
            gesture = .resize(index)
        } else if bounds != box, box.contains(origin) {
            gesture = .move
        } else {
            gesture = .create
        }
    }

    mutating func drag(_ point: CGPoint) {
        let end = bounds.clamp(point)
        switch gesture {
        case .create:
            guard let rect = ShapeInteraction.rect(origin, end) else { return }
            box = rect.cgRect.integral.intersection(bounds)
        case .move:
            let dx = min(
                bounds.maxX - initial.maxX,
                max(bounds.minX - initial.minX, (end.x - origin.x).rounded())
            )
            let dy = min(
                bounds.maxY - initial.maxY,
                max(bounds.minY - initial.minY, (end.y - origin.y).rounded())
            )
            box = initial.offsetBy(dx: dx, dy: dy)
        case .resize(let index):
            let left = index % 3 == 0 ? min(initial.maxX - 1, end.x.rounded()) : initial.minX
            let right = index % 3 == 2 ? max(initial.minX + 1, end.x.rounded()) : initial.maxX
            let top = index / 3 == 0 ? min(initial.maxY - 1, end.y.rounded()) : initial.minY
            let bottom = index / 3 == 2 ? max(initial.minY + 1, end.y.rounded()) : initial.maxY
            box = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        case nil: return
        }
    }

    mutating func end() { gesture = nil }

    func draw(in context: CGContext, scale: CGFloat) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(gray: 0, alpha: 0.48)
        context.addRect(bounds)
        context.addRect(box)
        context.fillPath(using: .evenOdd)
        context.setStrokeColor(gray: 1, alpha: 1)
        context.setLineWidth(1 / scale)
        context.stroke(box)
        context.setFillColor(gray: 1, alpha: 1)
        let radius = 3.5 / scale
        for (index, point) in handles.enumerated() where index != 4 {
            context.fill(
                CGRect(
                    x: point.x - radius,
                    y: point.y - radius,
                    width: 2 * radius,
                    height: 2 * radius
                )
            )
        }
    }
}
