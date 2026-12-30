import AppKit
import ScreenPinCore
import ScreenPinImaging

@MainActor final class SelectionHandlesView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let canvas = superview as? CanvasView,
            let context = NSGraphicsContext.current?.cgContext
        else { return }
        let map = canvas.transform
        let router = canvas.router
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: map.imageFrame)
        context.translateBy(x: map.imageFrame.minX, y: map.imageFrame.minY)
        context.scaleBy(x: map.scale, y: map.scale)
        context.translateBy(x: -map.crop.x, y: -map.crop.y)
        let objects = router.visibleObjects.filter { $0.id != router.editingText }
        AnnotationRenderer.draw(objects, in: context)
        router.crop?.draw(in: context, scale: map.scale)

        context.setStrokeColor(NSColor.controlAccentColor.cgColor)
        context.setFillColor(NSColor.white.cgColor)
        context.setLineWidth(1.5 / map.scale)
        if let rect = router.maskDraft { context.stroke(rect.cgRect) }
        guard let item = objects.first(where: { $0.id == router.selected }) else { return }
        let radius = 4 / map.scale
        for point in AnnotationHitTester.handles(item.kind) {
            let box = CGRect(
                x: point.x - radius,
                y: point.y - radius,
                width: 2 * radius,
                height: 2 * radius
            )
            context.fillEllipse(in: box)
            context.strokeEllipse(in: box)
        }
    }
}
