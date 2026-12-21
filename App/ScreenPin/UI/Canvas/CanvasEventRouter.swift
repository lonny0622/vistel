import AppKit

@MainActor final class CanvasEventRouter {
    enum Mode: Equatable { case select, pan }

    private(set) var mode: Mode = .select
    private var dragOrigin: CGPoint?
    private var initialScroll = CGPoint.zero
    var modeChanged: (() -> Void)?

    func select(_ next: Mode) {
        endDrag()
        mode = next
        modeChanged?()
    }

    func begin(at point: CGPoint, in clip: NSClipView) {
        guard mode == .pan else { return }
        dragOrigin = point
        initialScroll = clip.bounds.origin
    }

    func drag(to point: CGPoint, in clip: NSClipView) {
        guard let dragOrigin else { return }
        let origin = CGPoint(
            x: initialScroll.x - point.x + dragOrigin.x,
            y: initialScroll.y + point.y - dragOrigin.y
        )
        clip.scroll(
            to: clip.constrainBoundsRect(CGRect(origin: origin, size: clip.bounds.size)).origin
        )
        clip.enclosingScrollView?.reflectScrolledClipView(clip)
    }

    func endDrag() { dragOrigin = nil }
}
