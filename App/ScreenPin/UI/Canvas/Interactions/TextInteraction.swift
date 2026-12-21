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
        setAccessibilityLabel("标注文字，按 Command 回车完成")
        canvas.addSubview(self)
        updateStyle(style, map: canvas.transform)
        canvas.window?.makeFirstResponder(self)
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
        if !hasMarkedText() { font = NSFont.systemFont(ofSize: size) }
        frame = CGRect(
            x: start.x,
            y: start.y,
            width: max(40, map.imageFrame.maxX - start.x),
            height: max(size * 1.5, map.imageFrame.maxY - start.y)
        )
    }

    override func keyDown(with event: NSEvent) {
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 36, event.modifierFlags.contains(.command) {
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
        let canvas = superview
        removeFromSuperview()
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
        if !string.isEmpty {
            let item = Annotation(kind: .text(origin: origin, value: string, style: style))
            canvas.router.commit?(.add(item))
        }
        removeFromSuperview()
        canvas.window?.makeFirstResponder(canvas)
        return true
    }
}
