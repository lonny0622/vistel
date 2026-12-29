import AppKit
import ScreenPinCore

@MainActor final class EditorContentView: NSView {
    let toolbar = EditorToolbarView(frame: .zero)
    let options = ToolOptionsView(frame: .zero)
    let canvas: CanvasView
    let scroll = NSScrollView()
    var inline: InlineEditor? { didSet { needsLayout = true } }

    init(frame: CGRect, image: CGImage, crop: PixelRect) {
        canvas = CanvasView(image: image, crop: crop)
        super.init(frame: frame)
        scroll.drawsBackground = true
        scroll.backgroundColor = .underPageBackgroundColor
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = canvas
        addSubview(scroll)
        addSubview(toolbar)
        addSubview(options)
        canvas.router.modeChanged = { [weak self] in
            guard let self else { return }
            options.update(canvas.router)
            canvas.textInput?.updateStyle(canvas.router.textStyle, map: canvas.transform)
            needsLayout = true
            toolbar.updateSelection(canvas.router.mode)
            window?.invalidateCursorRects(for: canvas)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        if let inline {
            inline.layout(self)
            scroll.layoutSubtreeIfNeeded()
            canvas.updateLayout()
            return
        }
        let height: CGFloat = 44
        toolbar.frame = CGRect(x: 0, y: bounds.maxY - height, width: bounds.width, height: height)
        let optionsHeight: CGFloat = [.pan, .ocr].contains(canvas.router.mode) ? 0 : 32
        options.frame = CGRect(
            x: 0,
            y: toolbar.frame.minY - optionsHeight,
            width: bounds.width,
            height: optionsHeight
        )
        scroll.frame = CGRect(
            x: 0,
            y: 0,
            width: bounds.width,
            height: max(0, bounds.height - height - optionsHeight)
        )
        scroll.layoutSubtreeIfNeeded()
        canvas.updateLayout()
    }
}
