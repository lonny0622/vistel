import AppKit
import ScreenPinCore

@MainActor final class CanvasEventRouter {
    enum Mode: Equatable {
        case select, pan, pen, highlighter, number, text, mosaic, crop, ocr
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
    private(set) var marker = StrokeStyle(
        color: ColorRGBA(red: 1, green: 191.0 / 255, blue: 0),
        width: 18
    )
    private(set) var number = StrokeStyle(width: 14)
    private var queuedNumbers: [AnnotationID: Int] = [:]
    var editingText: AnnotationID?
    var nextNumber: Int {
        let highest =
            objects.compactMap { item -> Int? in
                if case .number(_, let value, _) = item.kind { return value }
                return nil
            }.max() ?? 0
        return max(highest, queuedNumbers.values.max() ?? 0) + 1
    }
    var activeStroke: StrokeStyle {
        if let stroke = selection?.kind.stroke { return stroke }
        switch mode {
        case .highlighter: return marker
        case .number: return number
        default: return style
        }
    }
    private(set) var textStyle = TextStyle()
    private(set) var blockSize = 12
    var maskDraft: PixelRect? {
        if case .mosaic(let rect, _) = draft?.kind { return rect }
        return nil
    }
    private(set) var crop: CropInteraction?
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

    func configure(_ defaults: AnnotationPreferences) {
        style = defaults.defaultStroke
        textStyle = defaults.defaultText
        blockSize = defaults.mosaicBlockSize
        refresh()
    }

    func load(_ annotations: [Annotation]) {
        objects = annotations
        if !queuedNumbers.isEmpty { for item in objects { queuedNumbers[item.id] = nil } }
        if selection == nil { selected = nil }
        refresh()
    }

    private func refresh() {
        modeChanged?()
        redraw?()
    }

    func beginCrop(_ bounds: PixelRect) {
        select(.crop)
        crop = CropInteraction(crop: bounds)
        refresh()
    }

    func confirmCrop() {
        guard mode == .crop else { return }
        if let result = crop?.result { commit?(.setCrop(result)) }
        select(.select)
    }

    func select(_ next: Mode) {
        crop = nil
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
            switch mode {
            case .number: number = next
            case .highlighter: marker = next
            default: style = next
            }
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
        if mode == .crop {
            crop?.begin(point, scale: map.scale)
            return
        }
        if mode == .pan {
            gesture = .pan(
                event.locationInWindow,
                canvas.enclosingScrollView?.contentView.bounds.origin ?? .zero
            )
            return
        }
        if mode == .select, selection != nil {
            // Resize handles can extend beyond the image.
            beginSelection(point, scale: map.scale)
        } else {
            guard let start = map.annotationStart(for: location) else { return }
            beginDrawing(start, on: canvas)
        }
        refresh()
    }

    private func beginDrawing(_ point: CGPoint, on canvas: CanvasView) {
        switch mode {
        case .pan, .crop, .ocr: return
        case .shape(let tool):
            gesture = .draw(ShapeInteraction(tool: tool, start: point, style: style))
        case .select: beginSelection(point, scale: canvas.transform.scale)
        case .number: stamp(at: point, in: canvas.transform.crop.cgRect)
        case .pen, .highlighter:
            let pen = PenInteraction(stroke: activeStroke, highlight: mode == .highlighter)
            gesture = .pen(pen)
            draft = pen.append(point.pixelPoint)
        case .text: _ = TextInteraction(at: point, style: textStyle, canvas: canvas)
        case .mosaic: gesture = .mosaic(point)
        }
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
        let map = canvas.transform
        let point = map.sourcePoint(for: canvas.convert(event.locationInWindow, from: nil))
        if mode == .crop {
            crop?.drag(point)
            redraw?()
            return
        }
        guard let gesture else { return }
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
        case .mosaic(let start): draft = mosaic(from: start, to: point, in: map.crop.cgRect)
        case .move(let move): draft = move.moved(to: point, in: map.crop.cgRect)
        }
        redraw?()
    }

    private func mosaic(from start: CGPoint, to end: CGPoint, in bounds: CGRect) -> Annotation? {
        guard
            let box = ShapeInteraction.rect(start, bounds.clamp(end))?.cgRect.integral.intersection(
                bounds
            ), !box.isEmpty,
            let rect = ShapeInteraction.rect(box.origin, CGPoint(x: box.maxX, y: box.maxY))
        else { return nil }
        return Annotation(kind: .mosaic(rect: rect, blockSize: blockSize))
    }

    func endDrag(_ event: NSEvent, on canvas: CanvasView) {
        drag(event, on: canvas)
        crop?.end()
        defer {
            gesture = nil
            draft = nil
            redraw?()
        }
        guard let draft, draft != selection else { return }
        if draft.id == selected { commit?(.replace(draft)) } else { commit?(.add(draft)) }
    }
}

extension CanvasEventRouter {
    private func stamp(at point: CGPoint, in bounds: CGRect) {
        let value = nextNumber
        guard value <= Limits.maxAnnotations else { return }
        var stroke = number
        stroke.width = min(stroke.width, bounds.width / 2, bounds.height / 2)
        let center = bounds.insetBy(dx: stroke.width, dy: stroke.width).clamp(point)
        let item = Annotation(
            kind: .number(center: center.pixelPoint, value: value, stroke: stroke)
        )
        queuedNumbers[item.id] = value
        commit?(.add(item))
    }
    func rejected(_ item: Annotation) {
        queuedNumbers[item.id] = nil
        refresh()
    }

    func editText(at event: NSEvent, canvas: CanvasView) -> Bool {
        guard mode == .select || mode == .text else { return false }
        let map = canvas.transform
        let point = map.sourcePoint(for: canvas.convert(event.locationInWindow, from: nil))
        guard let item = AnnotationHitTester.hit(point, in: objects, scale: map.scale),
            case .text(let origin, let string, let style) = item.kind
        else { return false }
        select(.text)
        textStyle = style
        editingText = item.id
        let input = TextInteraction(
            at: CGPoint(x: origin.x, y: origin.y),
            style: style,
            canvas: canvas
        )
        input.string = string
        input.selectAll(nil)
        refresh()
        return true
    }
}
