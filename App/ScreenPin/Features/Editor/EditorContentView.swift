import AppKit
import ScreenPinCore

@MainActor final class EditorContentView: NSView {
    let toolbar = EditorToolbarView(frame: .zero)
    let canvas: CanvasView
    private let scroll = NSScrollView()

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
        canvas.router.modeChanged = { [weak self] in
            guard let self else { return }
            toolbar.updateSelection(canvas.router.mode)
            window?.invalidateCursorRects(for: canvas)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let height: CGFloat = 44
        toolbar.frame = CGRect(x: 0, y: bounds.maxY - height, width: bounds.width, height: height)
        scroll.frame = CGRect(
            x: 0,
            y: 0,
            width: bounds.width,
            height: max(0, bounds.height - height)
        )
        scroll.layoutSubtreeIfNeeded()
        canvas.updateLayout()
    }
}
