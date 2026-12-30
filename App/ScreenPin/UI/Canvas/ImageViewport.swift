import AppKit
import ScreenPinCore

/// A floating image has two coordinate systems. Its frame is in screen points
/// (overlay points for inline results), and its clipped document is flipped.
@MainActor final class ImageViewport {
    private var initial: CGRect
    private let inline: Bool
    private(set) var frame: CGRect
    private var drag: (point: CGPoint, rect: CGRect, offset: CGPoint)?

    init(at rect: CGRect, inline: Bool = false) {
        initial = rect
        frame = rect
        self.inline = inline
    }

    private func available(in window: EditorWindow) -> CGRect {
        if inline, let bounds = window.editorContent?.bounds {
            // Keep the badge above and the two rows of editing controls below the image.
            let bottom = min(104, bounds.height * 0.2)
            let top = min(40, bounds.height * 0.1)
            return bounds.insetBy(dx: 8, dy: 0).divided(atDistance: bottom, from: .minYEdge)
                .remainder.divided(atDistance: top, from: .maxYEdge).remainder
        }
        let screen = NSScreen.screens.first {
            $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
        }
        let bounds = (screen ?? window.screen)?.visibleFrame ?? initial
        return bounds.divided(atDistance: chromeHeight(window), from: .maxYEdge).remainder
    }

    private func chromeHeight(_ window: EditorWindow) -> CGFloat {
        if inline || window is PinWindow { return 0 }
        return window.frame.height - window.contentRect(forFrameRect: window.frame).height + 44
            + (window.editorContent?.options.frame.height ?? 0)
    }

    private func imageSize(_ canvas: CanvasView, in bounds: CGRect) -> CGSize {
        let crop = canvas.transform.crop
        let backing = canvas.window?.backingScaleFactor ?? 1
        let limit = inline ? bounds.size : initial.size
        let fit = min(
            min(bounds.width, limit.width) / crop.width,
            min(bounds.height, limit.height) / crop.height
        )
        let scale = canvas.zoom.map { $0 / backing } ?? fit
        return CGSize(width: crop.width * scale, height: crop.height * scale)
    }

    func resize(_ canvas: CanvasView, anchoredAt point: CGPoint? = nil, within limit: CGSize? = nil)
    {
        guard let window = canvas.window as? EditorWindow, let view = window.editorContent,
            (window as? PinWindow)?.compact != false
        else { return }
        let bounds = available(in: window)
        let size = imageSize(canvas, in: bounds)
        let anchor = position(canvas, point: point, window: window, size: size)
        // Transferring a zoomed document must not expand its clip and lose the reading position.
        let cap = limit ?? bounds.size
        let width = max(1, min(size.width.rounded(.up), bounds.width, cap.width))
        let height = max(1, min(size.height.rounded(.up), bounds.height, cap.height))
        let target = CGRect(
            x: min(max(bounds.minX, anchor.x.rounded()), bounds.maxX - width),
            y: min(max(bounds.minY, anchor.y.rounded()), bounds.maxY - height),
            width: width,
            height: height
        )
        apply(target, in: window)
        view.layoutSubtreeIfNeeded()
        canvas.updateLayout()
        scroll(
            view,
            to: CGPoint(x: target.minX - anchor.x, y: anchor.y + size.height - target.maxY)
        )
    }

    private func position(_ canvas: CanvasView, point: CGPoint?, window: EditorWindow, size: CGSize)
        -> CGPoint
    {
        guard let point else {
            return CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2)
        }
        let location = canvas.convert(point, to: nil)
        let anchor = inline ? location : window.convertPoint(toScreen: location)
        let old = canvas.transform.imageFrame
        let x = (point.x - old.minX) / max(0.001, old.width)
        let y = (old.maxY - point.y) / max(0.001, old.height)
        return CGPoint(x: anchor.x - size.width * x, y: anchor.y - size.height * y)
    }

    func fitPin(in rect: CGRect) {
        initial = rect
        frame = rect
    }

    func syncFrame(in window: EditorWindow) {
        guard !inline, let view = window.editorContent else { return }
        frame = window.convertToScreen(view.scroll.frame)
    }

    private func apply(_ target: CGRect, in window: EditorWindow) {
        frame = target
        if !inline {
            var rect = target
            rect.size.height += chromeHeight(window)
            if window.frame != rect { window.setFrame(rect, display: false) }
        }
        window.editorContent?.needsLayout = true
    }

    private func scroll(_ view: EditorContentView, to origin: CGPoint) {
        let clip = view.scroll.contentView
        let proposed = CGRect(origin: origin, size: clip.bounds.size)
        clip.scroll(to: clip.constrainBoundsRect(proposed).origin)
        view.scroll.reflectScrolledClipView(clip)
    }

    func beginDrag(_ event: NSEvent, canvas: CanvasView) -> Bool {
        guard let window = canvas.window as? EditorWindow, let view = window.editorContent,
            canvas.router.mode == .select || canvas.router.mode == .pan
        else { return false }
        if canvas.router.mode == .select {
            guard canvas.canDragImage(at: event) else { return false }
            canvas.router.select(.select)
        }
        if event.clickCount == 2 {
            canvas.setZoom(canvas.zoom == 1 ? nil : 1)
            return true
        }
        syncFrame(in: window)
        drag = (
            window.convertPoint(toScreen: event.locationInWindow), frame,
            view.scroll.contentView.bounds.origin
        )
        return true
    }

    func move(_ event: NSEvent, in window: EditorWindow) -> Bool {
        guard let drag, let view = window.editorContent else { return false }
        let now = window.convertPoint(toScreen: event.locationInWindow)
        let dx = now.x - drag.point.x
        let dy = now.y - drag.point.y
        let clip = view.scroll.contentView
        let panX = view.canvas.bounds.width > clip.bounds.width + 1
        let panY = view.canvas.bounds.height > clip.bounds.height + 1
        var next = drag.rect.offsetBy(dx: panX ? 0 : dx, dy: panY ? 0 : dy)
        if inline {
            let safe = view.bounds.insetBy(dx: 8, dy: 8)
            next.origin.x = min(max(safe.minX, next.minX), safe.maxX - next.width)
            next.origin.y = min(max(safe.minY, next.minY), safe.maxY - next.height)
        }
        apply(next, in: window)
        if panX || panY { scroll(view, to: CGPoint(x: drag.offset.x - dx, y: drag.offset.y + dy)) }
        return true
    }

    func endDrag() -> Bool {
        defer { drag = nil }
        return drag != nil
    }
}
