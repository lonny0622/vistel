import AppKit
import ScreenPinApplication
import ScreenPinCore
import UniformTypeIdentifiers

@MainActor final class EditorController: NSObject {
    private weak var window: EditorWindow?
    private let token: ViewToken
    private let documents: DocumentStore
    private let output: ExportService
    enum Change {
        case edit(EditMutation)
        case undo, redo
    }
    var startScroll: (() -> Void)?
    var transfer: (() async throws(ScreenPinError) -> Void)?
    private(set) var transferring = false
    var ocr: OCRCoordinator?
    var viewState: EditorViewState?
    private var revision: UInt64 = 0
    private(set) var pending: Task<Void, Never>?
    private var action: Task<Void, Never>?
    private(set) var savePanel: NSSavePanel?

    init(window: EditorWindow, token: ViewToken, documents: DocumentStore, output: ExportService) {
        self.window = window
        self.token = token
        self.documents = documents
        self.output = output
    }

    func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        addImageActions(to: menu, closeTitle: "复制并关闭")
        menu.addItem(.separator())
        add("保存 PNG…", action: #selector(savePNG(_:)), to: menu)
        add("保存 JPEG…", action: #selector(saveJPEG(_:)), to: menu)
        return menu
    }

    func addImageActions(to menu: NSMenu, closeTitle: String) {
        add("复制图片", action: #selector(copyImage(_:)), to: menu)
        add(closeTitle, action: #selector(copyImageAndClose(_:)), to: menu)
    }

    func perform(_ command: ToolbarAction) {
        guard !transferring, let window, window.attachedSheet == nil,
            let canvas = window.editorContent?.canvas
        else { return }
        guard window.editorContent?.toolbar.isEnabled(command) == true,
            canvas.textInput?.finish() != false
        else { return }
        if command == .ocr {
            ocr?.toggle(token.documentID, on: canvas, after: pending)
            return
        }
        if command.mode != nil || (command == .pin && !(window is PinWindow)) { ocr?.stop() }
        if command == .crop {
            if canvas.router.mode == .crop {
                canvas.router.confirmCrop()
            } else {
                canvas.router.beginCrop(canvas.transform.crop)
            }
            window.makeFirstResponder(canvas)
            return
        }
        if let mode = command.mode {
            canvas.router.select(
                window.editorContent?.inline != nil && canvas.router.mode == mode ? .select : mode
            )
            return
        }
        if command == .undo || command == .redo {
            enqueue(command == .undo ? .undo : .redo)
            return
        }
        dispatch(command, in: window, canvas: canvas)
    }

    private func dispatch(_ command: ToolbarAction, in window: EditorWindow, canvas: CanvasView) {
        switch command {
        case .scrollCapture:
            ocr?.stop()
            startScroll?()
        case .zoomIn: canvas.zoomBy(1.25)
        case .zoomOut: canvas.zoomBy(0.8)
        case .fit: canvas.setZoom(nil)
        case .actualSize: canvas.setZoom(1)
        default: dispatchOutput(command, in: window)
        }
    }

    private func dispatchOutput(_ command: ToolbarAction, in window: EditorWindow) {
        switch command {
        case .pin: if let pin = window as? PinWindow { pin.toggleTop() } else { transferToPin() }
        case .copyImage: copyImage(nil)
        case .savePNG: savePNG(nil)
        case .saveJPEG: saveJPEG(nil)
        case .close: window.closeEditor()
        default: return
        }
    }

    private func transferToPin() {
        guard action == nil, let transfer else { return }
        transferring = true
        action = Task { @MainActor in
            defer {
                transferring = false
                action = nil
            }
            await pending?.value
            guard !Task.isCancelled, window != nil else { return }
            do { try await transfer() } catch { window?.subtitle = "无法转为贴图，原图仍可编辑。" }
        }
    }

    func display(_ snapshot: DocumentSnapshot, history: (canUndo: Bool, canRedo: Bool)) {
        if revision != snapshot.contentRevision, window?.editorContent?.canvas.router.mode == .crop
        {
            window?.editorContent?.canvas.router.select(.select)
        }
        if revision != snapshot.contentRevision { (window as? PinWindow)?.onChange?() }
        revision = snapshot.contentRevision
        let content = window?.editorContent
        content?.canvas.router.load(snapshot.annotations)
        content?.toolbar.updateHistory(canUndo: history.canUndo, canRedo: history.canRedo)
    }

    func enqueue(_ change: Change) {
        guard !transferring else { return }
        ocr?.stop()
        let previous = pending
        pending = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, window != nil, !Task.isCancelled else { return }
            do throws(ScreenPinError) {
                let snapshot = try await apply(change)
                let history = try await documents.historyState(token.documentID)
                display(snapshot, history: history)
                window?.subtitle = ""
                if let canvas = window?.editorContent?.canvas {
                    do {
                        try await viewState?.refresh(
                            snapshot,
                            documents: documents,
                            canvas: canvas,
                            token: token
                        )
                    } catch {
                        canvas.preview.image = nil
                        window?.subtitle = "无法更新底图，请撤销或重试。"
                    }
                }
            } catch { window?.subtitle = "编辑未完成，请检查当前图像后重试。" }
        }
    }

    private func apply(_ change: Change) async throws(ScreenPinError) -> DocumentSnapshot {
        let id = token.documentID
        switch change {
        case .edit(let mutation):
            let transaction = EditTransaction(
                actionID: ActionID(),
                expectedRevision: revision,
                mutations: [mutation]
            )
            return try await documents.apply(transaction, to: id)
        case .undo:
            return try await documents.undo(id, actionID: ActionID(), expectedRevision: revision)
        case .redo:
            return try await documents.redo(id, actionID: ActionID(), expectedRevision: revision)
        }
    }

    func copyAndClose(_ request: ImageExportRequest) async throws(ScreenPinError) -> ExportReceipt {
        guard request.documentID == token.documentID else {
            throw ScreenPinError(.invalidInput, operation: "copyAndCloseDocument")
        }
        let receipt = try await output.copyImage(request)
        guard let window, window.commands === self else { return receipt }
        let canClose = await documents.closeView(token, ifRevision: receipt.revision)
        guard window.commands === self else { return receipt }
        if canClose { window.close() } else { window.subtitle = "已复制较早版本，当前图像保持打开。" }
        return receipt
    }

    func invalidate() {
        ocr?.stop()
        pending?.cancel()
        action?.cancel()
        savePanel?.cancel(nil)
        window = nil
    }

    @objc func copyImage(_ sender: Any?) {
        begin { (request: ImageExportRequest) async throws(ScreenPinError) in
            _ = try await self.output.copyImage(request)
            self.window?.subtitle = "已复制"
        }
    }

    @objc func copyImageAndClose(_ sender: Any?) {
        begin { (request: ImageExportRequest) async throws(ScreenPinError) in
            _ = try await self.copyAndClose(request)
        }
    }

    @objc func savePNG(_ sender: Any?) { save(format: .png, type: .png) }

    @objc private func saveJPEG(_ sender: Any?) { save(format: .jpeg(quality: 0.9), type: .jpeg) }

    private func save(format: ImageFormat, type: UTType) {
        begin(format: format) { (request: ImageExportRequest) async throws(ScreenPinError) in
            guard let url = await self.chooseDestination(type: type) else { return }
            _ = try await self.output.saveImage(request, to: url)
            self.window?.subtitle = "已保存图片"
        }
    }

    func chooseDestination(type: UTType, directory: URL? = nil) async -> URL? {
        guard let window, !Task.isCancelled else { return nil }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        if let directory { panel.directoryURL = directory }
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "屏笺"
        savePanel = panel
        defer { savePanel = nil }
        guard await panel.beginSheetModal(for: window) == .OK, !Task.isCancelled else { return nil }
        return panel.url
    }

    private func begin(
        format: ImageFormat = .png,
        operation: @escaping @MainActor (ImageExportRequest) async throws(ScreenPinError) -> Void
    ) {
        guard window?.editorContent?.canvas.textInput?.finish() != false, window != nil,
            action == nil
        else { return }
        action = Task { @MainActor in
            defer { action = nil }
            await pending?.value
            guard window != nil, !Task.isCancelled else { return }
            do throws(ScreenPinError) {
                let snapshot = try await documents.snapshot(token.documentID)
                let request = ImageExportRequest(
                    actionID: ActionID(),
                    documentID: token.documentID,
                    expectedRevision: snapshot.contentRevision,
                    format: format
                )
                try await operation(request)
            } catch { report(error) }
        }
    }

    private func report(_ error: ScreenPinError) {
        let message: String
        switch error.code {
        case .clipboardFailed: message = "剪贴板写入失败，请重试。"
        case .ioFailed: message = "保存失败，请检查磁盘空间和目录权限。"
        case .resourceLimit: message = "图片太大，裁小一点再试"
        case .staleRevision: message = "图像已变更，请重新执行操作。"
        case .cancelled: return
        default: message = "未能输出图片。"
        }
        window?.subtitle = message
    }

    private func add(_ title: String, action: Selector, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }
}
