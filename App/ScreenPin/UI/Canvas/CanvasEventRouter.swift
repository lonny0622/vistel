import AppKit
import ScreenPinCore

@MainActor final class CanvasEventRouter {
    enum Mode: Equatable {
        case select, pan
        case shape(ShapeTool)
    }
    private enum Gesture {
        case draw(ShapeInteraction)
        case resize(ShapeInteraction)
        case move(SelectionInteraction)
        case pan(CGPoint, CGPoint)
    }
    private(set) var mode: Mode = .select
    private(set) var selected: AnnotationID?
    private(set) var style = StrokeStyle()
    private var gesture: Gesture?
    private var draft: Annotation?
    private var objects: [Annotation] = []
    var modeChanged: (() -> Void)?
    var redraw: (() -> Void)?
    var commit: ((EditMutation) -> Void)?

    var selection: Annotation? { objects.first { $0.id == selected } }
    var visibleObjects: [Annotation] {
        guard let draft else { return objects }
        if case .draw = gesture { return objects + [draft] }
        return objects.map { $0.id == draft.id ? draft : $0 }
    }

    func load(_ annotations: [Annotation]) {
        objects = annotations
        if selection == nil { selected = nil }
        refresh()
    }

    private func refresh() {
        modeChanged?()
        redraw?()
    }

    func select(_ next: Mode) {
        gesture = nil
        draft = nil
        selected = nil
        mode = next
        refresh()
    }

    func setStyle(_ next: StrokeStyle) {
        if let selection {
            guard selection.kind.stroke != next else { return }
            commit?(.replace(Annotation(id: selection.id, kind: selection.kind.styled(next))))
        } else {
            style = next
        }
        refresh()
    }

    func deleteSelection() { if let selected, gesture == nil { commit?(.remove(selected)) } }

    func begin(_ event: NSEvent, on canvas: CanvasView) {
        let map = canvas.transform
        let location = canvas.convert(event.locationInWindow, from: nil)
        let point = map.sourcePoint(for: location)
        draft = nil
        gesture = nil
        if mode == .pan {
            gesture = .pan(
                event.locationInWindow,
                canvas.enclosingScrollView?.contentView.bounds.origin ?? .zero
            )
            return
        }
        guard map.imageFrame.contains(location) || (mode == .select && selection != nil) else {
            return
        }
        switch mode {
        case .pan: return
        case .shape(let tool):
            gesture = .draw(ShapeInteraction(tool: tool, start: point, style: style))
        case .select:
            if let selection,
                let resize = AnnotationHitTester.resize(selection, at: point, scale: map.scale)
            {
                gesture = .resize(resize)
            } else {
                selected = AnnotationHitTester.hit(point, in: objects, scale: map.scale)?.id
                if let selection {
                    gesture = .move(SelectionInteraction(item: selection, anchor: point))
                }
            }
        }
        refresh()
    }

    func drag(_ event: NSEvent, on canvas: CanvasView) {
        guard let gesture else { return }
        let map = canvas.transform
        let point = map.sourcePoint(for: canvas.convert(event.locationInWindow, from: nil))
        switch gesture {
        case .pan(let origin, let scroll):
            guard let clip = canvas.enclosingScrollView?.contentView else { return }
            let next = CGPoint(
                x: scroll.x - event.locationInWindow.x + origin.x,
                y: scroll.y + event.locationInWindow.y - origin.y
            )
            clip.scroll(
                to: clip.constrainBoundsRect(CGRect(origin: next, size: clip.bounds.size)).origin
            )
            clip.enclosingScrollView?.reflectScrolledClipView(clip)
        case .draw(let shape), .resize(let shape):
            draft = shape.shape(
                to: point,
                shift: event.modifierFlags.contains(.shift),
                bounds: map.crop.cgRect
            )
        case .move(let move): draft = move.moved(to: point, in: map.crop.cgRect)
        }
        redraw?()
    }

    func endDrag(_ event: NSEvent, on canvas: CanvasView) {
        drag(event, on: canvas)
        defer {
            gesture = nil
            draft = nil
            redraw?()
        }
        guard let draft, draft != selection else { return }
        if case .draw = gesture { commit?(.add(draft)) } else { commit?(.replace(draft)) }
    }
}
