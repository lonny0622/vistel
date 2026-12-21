import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging

@MainActor final class WindowCoordinator: NSObject, NSWindowDelegate {
    private struct OpenWindow {
        let window: EditorWindow
        let token: ViewToken
    }

    private let documents: DocumentStore
    private let images: ImagePipeline
    private let registry: WindowRegistry
    private let output: ExportService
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

    var hasSavePanel: Bool { windows.values.contains { $0.window.commands?.savePanel != nil } }

    /// Takes ownership of the initial view once the window is installed, or closes it on failure.
    func prepare(_ document: DocumentHandle) async throws(ScreenPinError) -> NSWindow {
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
            guard !Task.isCancelled else {
                throw ScreenPinError(.cancelled, operation: "presentDocument")
            }
            let window = DocumentWindowFactory.makeWindow(image: image, crop: read.snapshot.crop)
            bindCommands(to: window, token: token)
            window.commands?.viewState = EditorViewState(
                images: images,
                preview: preview,
                snapshot: read.snapshot
            )
            let history = try await documents.historyState(token.documentID)
            window.commands?.display(read.snapshot, history: history)
            window.delegate = self
            windows[ObjectIdentifier(window)] = OpenWindow(window: window, token: token)
            registry.register(window, owner: .document(token.documentID))
            return window
        } catch {
            await images.releaseAll(owner: owner)
            await documents.closeView(token)
            throw error
        }
    }

    private func bindCommands(to window: EditorWindow, token: ViewToken) {
        let controller = EditorController(
            window: window,
            token: token,
            documents: documents,
            output: output
        )
        window.commands = controller
        window.editorContent?.canvas.router.commit = { [weak controller] mutation in
            controller?.enqueue(.edit(mutation))
        }
        let menu = controller.makeContextMenu()
        window.editorContent?.menu = menu
        window.editorContent?.canvas.menu = menu
        window.editorContent?.toolbar.invoke = { [weak controller] action in
            controller?.perform(action)
        }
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
        registry.remove(window)
        window.delegate = nil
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
