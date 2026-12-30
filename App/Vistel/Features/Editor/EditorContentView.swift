import AppKit
import VistelCore

@MainActor final class EditorContentView: NSView {
    private(set) var toolbar = EditorToolbarView(frame: .zero)
    private(set) var options = ToolOptionsView(frame: .zero)
    let hints = ToolbarHints()
    private var boundary: NSTrackingArea?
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
            hints.cancel()
            options.update(canvas.router)
            canvas.textInput?.updateStyle(canvas.router.textStyle, map: canvas.transform)
            needsLayout = true
            toolbar.updateSelection(canvas.router.mode)
            window?.invalidateCursorRects(for: canvas)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hints.cancel()
        window?.acceptsMouseMovedEvents = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let boundary { removeTrackingArea(boundary) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        boundary = area
        addTrackingArea(area)
    }

    override func mouseExited(with event: NSEvent) { hints.cancel() }

    override func setFrameSize(_ newSize: NSSize) {
        if newSize != frame.size { hints.cancel() }
        super.setFrameSize(newSize)
    }

    func placeLongImage(at selection: CGRect) {
        guard let window else { return }
        layoutSubtreeIfNeeded()
        let screen = NSScreen.screens.first {
            $0.frame.contains(CGPoint(x: selection.midX, y: selection.midY))
        }
        let visible = (screen ?? window.screen)?.visibleFrame ?? selection
        let rect = CGRect(
            x: selection.midX - visible.width / 2,
            y: selection.midY - visible.height / 2,
            width: visible.width,
            height: visible.height
        )
        window.contentMinSize = CGSize(width: 1, height: 1)
        canvas.useImageViewport(ImageViewport(at: rect))
        canvas.setZoom(nil)
    }

    func restoreDocumentTools(scrollAvailable: Bool) {
        hints.cancel()
        inline = nil
        scroll.isHidden = false
        let regular = EditorToolbarView(frame: .zero)
        regular.invoke = toolbar.invoke
        regular.updateHistory(canUndo: toolbar.isEnabled(.undo), canRedo: toolbar.isEnabled(.redo))
        regular.setScrollAvailable(scrollAvailable)
        regular.updateSelection(canvas.router.mode)
        replaceSubview(toolbar, with: regular)
        toolbar = regular
        let palette = ToolOptionsView(frame: .zero)
        palette.update(canvas.router)
        replaceSubview(options, with: palette)
        options = palette
        needsLayout = true
    }

    override func layout() {
        super.layout()
        if let inline {
            inline.layout(self)
            canvas.updateLayout()
            return
        }
        if let pin = window as? PinWindow, let actions = pin.actions {
            actions.frame.origin = CGPoint(x: bounds.maxX - 152, y: bounds.maxY - 50)
            actions.resize.frame = CGRect(x: bounds.maxX - 21, y: 2, width: 19, height: 19)
            actions.updateVisibility()
            toolbar.frame = CGRect(x: 0, y: bounds.maxY - 44, width: bounds.width, height: 44)
            toolbar.isHidden = pin.compact
            if pin.compact {
                hints.cancel()
                options.isHidden = true
                scroll.frame = bounds
                canvas.updateLayout()
                return
            }
            options.update(canvas.router)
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
        canvas.updateLayout()
    }
}
