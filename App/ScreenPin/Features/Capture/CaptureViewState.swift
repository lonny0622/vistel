import AppKit
import ScreenPinCore
import ScreenPinMacPlatform

/// Rectangle interaction uses the overlay's top-left point coordinates.
struct CaptureViewState {
    private(set) var rectangle: CGRect?
    private var anchor: CGPoint?
    private var previous: CGPoint?
    var movesSelection = false

    mutating func begin(at point: CGPoint, in bounds: CGRect) {
        guard bounds.contains(point) else { return }
        previous = point
        if movesSelection, let rectangle, rectangle.contains(point) {
            anchor = rectangle.origin
        } else {
            rectangle = nil
            anchor = point
        }
    }

    mutating func drag(to point: CGPoint, in bounds: CGRect) {
        guard let anchor, let previous else { return }
        let next = CGPoint(
            x: min(bounds.maxX, max(bounds.minX, point.x)),
            y: min(bounds.maxY, max(bounds.minY, point.y))
        )
        if movesSelection, let rectangle {
            let dx = min(
                bounds.maxX - rectangle.maxX,
                max(bounds.minX - rectangle.minX, next.x - previous.x)
            )
            let dy = min(
                bounds.maxY - rectangle.maxY,
                max(bounds.minY - rectangle.minY, next.y - previous.y)
            )
            self.rectangle = rectangle.offsetBy(dx: dx, dy: dy)
            self.anchor = CGPoint(x: anchor.x + dx, y: anchor.y + dy)
        } else {
            let area = CGRect(
                x: min(anchor.x, next.x),
                y: min(anchor.y, next.y),
                width: abs(next.x - anchor.x),
                height: abs(next.y - anchor.y)
            )
            rectangle = area.isEmpty ? nil : area
        }
        self.previous = next
    }

    mutating func end() {
        anchor = nil
        previous = nil
    }

    func region(in space: CaptureSpace) throws(ScreenPinError) -> CaptureRegion? {
        guard let rectangle else { return nil }
        let screen = space.appKitFrame
        let global = CGRect(
            x: screen.x + rectangle.minX,
            y: screen.y + screen.height - rectangle.maxY,
            width: rectangle.width,
            height: rectangle.height
        )
        return try ScreenCoordinateMapper.region(for: global, in: space)
    }
}
