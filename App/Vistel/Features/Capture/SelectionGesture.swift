import AppKit

/// AppKit-local points. A click locks the proposed window, a drag always takes precedence.
struct SelectionGesture {
    private let start: CGPoint
    private let original: CGRect
    private let horizontal: Int
    private let vertical: Int
    private let moving: Bool
    private let fresh: Bool

    init(start: CGPoint, proposed: CGRect, locked: Bool) {
        self.start = start
        original = proposed
        fresh = !locked || !proposed.insetBy(dx: -6, dy: -6).contains(start)
        horizontal = Self.edge(start.x, proposed.minX, proposed.maxX)
        vertical = Self.edge(start.y, proposed.minY, proposed.maxY)
        moving = horizontal == 0 && vertical == 0
    }

    private static func edge(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> Int {
        if abs(value - low) < 6 { return -1 }
        if abs(value - high) < 6 { return 1 }
        return 0
    }

    func area(to point: CGPoint, within bounds: CGRect) -> CGRect {
        let end = CGPoint(
            x: min(bounds.maxX, max(0, point.x)),
            y: min(bounds.maxY, max(0, point.y))
        )
        let dx = end.x - start.x
        let dy = end.y - start.y
        guard hypot(dx, dy) >= 3 else { return original }
        if fresh {
            let area = CGRect(x: start.x, y: start.y, width: dx, height: dy).standardized
            return area.isEmpty ? original : area
        }
        if moving {
            return original.offsetBy(
                dx: min(bounds.maxX - original.maxX, max(-original.minX, dx)),
                dy: min(bounds.maxY - original.maxY, max(-original.minY, dy))
            )
        }
        let left = horizontal < 0 ? min(end.x, original.maxX - 1) : original.minX
        let right = horizontal > 0 ? max(end.x, original.minX + 1) : original.maxX
        let bottom = vertical < 0 ? min(end.y, original.maxY - 1) : original.minY
        let top = vertical > 0 ? max(end.y, original.minY + 1) : original.maxY
        return CGRect(x: left, y: bottom, width: right - left, height: top - bottom).intersection(
            bounds
        )
    }
}
