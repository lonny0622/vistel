import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform

@MainActor final class OCRCoordinator {
    private let queue: ImageAnalysisQueue
    private let documents: DocumentStore
    private let images: ImagePipeline
    private let adapter: LiveTextImageAdapter
    weak var textOverlays: LiveTextController.ReuseSlot?
    private(set) var status: OCRStatus = .idle
    private(set) var snapshot: OCRSnapshot?
    private(set) var result: LiveTextResult?
    private(set) weak var view: OCRViewState?
    var writeText: @MainActor (String) throws(ScreenPinError) -> Int = ClipboardWriter().writeText
    private(set) var presentation: Task<Void, Never>?
    private weak var activeCanvas: CanvasView?
    private var attempt: OperationID?
    private var lastGeneration: UInt64 = 0
    private var analysis: Task<Result<LiveTextResult, ScreenPinError>, Never>?

    init(documents: DocumentStore, images: ImagePipeline, queue: ImageAnalysisQueue = .shared) {
        self.documents = documents
        self.images = images
        self.queue = queue
        adapter = LiveTextImageAdapter(images: images)
    }

    func toggle(_ id: DocumentID, on canvas: CanvasView, after pending: Task<Void, Never>?) {
        if canvas.router.mode == .ocr {
            stop()
            return
        }
        stop()
        activeCanvas = canvas
        canvas.router.select(.ocr)
        canvas.window?.makeFirstResponder(canvas)
        canvas.window?.subtitle = "正在识别…"
        presentation = Task { @MainActor [weak self, weak canvas] in
            await pending?.value
            guard let self, let canvas, !Task.isCancelled, canvas.router.mode == .ocr else {
                return
            }
            do throws(ScreenPinError) {
                _ = try await present(id, on: canvas)
                guard !Task.isCancelled, let view else { return }
                canvas.window?.makeFirstResponder(view)
                canvas.window?.subtitle = selectionHint(view)
            } catch {
                guard !Task.isCancelled else { return }
                stop()
                canvas.window?.subtitle = message(error)
            }
        }
    }

    private func selectionHint(_ view: OCRViewState) -> String {
        if status == .noText { return "没找到文字" }
        if view.lines.contains(where: { $0.rect.height <= 20 }) { return "细字可能漏识，放大看看" }
        return "拖选文字，⌘C 复制"
    }

    private func message(_ error: ScreenPinError) -> String {
        switch error.code {
        case .busy: "正在识别另一张图，稍后重试"
        case .timeout: "文字识别超时，请重试。"
        case .resourceLimit: "图片太大，裁小一点再试"
        case .unsupported: "当前设备不支持文字识别。"
        case .staleRevision: "图像已更新，请重新识别。"
        case .cancelled: ""
        default: "没能识别，再试一次"
        }
    }

    func escape() {
        if let view, !view.selectedText.isEmpty {
            view.clearSelection()
            view.window?.subtitle = "已取消文字选择"
        } else {
            stop()
        }
    }

    func present(_ id: DocumentID, on canvas: CanvasView) async throws(ScreenPinError)
        -> OCRSessionKey
    {
        discardAnalysis()
        guard lastGeneration < UInt64.max else {
            throw ScreenPinError(.resourceLimit, operation: "ocrGeneration")
        }
        let token = OperationID()
        attempt = token
        status = .analyzing
        do throws(ScreenPinError) {
            let input = try await prepare(id, token: token)
            let key = try await enterOCR(input)
            let image = try await images.presentationCGImage(input.image)
            let current = try await documents.snapshot(id)
            try validate(input, current: current)
            guard let result, attempt == token, canvas.window != nil,
                canvas.transform.crop == input.sourceCrop
            else { throw ScreenPinError(.staleRevision, operation: "ocrCanvas") }
            let bound = OCRViewState(
                input: input,
                image: image,
                result: result,
                canvas: canvas,
                slot: textOverlays
            )
            view = bound
            bound.bind(self)
            return key
        } catch {
            if attempt == token {
                discardAnalysis()
                status = error.code == .cancelled ? .idle : .failed(error)
            }
            throw error
        }
    }

