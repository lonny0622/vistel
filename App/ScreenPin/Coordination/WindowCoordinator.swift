import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform

@MainActor final class WindowCoordinator: NSObject, NSWindowDelegate {
    private struct OpenWindow {
        let window: EditorWindow
        let token: ViewToken
    }

    private let documents: DocumentStore
    private let images: ImagePipeline
    private let registry: WindowRegistry
    private let output: ExportService
    private let textOverlays = LiveTextController.ReuseSlot()
    private var presenting: Set<ViewTokenID> = []
    private var windows: [ObjectIdentifier: OpenWindow] = [:]
    private var closing: [ViewTokenID: Task<Void, Never>] = [:]

    init(
        documents: DocumentStore,
        images: ImagePipeline,
        registry: WindowRegistry,
        output: ExportService
    ) {
        self.documents = documents
        self.images = images
        self.registry = registry
        self.output = output
    }

    var preferences: () -> SettingsDraft = { SettingsDraft() }
    var pinsChanged: (() -> Void)?

    func restore(_ handle: DocumentHandle, pin: PersistedPinV1) async throws(ScreenPinError) {
        let window = try await prepare(handle, pinned: true)
        guard let restored = window as? PinWindow, !Task.isCancelled else {
            await close(window)
            throw ScreenPinError(.cancelled, operation: "restorePin")
        }
        restored.applyRecovery(pin)
        restored.orderFront(nil)
    }

    func windowDidMove(_ notification: Notification) {
        if let editor = notification.object as? EditorWindow {
            editor.editorContent?.canvas.floating?.syncFrame(in: editor)
        }
        if notification.object is PinWindow { pinsChanged?() }
    }

    func windowWillResize(_ sender: NSWindow, to proposed: NSSize) -> NSSize {
        guard let pin = sender as? PinWindow, pin.compact, let view = pin.editorContent else {
            return proposed
        }
        let crop = view.canvas.transform.crop
        let ratio = crop.width / crop.height
        let width: CGFloat
        if proposed.height == pin.frame.height {
            width = proposed.width
        } else if proposed.width == pin.frame.width {
            width = proposed.height * ratio
        } else {
            let size = CGSize(width: crop.width, height: crop.height)
            width = crop.width * ResizeGrip.scale(for: proposed, relativeTo: size)
        }
        return NSSize(width: max(1, width), height: max(1, width / ratio))
    }

    func windowDidResize(_ notification: Notification) {
        if let pin = notification.object as? PinWindow, pin.compact, pin.inLiveResize {
            pin.editorContent?.canvas.fitResizedPin(in: pin.frame)
            pin.editorContent?.needsLayout = true
        }
        if notification.object is PinWindow { pinsChanged?() }
    }

    func preserveInlineDocument() {
        for record in windows.values {
            let window = record.window
            guard window.isVisible, let inline = window.editorContent?.inline else { continue }
            inline.detachIfEdited(in: window, startScroll: startScroll)
        }
    }

    func finishPinEdits() async {
        let edits = windows.values.compactMap { ($0.window as? PinWindow)?.commands?.pending }
        for edit in edits { await edit.value }
    }

    func recoveryPins() throws(ScreenPinError) -> [PinState] {
        var pins = [PinState]()
        for record in windows.values {
            guard let window = record.window as? PinWindow else { continue }
            pins.append(try window.recoveryState(documentID: record.token.documentID))
        }
        return pins.sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
    }

    var startScroll: (() -> Void)?
    var hasSavePanel: Bool { windows.values.contains { $0.window.commands?.savePanel != nil } }

    /// Takes ownership of the initial view once the window is installed, or closes it on failure.
    func prepare(
        _ document: DocumentHandle,
        pinned: Bool = false,
        selection: (SelectionOverlayWindow, InlineEditor)? = nil
    ) async throws(ScreenPinError) -> NSWindow {
        let token = document.initialView
        guard !windows.values.contains(where: { $0.token == token }), closing[token.id] == nil,
            presenting.insert(token.id).inserted
        else { throw ScreenPinError(.busy, operation: "presentDocument") }
        defer { presenting.remove(token.id) }

        let owner = LeaseOwner.view(token.id)
        do throws(ScreenPinError) {
            let read = try await documents.checkout(document.documentID, owner: owner)
            let preview = try await images.canvasBackground(read, owner: owner)
            await images.release(read.source.leaseID)
            let image = try await images.presentationCGImage(preview)
            let history = try await documents.historyState(token.documentID)
            guard !Task.isCancelled else {
                throw ScreenPinError(.cancelled, operation: "presentDocument")
            }
            let window = DocumentWindowFactory.makeWindow(
                image: image,
                crop: read.snapshot.crop,
                pinned: pinned,
                selection: selection
            )
            bindCommands(to: window, token: token)
            window.commands?.viewState = EditorViewState(
                images: images,
                preview: preview,
                snapshot: read.snapshot
            )
            window.commands?.display(read.snapshot, history: history)
            register(window, token: token)
            return window
        } catch {
            await images.releaseAll(owner: owner)
            await documents.closeView(token)
            throw error
        }
    }

