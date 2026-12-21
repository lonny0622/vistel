import AppKit
import ScreenPinCore

@MainActor final class CanvasEventRouter {
    enum Mode: Equatable {
        case select, pan, pen, text, mosaic
        case shape(ShapeTool)
    }
    private enum Gesture {
        case draw(ShapeInteraction)
        case pen(PenInteraction)
        case mosaic(CGPoint)
        case resize(ShapeInteraction)
        case move(SelectionInteraction)
        case pan(CGPoint, CGPoint)
    }
    private(set) var mode: Mode = .select
    private(set) var selected: AnnotationID?
    private(set) var style = StrokeStyle()
    private(set) var textStyle = TextStyle()
    private(set) var blockSize = 12
    var maskDraft: PixelRect? {
        if case .mosaic(let rect, _) = draft?.kind { return rect }
        return nil
    }
    private var gesture: Gesture?
    private var draft: Annotation?
    private var objects: [Annotation] = []
    var modeChanged: (() -> Void)?
    var redraw: (() -> Void)?
    var commit: ((EditMutation) -> Void)?

    var selection: Annotation? { objects.first { $0.id == selected } }
    var visibleObjects: [Annotation] {
        guard let draft else { return objects }
        if !objects.contains(where: { $0.id == draft.id }) { return objects + [draft] }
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

    func setTextStyle(_ value: TextStyle) {
        if let selection, case .text(let origin, let string, let current) = selection.kind {
            if current == value { return }
            commit?(
                .replace(
                    Annotation(
                        id: selection.id,
                        kind: .text(origin: origin, value: string, style: value)
                    )
                )
            )
        } else {
            textStyle = value
        }
        refresh()
    }

    func setBlockSize(_ value: Int) {
        if let selection, case .mosaic(let rect, let current) = selection.kind {
            if current == value { return }
            commit?(
                .replace(Annotation(id: selection.id, kind: .mosaic(rect: rect, blockSize: value)))
            )
        } else {
            blockSize = value
        }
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
        case .select: beginSelection(point, scale: map.scale)
        case .pen:
            let pen = PenInteraction(stroke: style)
            gesture = .pen(pen)
            draft = pen.append(point.pixelPoint)
        case .text: _ = TextInteraction(at: point, style: textStyle, canvas: canvas)
        case .mosaic: gesture = .mosaic(point)
        }
        refresh()
    }

    private func beginSelection(_ point: CGPoint, scale: CGFloat) {
        if let selection,
            let resize = AnnotationHitTester.resize(selection, at: point, scale: scale)
        {
            gesture = .resize(resize)
        } else {
            selected = AnnotationHitTester.hit(point, in: objects, scale: scale)?.id
            if let selection {
                gesture = .move(SelectionInteraction(item: selection, anchor: point))
            }
        }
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
        case .pen(let pen): draft = pen.append(map.crop.cgRect.clamp(point).pixelPoint)
        case .mosaic(let start): draft = mosaic(from: start, to: map.crop.cgRect.clamp(point))
        case .move(let move): draft = move.moved(to: point, in: map.crop.cgRect)
        }
        redraw?()
    }

    private func mosaic(from start: CGPoint, to end: CGPoint) -> Annotation? {
        guard let box = ShapeInteraction.rect(start, end)?.cgRect.integral,
            let rect = ShapeInteraction.rect(box.origin, CGPoint(x: box.maxX, y: box.maxY))
        else { return nil }
        return Annotation(kind: .mosaic(rect: rect, blockSize: blockSize))
    }

    func endDrag(_ event: NSEvent, on canvas: CanvasView) {
        drag(event, on: canvas)
        defer {
            gesture = nil
            draft = nil
            redraw?()
        }
        guard let draft, draft != selection else { return }
        if draft.id == selected { commit?(.replace(draft)) } else { commit?(.add(draft)) }
    }
}
