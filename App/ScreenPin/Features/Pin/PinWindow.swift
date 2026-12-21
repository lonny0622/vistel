import AppKit
import ScreenPinCore

@MainActor final class PinWindow: EditorWindow {
    let pinID = PinID()
    private var spaceHeld = false
    private var dragOffset: CGPoint?
    private(set) var topItem: NSMenuItem?

    func configurePin(menu: NSMenu) {
        title = "屏笺 · 贴图"
        level = .floating
        topItem = PinContextMenu.append(to: menu, window: self)
        updateTopState()
    }

    func toggleTop() {
        level = level == .floating ? .normal : .floating
        updateTopState()
    }

    private func updateTopState() {
        let active = level == .floating
        topItem?.state = active ? .on : .off
        editorContent?.toolbar.setPinned(active)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyUp, event.keyCode == 49, spaceHeld {
            spaceHeld = false
            return
        }
        if event.type == .keyDown, event.keyCode == 49, !(firstResponder is NSText),
            attachedSheet == nil
        {
            spaceHeld = true
            return
        }
        if !handleOCRDrag(event) { super.sendEvent(event) }
    }

    private func handleOCRDrag(_ event: NSEvent) -> Bool {
        guard let canvas = editorContent?.canvas, canvas.router.mode == .ocr else { return false }
        switch event.type {
        case .leftMouseDown where spaceHeld:
            return canvas.visibleRect.contains(canvas.convert(event.locationInWindow, from: nil))
                && beginDrag(event, canvas: canvas)
        case .leftMouseDragged: return dragPin(event)
        case .leftMouseUp: return endDrag()
        default: return false
        }
    }

    override func resignKey() {
        spaceHeld = false
        dragOffset = nil
        super.resignKey()
    }

    func beginDrag(_ event: NSEvent, canvas: CanvasView) -> Bool {
        dragOffset = nil
        if !spaceHeld {
            guard canvas.router.mode == .select else { return false }
            if event.clickCount == 2 {
                canvas.setZoom(canvas.zoom == 1 ? nil : 1)
                return true
            }
            let map = canvas.transform
            let point = map.sourcePoint(for: canvas.convert(event.locationInWindow, from: nil))
            if let item = canvas.router.selection,
                AnnotationHitTester.resize(item, at: point, scale: map.scale) != nil
            {
                return false
            }
            guard
                AnnotationHitTester.hit(point, in: canvas.router.visibleObjects, scale: map.scale)
                    == nil
            else { return false }
            canvas.router.select(.select)
        }
        dragOffset = event.locationInWindow
        return true
    }

    func dragPin(_ event: NSEvent) -> Bool {
        guard let dragOffset else { return false }
        let point = convertPoint(toScreen: event.locationInWindow)
        setFrameOrigin(CGPoint(x: point.x - dragOffset.x, y: point.y - dragOffset.y))
        return true
    }

    func endDrag() -> Bool {
        defer { dragOffset = nil }
        return dragOffset != nil
    }
}
