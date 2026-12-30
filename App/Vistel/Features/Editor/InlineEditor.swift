import AppKit
import VistelCore

/// Keeps the editor's image, OCR and annotation coordinates together inside the selected rectangle.
@MainActor final class InlineEditor {
    let background: QuickSelectionView
    private var dragOrigin: CGPoint?
    private let message = NSTextField(labelWithString: "")
    private var dismissal: Task<Void, Never>?
    private let isLong: Bool
    private let initialArea: CGRect
    private var dragging = false
    var onEscape: (() -> Void)?
    var onExit: (() -> Void)?

    init(desktop: QuickSelectionView.Desktop, region: CaptureRegion, isLong: Bool) {
        background = QuickSelectionView(desktop: desktop, region: region)
        self.isLong = isLong
        initialArea = background.area
    }

    func install(in window: EditorWindow) {
        guard let view = window.editorContent else { return }
        window.animationBehavior = .none
        if !(window is SelectionOverlayWindow) {
            window.styleMask = [.borderless]
            window.hasShadow = false
            window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.contentMinSize = .zero
            window.setFrame(background.desktop.frame, display: false)
        }
        view.inline = self
        view.addSubview(background, positioned: .below, relativeTo: view.scroll)
        view.toolbar.floating = true
        view.toolbar.moveBar = { [weak self, weak view] origin in
            self?.dragOrigin = origin
            view?.needsLayout = true
        }
        FloatingToolbarLayout.style(view.options)
        view.options.useInlinePalette()
        message.textColor = .white
        message.alignment = .center
        message.backgroundColor = NSColor.black.withAlphaComponent(0.78)
        message.drawsBackground = true
        message.wantsLayer = true
        message.layer?.cornerRadius = 8
        message.layer?.masksToBounds = true
        message.isHidden = true
        view.addSubview(message)
        view.layoutSubtreeIfNeeded()
        if isLong {
            view.canvas.useImageViewport(ImageViewport(at: initialArea, inline: true))
            view.canvas.setZoom(nil)
        }
        window.makeFirstResponder(view.canvas)
    }

    /// Keep the existing canvas and view token, including queued edits and undo history.
    func detachIfEdited(in window: EditorWindow, startScroll: (() -> Void)?) {
        guard let view = window.editorContent, view.inline === self, onEscape != nil,
            isLong || window.commands?.pending != nil || view.canvas.textInput != nil
                || view.toolbar.isEnabled(.undo) || view.toolbar.isEnabled(.redo)
        else { return }
        let visible = window.screen?.visibleFrame ?? background.desktop.frame
        var frame = pinFrame(in: window)
        frame.size.width = min(900, max(360, frame.width))
        frame.size.height = min(650, max(250, frame.height))
        window.orderOut(nil)
        dismissal?.cancel()
        background.removeFromSuperview()
        message.removeFromSuperview()
        window.didClose = nil
        window.commands?.startScroll = startScroll
        if isLong { view.canvas.useImageViewport(nil) }
        view.restoreDocumentTools(scrollAvailable: startScroll != nil)
        window.level = .normal
        window.collectionBehavior = []
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.title = "Vistel"
        window.hasShadow = true
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        window.contentMinSize = NSSize(width: 160, height: 120)
        window.setFrame(PinWindow.visibleFrame(frame, in: visible), display: false)
        if isLong { view.placeLongImage(at: frame) }
        window.orderBack(nil)
    }

    func pinFrame(in window: EditorWindow) -> CGRect {
        let frame = window.convertToScreen(background.area)
        if isLong { return frame }
        return PinWindow.visibleFrame(
            frame,
            in: window.screen?.visibleFrame ?? background.desktop.frame
        )
    }

    func layout(_ view: EditorContentView) {
        let bounds = view.bounds
        background.frame = bounds
        background.outputCrop = view.canvas.transform.crop
        background.adjustable = canAdjust(view)
        background.needsDisplay = true
        let area = view.canvas.imageViewport?.frame ?? initialArea
        if isLong { background.showResult(in: area) }
        view.scroll.frame = area
        let bar = FloatingToolbarLayout.position(in: bounds, selection: area, dragged: dragOrigin)
        view.toolbar.frame = bar
        view.options.frame = FloatingToolbarLayout.palette(
            in: bounds,
            by: bar,
            selection: area,
            width: view.options.preferredWidth
        )
    }

    func notify(_ text: String) {
        dismissal?.cancel()
        message.stringValue = text
        message.isHidden = text.isEmpty
        guard !text.isEmpty else { return }
        let bounds = background.bounds
        let width = min(bounds.width, message.intrinsicContentSize.width + 28)
        message.frame = CGRect(
            x: bounds.midX - width / 2,
            y: bounds.maxY - 63,
            width: width,
            height: 32
        )
        dismissal = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(2.6)) } catch { return }
            self?.message.isHidden = true
        }
    }

    private func canAdjust(_ view: EditorContentView) -> Bool {
        !isLong && view.canvas.router.mode == .select && view.canvas.zoom == nil
            && view.canvas.textInput == nil && !view.toolbar.isEnabled(.undo)
            && !view.toolbar.isEnabled(.redo)
    }

    func fullScreen(_ event: NSEvent, in window: EditorWindow) -> Bool {
        guard event.keyCode == 0, event.modifierFlags.contains(.command),
            window.attachedSheet == nil, !(window.firstResponder is NSText),
            let view = window.editorContent, canAdjust(view)
        else { return false }
        background.fullScreenSelection()
        return true
    }

    func handle(_ event: NSEvent, in window: EditorWindow) -> Bool {
        guard window.attachedSheet == nil, let view = window.editorContent else { return false }
        if view.toolbar.handleGrip(event) || shouldExit(event, view: view) { return true }
        guard view.canvas.textInput == nil, view.canvas.router.mode != .ocr else { return false }
        switch event.type {
        case .keyDown: return key(event, window: window, view: view)
        case .leftMouseDown: return press(event, window: window, view: view)
        case .leftMouseDragged where dragging:
            view.scroll.isHidden = true
            view.toolbar.isHidden = true
            background.mouseDragged(with: event)
            return true
        case .leftMouseUp where dragging:
            dragging = false
            background.mouseUp(with: event)
            view.scroll.isHidden = false
            view.toolbar.isHidden = false
            return true
        default: return false
        }
    }

    private func shouldExit(_ event: NSEvent, view: EditorContentView) -> Bool {
        guard event.type == .keyDown, event.keyCode == 53, view.canvas.textInput == nil else {
            return false
        }
        if !event.isARepeat { onEscape?() }
        return true
    }

    private func press(_ event: NSEvent, window: EditorWindow, view: EditorContentView) -> Bool {
        let location = event.locationInWindow
        guard !view.toolbar.frame.contains(location),
            view.options.isHidden || !view.options.frame.contains(location),
            view.canvas.router.mode != .crop
        else { return false }
        if !isLong && event.clickCount == 2 && initialArea.contains(location) {
            if view.canvas.router.editText(at: event, canvas: view.canvas) { return true }
            window.commands?.copyImageAndClose(nil)
            return true
        }
        guard canAdjust(view) else { return false }
        dragging = true
        background.mouseDown(with: event)
        return true
    }

    private func key(_ event: NSEvent, window: EditorWindow, view: EditorContentView) -> Bool {
        guard [36, 76].contains(event.keyCode), view.canvas.router.mode != .crop else {
            return false
        }
        if !event.isARepeat { window.commands?.copyImageAndClose(nil) }
        return true
    }
}
