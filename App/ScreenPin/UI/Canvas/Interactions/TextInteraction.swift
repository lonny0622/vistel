import AppKit
import ScreenPinCore

@MainActor final class TextInteraction: NSTextView {
    private let storage = NSTextStorage()
    private let origin: PixelPoint
    private var style: TextStyle
    private var finished = false

    init(at point: CGPoint, style: TextStyle, canvas: CanvasView) {
        self.origin = point.pixelPoint
        self.style = style
        let manager = NSLayoutManager()
        let container = NSTextContainer(containerSize: CGSize(width: 100000, height: 100000))
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)
        isRichText = false
        allowsUndo = true
        drawsBackground = false
        insertionPointColor = .controlAccentColor
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        isHorizontallyResizable = true
        textContainer?.widthTracksTextView = false
        textContainer?.containerSize = CGSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        setAccessibilityLabel("标注文字，回车完成，Shift 加回车换行，Esc 取消")
        wantsLayer = true
        layer?.borderWidth = 1
        layer?.borderColor = DesignTheme.color(0x107efd).cgColor
        layer?.cornerRadius = 3
        canvas.addSubview(self)
        updateStyle(style, map: canvas.transform)
        canvas.window?.makeFirstResponder(self)
        canvas.router.modeChanged?()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    func updateStyle(_ value: TextStyle, map: CanvasTransform) {
        guard !hasMarkedText() else { return }
        style = value
        let tint = style.color
        textColor = NSColor(
            srgbRed: tint.red,
            green: tint.green,
            blue: tint.blue,
            alpha: tint.alpha
        )
        reposition(map)
    }

    func reposition(_ map: CanvasTransform) {
        let start = map.viewPoint(for: CGPoint(x: origin.x, y: origin.y))
        let size = style.size * map.scale
        guard !hasMarkedText() else { return }
        let typeface = NSFont.systemFont(ofSize: size, weight: .semibold)
        font = typeface
        let rows = string.components(separatedBy: "\n")
        let longest =
            rows.map { ($0 as NSString).size(withAttributes: [.font: typeface]).width }.max() ?? 0
        let width = min(
            map.imageFrame.width,
            max(string.isEmpty ? size * 4.4 : size * 1.25, ceil(longest) + 6)
        )
        let height = min(map.imageFrame.height, max(20, CGFloat(rows.count) * size * 1.35 + 5))
        frame = CGRect(
            x: min(start.x, map.imageFrame.maxX - width),
            y: min(start.y, map.imageFrame.maxY - height),
            width: width,
            height: height
        )
        layer?.backgroundColor = string.isEmpty ? DesignTheme.color(0xf6faff, 0.94).cgColor : nil
        needsDisplay = true
    }
    override func didChangeText() {
        super.didChangeText()
        if let canvas = superview as? CanvasView { reposition(canvas.transform) }
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty, let font {
            ("输入文字" as NSString).draw(
                at: CGPoint(x: 2, y: 1),
                withAttributes: [.font: font, .foregroundColor: DesignTheme.muted]
            )
        }
    }

    override func keyDown(with event: NSEvent) {
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }
        if [36, 76].contains(event.keyCode), event.modifierFlags.contains(.shift) {
            insertNewline(nil)
        } else if [36, 76].contains(event.keyCode) {
            _ = finish()
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        if hasMarkedText() {
            // keyDown first gives the IME its normal opportunity to consume Escape.
            let range = markedRange()
            inputContext?.discardMarkedText()
            if hasMarkedText() { insertText("", replacementRange: range) }
            return
        }
        finished = true
        let canvas = superview as? CanvasView
        removeFromSuperview()
        canvas?.router.editingText = nil
        canvas?.router.modeChanged?()
        canvas?.router.redraw?()
        canvas?.window?.makeFirstResponder(canvas)
    }

    @discardableResult func finish() -> Bool {
        guard !finished else { return true }
        guard !hasMarkedText(), let canvas = superview as? CanvasView else { return false }
        guard string.unicodeScalars.count <= 10000 else {
            window?.subtitle = "文字超出 10,000 个 Unicode 标量，请缩短后提交。"
            return false
        }
        finished = true
        let id = canvas.router.editingText
        let previous = canvas.router.visibleObjects.first { $0.id == id }
        if !string.isEmpty {
            let start = canvas.transform.sourcePoint(for: frame.origin)
            let point = PixelPoint(
                x: max(0, min(origin.x, start.x)),
                y: max(0, min(origin.y, start.y))
            )
            let item = Annotation(
                id: id ?? AnnotationID(),
                kind: .text(origin: point, value: string, style: style)
            )
            if previous != item { canvas.router.commit?(id == nil ? .add(item) : .replace(item)) }
        } else if let id {
            canvas.router.commit?(.remove(id))
        }
        removeFromSuperview()
        canvas.router.editingText = nil
        canvas.router.modeChanged?()
        canvas.router.redraw?()
        canvas.window?.makeFirstResponder(canvas)
        return true
    }
}