    private func register(_ window: EditorWindow, token: ViewToken) {
        window.delegate = self
        window.initialFirstResponder = window.editorContent?.canvas
        window.makeFirstResponder(window.editorContent?.canvas)
        windows[ObjectIdentifier(window)] = OpenWindow(window: window, token: token)
        registry.register(window, owner: .document(token.documentID))
        if let pin = window as? PinWindow {
            pin.onChange = { [weak self] in self?.pinsChanged?() }
            pinsChanged?()
        }
    }

    private func bindCommands(to window: EditorWindow, token: ViewToken) {
        let controller = EditorController(
            window: window,
            token: token,
            documents: documents,
            output: output
        )
        let draft = preferences()
        window.pinShortcut = draft.capture.pinHotkey
        window.editorContent?.canvas.router.configure(draft.annotation)
        controller.startScroll = startScroll
        window.editorContent?.toolbar.setScrollAvailable(startScroll != nil)
        controller.ocr = OCRCoordinator(documents: documents, images: images)
        controller.ocr?.textOverlays = textOverlays
        window.commands = controller
        window.editorContent?.canvas.router.commit = { [weak controller] mutation in
            controller?.enqueue(.edit(mutation))
        }
        let menu = controller.makeContextMenu()
        if let pin = window as? PinWindow {
            pin.configurePin(menu: menu)
        } else {
            controller.transfer = { [weak self, weak window] () async throws(ScreenPinError) in
                guard let self, let window else {
                    throw ScreenPinError(.cancelled, operation: "pin")
                }
                _ = try await self.transferToPin(window)
            }
        }
        window.editorContent?.menu = menu
        window.editorContent?.canvas.menu = menu
        window.editorContent?.toolbar.invoke = { [weak controller] action in
            controller?.perform(action)
        }
    }

    func transferToPin(_ window: EditorWindow) async throws(ScreenPinError) -> PinWindow {
        let key = ObjectIdentifier(window)
        guard let record = windows[key], !(window is PinWindow) else {
            throw ScreenPinError(.invalidInput, operation: "pinWindow")
        }
        let newToken = try await documents.openView(of: record.token.documentID)
        let prepared = try await prepare(DocumentHandle(initialView: newToken), pinned: true)
        guard let pin = prepared as? PinWindow, windows[key]?.token == record.token,
            !Task.isCancelled
        else {
            await close(prepared)
            throw ScreenPinError(.cancelled, operation: "pinWindow")
        }
        let frame = window.editorContent?.inline?.pinFrame(in: window) ?? window.frame
        pin.placeImage(at: frame, zoom: window.editorContent?.canvas.zoom)
        if let source = window.editorContent, source.canvas.floating != nil,
            let target = pin.editorContent
        {
            let clip = target.scroll.contentView
            let rect = CGRect(
                origin: source.scroll.contentView.bounds.origin,
                size: clip.bounds.size
            )
            clip.scroll(to: clip.constrainBoundsRect(rect).origin)
            target.scroll.reflectScrolledClipView(clip)
        }
        pin.makeKeyAndOrderFront(nil)
        pin.displayIfNeeded()
        guard windows[key]?.token == record.token, !Task.isCancelled, pin.isVisible else {
            if windows[key]?.token == record.token { window.makeKeyAndOrderFront(nil) }
            await close(pin)
            throw ScreenPinError(.cancelled, operation: "showPin")
        }
        await close(window)
        return pin
    }

    /// Closes this coordinator's window and awaits release of its document and pixel ownership.
    func close(_ window: NSWindow) async {
        guard let record = windows[ObjectIdentifier(window)] else { return }
        record.window.close()
        await closing[record.token.id]?.value
    }

    func closeAll() async {
        for record in Array(windows.values) { record.window.close() }
        for cleanup in Array(closing.values) { await cleanup.value }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
            let record = windows.removeValue(forKey: ObjectIdentifier(window))
        else { return }
        if let pin = window as? PinWindow {
            pin.onChange = nil
            pinsChanged?()
        }
        registry.remove(window)
        window.delegate = nil
        window.initialFirstResponder = nil
        window.makeFirstResponder(nil)
        window.discardCursorRects()
        record.window.editorContent?.toolbar.removeAllToolTips()
        record.window.didClose?()
        record.window.didClose = nil
        record.window.commands?.invalidate()
        record.window.commands = nil
        window.contentView = nil
        let token = record.token
        let cleanup = Task { @MainActor [documents, images, weak self] in
            await images.releaseAll(owner: .view(token.id))
            await documents.closeView(token)
            self?.closing.removeValue(forKey: token.id)
        }
        closing[token.id] = cleanup
    }
}
