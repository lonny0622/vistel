import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging

@MainActor final class WindowCoordinator: NSObject, NSWindowDelegate {
    private struct OpenWindow {
        let window: NSWindow
        let token: ViewToken
    }

    private let documents: DocumentStore
    private let images: ImagePipeline
    private var presenting: Set<ViewTokenID> = []
    private var windows: [ObjectIdentifier: OpenWindow] = [:]
    private var closing: [ViewTokenID: Task<Void, Never>] = [:]

    init(documents: DocumentStore, images: ImagePipeline) {
        self.documents = documents
        self.images = images
    }

    /// Takes ownership of the initial view once the window is installed, or closes it on failure.
    func show(_ document: DocumentHandle) async throws(ScreenPinError) -> NSWindow {
        let token = document.initialView
        guard !windows.values.contains(where: { $0.token == token }), closing[token.id] == nil,
            presenting.insert(token.id).inserted
        else { throw ScreenPinError(.busy, operation: "presentDocument") }
        defer { presenting.remove(token.id) }

        let owner = LeaseOwner.view(token.id)
        do throws(ScreenPinError) {
            let read = try await documents.checkout(document.documentID, owner: owner)
            let image = try await images.presentationCGImage(read.source)
            guard !Task.isCancelled else {
                throw ScreenPinError(.cancelled, operation: "presentDocument")
            }
            let window = DocumentWindowFactory.makeWindow(snapshot: read.snapshot, image: image)
            window.delegate = self
            windows[ObjectIdentifier(window)] = OpenWindow(window: window, token: token)
            window.orderFront(nil)
            return window
        } catch {
            await images.releaseAll(owner: owner)
            await documents.closeView(token)
            throw error
        }
    }

    /// Closes this coordinator's window and awaits release of its document and pixel ownership.
    func close(_ window: NSWindow) async {
        guard let record = windows[ObjectIdentifier(window)] else { return }
        record.window.close()
        await closing[record.token.id]?.value
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
            let record = windows.removeValue(forKey: ObjectIdentifier(window))
        else { return }
        window.delegate = nil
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
