import AppKit
import ScreenPinCore

@MainActor final class PinWindow: EditorWindow {
    private(set) var pinID = PinID()
    var onChange: (() -> Void)?
    override var canBecomeKey: Bool { true }
    private(set) var actions: PinActionsView?
    var compact = true
    private var spaceHeld = false
    private var dragOffset: CGPoint?
    private(set) var topItem: NSMenuItem?

    override func closeEditor() { close() }

    func configurePin(menu: NSMenu) {
        if let clip = editorContent?.canvas.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(viewportChanged),
                name: NSView.boundsDidChangeNotification,
                object: clip
            )
        }
        title = "屏笺 · 贴图"
        level = .floating
        if let view = editorContent {
            isOpaque = false
            hasShadow = true
            backgroundColor = .clear
            view.wantsLayer = true
            view.layer?.cornerRadius = 8
            view.layer?.masksToBounds = true
            actions = PinActionsView(pin: self)
            actions?.attach(to: view)
            view.needsLayout = true
        }
        topItem = PinContextMenu.append(to: menu, window: self)
        updateTopState()
    }

    @objc private func viewportChanged() { onChange?() }

    func toggleTop() {
        level = level == .floating ? .normal : .floating
        updateTopState()
        onChange?()
    }

    private func updateTopState() {
        let active = level == .floating
        actions?.update()
        topItem?.state = active ? .on : .off
        editorContent?.toolbar.setPinned(active)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53, attachedSheet == nil,
            !(firstResponder is NSText), editorContent?.canvas.router.mode == .select
        {
            if !event.isARepeat { closeEditor() }
            return
        }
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
            if event.clickCount == 2 {
                canvas.setZoom(canvas.zoom == 1 ? nil : 1)
                return true
            }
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

extension PinWindow {
    func recoveryState(documentID: DocumentID) throws(ScreenPinError) -> PinState {
        guard let canvas = editorContent?.canvas else {
            throw ScreenPinError(.notFound, operation: "snapshotPin")
        }
        let bounds = canvas.visibleRect
        let zoom = canvas.zoom ?? min(8, max(0.1, canvas.transform.scale * backingScaleFactor))
        var state = try PinState(
            id: pinID,
            documentID: documentID,
            windowFrame: ScreenRect(
                x: frame.minX,
                y: frame.minY,
                width: frame.width,
                height: frame.height
            ),
            viewport: Viewport(zoom: zoom, panX: bounds.minX, panY: bounds.minY)
        )
        state.isAlwaysOnTop = level == .floating
        state.displayHint = screen.flatMap { Self.displayHint($0) }
        return state
    }

    static func displayHint(_ screen: NSScreen) -> UUID? {
        guard
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? NSNumber,
            let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return nil }
        return UUID(uuidString: CFUUIDCreateString(nil, uuid) as String)
    }
}

extension PinWindow {
    func applyRecovery(_ pin: PersistedPinV1) {
        pinID = pin.pinID
        let saved = pin.windowFrame
        let frame = CGRect(x: saved.x, y: saved.y, width: saved.width, height: saved.height)
        let screen =
            NSScreen.screens.first { screen in
                if let hint = pin.displayHint { return Self.displayHint(screen) == hint }
                return screen.visibleFrame.intersects(frame)
            } ?? NSScreen.main ?? NSScreen.screens.first
        if let screen {
            setFrame(Self.visibleFrame(frame, in: screen.visibleFrame), display: false)
        }
        level = pin.isAlwaysOnTop ? .floating : .normal
        updateTopState()
        contentView?.layoutSubtreeIfNeeded()
        guard let canvas = editorContent?.canvas, let clip = canvas.enclosingScrollView?.contentView
        else { return }
        canvas.setZoom(pin.viewport.zoom)
        let point = CGPoint(x: pin.viewport.panX, y: pin.viewport.panY)
        clip.scroll(
            to: clip.constrainBoundsRect(CGRect(origin: point, size: clip.bounds.size)).origin
        )
        canvas.enclosingScrollView?.reflectScrolledClipView(clip)
    }

    static func visibleFrame(_ saved: CGRect, in visible: CGRect) -> CGRect {
        let width = min(max(160, saved.width), visible.width)
        let height = min(max(152, saved.height), visible.height)
        return CGRect(
            x: min(max(visible.minX, saved.minX), visible.maxX - width),
            y: min(max(visible.minY, saved.minY), visible.maxY - height),
            width: width,
            height: height
        )
    }
}
