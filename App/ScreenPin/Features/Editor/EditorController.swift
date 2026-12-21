import AppKit
import ScreenPinApplication
import ScreenPinCore
import UniformTypeIdentifiers

@MainActor final class EditorController: NSObject {
    private weak var window: EditorWindow?
    private let token: ViewToken
    private let documents: DocumentStore
    private let output: ExportService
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
        add("复制图片", action: #selector(copyImage(_:)), to: menu)
        add("复制并关闭", action: #selector(copyImageAndClose(_:)), to: menu)
        menu.addItem(.separator())
        add("保存 PNG…", action: #selector(savePNG(_:)), to: menu)
        add("保存 JPEG…", action: #selector(saveJPEG(_:)), to: menu)
        return menu
    }

    func perform(_ command: ToolbarAction) {
        guard let window, window.attachedSheet == nil, let canvas = window.editorContent?.canvas
        else { return }
        dispatch(command, in: window, canvas: canvas)
    }

    private func dispatch(_ command: ToolbarAction, in window: EditorWindow, canvas: CanvasView) {
        switch command {
        case .select, .pan: canvas.router.select(command == .pan ? .pan : .select)
        case .fit: canvas.setZoom(nil)
        case .actualSize: canvas.setZoom(1)
        case .copyImage: copyImage(nil)
        case .savePNG: savePNG(nil)
        case .saveJPEG: saveJPEG(nil)
        case .close: window.performClose(nil)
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
        action?.cancel()
        savePanel?.cancel(nil)
        window = nil
    }

    @objc func copyImage(_ sender: Any?) {
        begin { (request: ImageExportRequest) async throws(ScreenPinError) in
            _ = try await self.output.copyImage(request)
            self.window?.subtitle = "已复制图片"
        }
    }

    @objc private func copyImageAndClose(_ sender: Any?) {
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
        guard window != nil, action == nil else { return }
        action = Task { @MainActor in
            defer { action = nil }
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
        case .resourceLimit: message = "图像超出当前可用的处理内存。"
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
