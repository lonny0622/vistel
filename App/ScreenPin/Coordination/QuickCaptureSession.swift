import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform

/// The full desktop lease stays with the session. Only a crop enters DocumentStore.
@MainActor final class QuickCaptureSession {
    private enum Action: Sendable {
        case change(CaptureRegion)
        case scroll, close
    }
    private let root: CompositionRoot
    private let frozen: FrozenCapture
    private let desktop: QuickSelectionView.Desktop
    private var selection: SelectionOverlayWindow?
    private var short: EditorWindow?
    private var exitRequested = false
    private var long: EditorWindow?

    init(root: CompositionRoot, frame: FrozenCapture, desktop: QuickSelectionView.Desktop) {
        self.root = root
        frozen = frame
        self.desktop = desktop
    }

    func run() async throws(ScreenPinError) {
        var next = await choose()
        do throws(ScreenPinError) {
            while let region = next, !Task.isCancelled {
                try validate(region)
                let handle = try await cropped(region)
                let window = try await prepare(handle, region: region, isLong: false)
                short = window
                let result = await edit(window, region: region)
                await closeEditors()
                switch result {
                case .change(let value): next = value
                default: next = nil
                }
            }
        } catch {
            await closeEditors()
            throw error
        }
    }

    private func validate(_ region: CaptureRegion) throws(ScreenPinError) {
        guard region.space == frozen.space,
            try root.capture.captureSpace(for: region.space.displayID) == region.space
        else { throw ScreenPinError(.displayChanged, operation: "inlineCapture") }
    }

    private func choose() async -> CaptureRegion? {
        let input = QuickSelectionView(desktop: desktop)
        let window = SelectionOverlayWindow(space: frozen.space, content: input)
        selection = window
        root.registry.register(window, owner: .session(frozen.token.id))
        let events = AsyncStream<CaptureRegion>.makeStream()
        defer { events.continuation.finish() }
        input.accept = { events.continuation.yield($0) }
        input.cancel = { events.continuation.finish() }
        window.acceptsMouseMovedEvents = true
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(input)
        input.hover(window.mouseLocationOutsideOfEventStream)
        var iterator = events.stream.makeAsyncIterator()
        return await iterator.next()
    }

    private func cropped(_ region: CaptureRegion) async throws(ScreenPinError) -> DocumentHandle {
        let image = try await root.images.crop(
            frozen.image,
            to: region.pixels,
            owner: .operation(OperationID())
        )
        do throws(ScreenPinError) {
            let handle = try await root.documents.create(image: image, origin: .screenshot)
            await root.images.release(image.leaseID)
            return handle
        } catch {
            await root.images.release(image.leaseID)
            throw error
        }
    }

    private func prepare(_ handle: DocumentHandle, region: CaptureRegion, isLong: Bool)
        async throws(ScreenPinError) -> EditorWindow
    {
        let inline = InlineEditor(desktop: desktop, region: region, isLong: isLong)
        let reuse = selection.map { ($0, inline) }
        let prepared = try await root.windows.prepare(handle, selection: reuse)
        selection = nil
        guard let window = prepared as? EditorWindow, !Task.isCancelled else {
            await root.windows.close(prepared)
            throw ScreenPinError(.cancelled, operation: "quickEditor")
        }
        if reuse == nil { inline.install(in: window) }
        window.editorContent?.toolbar.setScrollAvailable(!isLong)
        return window
    }

    private func edit(_ window: EditorWindow, region: CaptureRegion) async -> Action {
        while !Task.isCancelled {
            let active = long ?? window
            let result = await interact(active, region: region)
            switch result {
            case .scroll:
                await scroll(window, region: region)
                if exitRequested { return .close }
            default: return result
            }
        }
        return .close
    }

    private func interact(_ window: EditorWindow, region: CaptureRegion) async -> Action {
        guard let inline = window.editorContent?.inline else { return .close }
        let actions = AsyncStream<Action>.makeStream()
        inline.onEscape = { [weak inline] in
            inline?.onEscape = nil
            actions.continuation.yield(.close)
        }
        inline.onExit = { [weak window, weak root] in
            guard let window else { return }
            root?.settings.requestExit(from: window) { [weak window] in
                if let inline = window?.editorContent?.inline {
                    inline.onEscape?()
                } else {
                    window?.close()
                }
            }
        }
        inline.background.accept = { area in
            if area != region { actions.continuation.yield(.change(area)) }
        }
        window.commands?.startScroll = { actions.continuation.yield(.scroll) }
        window.didClose = { actions.continuation.finish() }
        NSApplication.shared.activate()
        window.displayIfNeeded()
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()
        var iterator = actions.stream.makeAsyncIterator()
        defer { actions.continuation.finish() }
        let action = await iterator.next() ?? .close
        if case .change(let next) = action {
            let cover = QuickSelectionView(desktop: desktop, region: next)
            let overlay = SelectionOverlayWindow(space: frozen.space, content: cover)
            selection = overlay
            root.registry.register(overlay, owner: .session(frozen.token.id))
            overlay.orderFront(nil)
            overlay.displayIfNeeded()
        }
        return action
    }

    private func scroll(_ window: EditorWindow, region: CaptureRegion) async {
        await window.commands?.pending?.value
        guard !Task.isCancelled, let canvas = window.editorContent?.canvas else { return }
        guard canvas.transform.crop.width == region.pixels.width,
            canvas.transform.crop.height == region.pixels.height
        else {
            window.subtitle = "先撤销裁剪，再截长图"
            return
        }
        do throws(ScreenPinError) {
            try validate(region)
            let reference = try await root.images.presentationCGImage(frozen.image)
            guard
                let picture = reference.cropping(
                    to: CGRect(
                        x: region.pixels.x,
                        y: region.pixels.y,
                        width: region.pixels.width,
                        height: region.pixels.height
                    )
                )
            else { throw ScreenPinError(.invalidInput, operation: "scrollPreview") }
            let token = try SessionToken(id: SessionID(), generation: frozen.token.generation)
            let request = ScrollRequest(token: token, region: region, mode: .automatic)
            let controller = try root.inlineScroll(request)
            controller.prepareTarget(in: desktop.windows)
            controller.onEscape = { [weak self] in self?.exitRequested = true }
            window.orderOut(nil)
            let handle = try await root.runInlineScroll(controller, reference: picture)
            try await carry(canvas.router.visibleObjects, to: handle)
            long = try await prepare(handle, region: region, isLong: true)
            long?.subtitle = controller.completionText
        } catch {
            if error.code == .cancelled { return }
            window.subtitle =
                error.operation == "scrollControlsSpace" ? "缩小选区，给控制条留点空间" : "长截图未完成，已保留原图"
        }
    }

    private func carry(_ annotations: [Annotation], to handle: DocumentHandle)
        async throws(ScreenPinError)
    {
        guard !annotations.isEmpty else { return }
        do throws(ScreenPinError) {
            let snapshot = try await root.documents.snapshot(handle.documentID)
            let edit = EditTransaction(
                actionID: ActionID(),
                expectedRevision: snapshot.contentRevision,
                mutations: annotations.map(EditMutation.add)
            )
            _ = try await root.documents.apply(edit, to: handle.documentID)
            await root.documents.finishAction(edit.actionID, on: handle.documentID)
        } catch {
            await root.documents.closeView(handle.initialView)
            throw error
        }
    }

    private func closeEditors() async {
        // A detached document belongs solely to the window coordinator.
        if let long, long.editorContent?.inline != nil { await root.windows.close(long) }
        if let short, short.editorContent?.inline != nil { await root.windows.close(short) }
        long = nil
        short = nil
    }
}