    private func prepare(_ id: DocumentID, token: OperationID) async throws(ScreenPinError)
        -> OCRSnapshot
    {
        let owner = LeaseOwner.operation(token)
        do throws(ScreenPinError) {
            let read = try await documents.checkout(id, owner: owner)
            let image = try await images.render(read, purpose: .ocr, owner: owner)
            await images.release(read.source.leaseID)
            guard !Task.isCancelled, attempt == token else {
                throw ScreenPinError(.cancelled, operation: "prepareOCR")
            }
            let key = OCRSessionKey(
                documentID: id,
                contentRevision: read.snapshot.contentRevision,
                generation: lastGeneration + 1
            )
            return OCRSnapshot(key: key, image: image, sourceCrop: read.snapshot.crop)
        } catch {
            await images.releaseAll(owner: owner)
            throw error
        }
    }

    func selectedText(for key: OCRSessionKey) throws(ScreenPinError) -> String {
        guard snapshot?.key == key, let view, view.key == key else {
            throw ScreenPinError(.staleRevision, operation: "ocrSelection")
        }
        return view.selectedText
    }

    func copySelectedText(for key: OCRSessionKey) throws(ScreenPinError) -> Bool {
        let value = try selectedText(for: key)
        guard !value.isEmpty else { return false }
        _ = try writeText(value)
        return true
    }

    func stop() {
        presentation?.cancel()
        presentation = nil
        discardAnalysis()
        if let canvas = activeCanvas, canvas.router.mode == .ocr {
            canvas.router.select(.select)
            canvas.window?.subtitle = ""
            canvas.window?.makeFirstResponder(canvas)
            canvas.window?.invalidateCursorRects(for: canvas)
        }
        activeCanvas = nil
    }

    private func discardAnalysis() {
        attempt = nil
        if let snapshot { exitOCR(snapshot.key) }
        status = .idle
    }

    /// Consumes the snapshot's lease, including on rejection. Worker owns an independent retain.
    func enterOCR(_ input: OCRSnapshot) async throws(ScreenPinError) -> OCRSessionKey {
        guard input.generation > lastGeneration, input.contentRevision > 0 else {
            if input.image.leaseID != snapshot?.image.leaseID {
                await images.release(input.image.leaseID)
            }
            throw ScreenPinError(.staleRevision, operation: "ocrGeneration")
        }
        if let snapshot { exitOCR(snapshot.key) }
        lastGeneration = input.generation
        snapshot = input
        status = .analyzing
        let outcome = await runAnalysis(input)
        guard snapshot?.key == input.key else {
            throw ScreenPinError(.cancelled, operation: "ocrSession")
        }
        analysis = nil
        do throws(ScreenPinError) {
            let value = try outcome.get()
            let current = try await documents.snapshot(input.documentID)
            try validate(input, current: current)
            result = value
            status = value.hasText ? .ready : .noText
            return input.key
        } catch {
            if snapshot?.key == input.key {
                snapshot = nil
                status = error.code == .cancelled ? .idle : .failed(error)
                await images.release(input.image.leaseID)
            }
            throw error
        }
    }

    private func runAnalysis(_ input: OCRSnapshot) async -> Result<LiveTextResult, ScreenPinError> {
        let inline = (activeCanvas?.window as? EditorWindow)?.editorContent?.inline != nil
        let task = Task {
            @MainActor [queue, adapter] () -> Result<LiveTextResult, ScreenPinError> in
            do throws(ScreenPinError) {
                return .success(
                    try await queue.analyze { () async throws(ScreenPinError) in
                        try await adapter.recognize(input, inlineSelection: inline)
                    }
                )
            } catch { return .failure(error) }
        }
        analysis = task
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func validate(_ input: OCRSnapshot, current: DocumentSnapshot) throws(ScreenPinError) {
        guard !Task.isCancelled, snapshot?.key == input.key else {
            throw ScreenPinError(.cancelled, operation: "ocrSession")
        }
        guard current.contentRevision == input.contentRevision, current.crop == input.sourceCrop
        else { throw ScreenPinError(.staleRevision, operation: "ocrDocument") }
    }

    func exitOCR(_ key: OCRSessionKey) {
        guard let snapshot, snapshot.key == key else { return }
        view?.clear()
        view = nil
        analysis?.cancel()
        analysis = nil
        result = nil
        self.snapshot = nil
        status = .idle
        Task { [images] in await images.release(snapshot.image.leaseID) }
    }
}
