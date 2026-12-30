import Foundation
import ScreenPinCore

public actor ExportService {
    private enum Target: Equatable {
        case clipboard
        case file(URL)
    }

    private struct Intent: Equatable {
        let request: ImageExportRequest
        let target: Target
    }

    private enum State {
        case running(Task<Result<ExportReceipt, ScreenPinError>, Never>)
        case finished(Result<ExportReceipt, ScreenPinError>)
    }

    private struct Action {
        let intent: Intent
        var state: State
    }

    private let documents: DocumentStore
    private let images: any RasterPort & DocumentRenderPort & ImageCodecPort
    private let clipboard: any ClipboardOutputPort
    private let files: any FileImageOutputPort
    private var actions: [ActionID: Action] = [:]
    private var stopped = false

    public init(
        documents: DocumentStore,
        images: any RasterPort & DocumentRenderPort & ImageCodecPort,
        clipboard: any ClipboardOutputPort,
        files: any FileImageOutputPort
    ) {
        self.documents = documents
        self.images = images
        self.clipboard = clipboard
        self.files = files
    }

    public func copyImage(_ request: ImageExportRequest) async throws(ScreenPinError)
        -> ExportReceipt
    {
        guard request.format == .png else {
            throw ScreenPinError(.invalidInput, operation: "copyImageFormat")
        }
        return try await export(Intent(request: request, target: .clipboard))
    }

    public func saveImage(_ request: ImageExportRequest, to url: URL) async throws(ScreenPinError)
        -> ExportReceipt
    { try await export(Intent(request: request, target: .file(url))) }

    /// A private UI action ends after all of its callers consume the result.
    /// Callers that can retry must keep their receipt until the last retry.
    public func finishAction(_ id: ActionID) {
        guard case .finished = actions[id]?.state else { return }
        actions[id] = nil
    }

    var actionCount: Int { actions.count }

    public func cancelAndWait() async {
        stopped = true
        let tasks = actions.values.compactMap { action in
            if case .running(let task) = action.state { return task }
            return nil
        }
        for task in tasks { task.cancel() }
        for task in tasks { _ = await task.value }
        actions.removeAll()
    }

    private func export(_ intent: Intent) async throws(ScreenPinError) -> ExportReceipt {
        guard !stopped, !Task.isCancelled else {
            throw ScreenPinError(.cancelled, operation: "exportImage")
        }
        let id = intent.request.actionID
        if let action = actions[id] {
            guard action.intent == intent else {
                throw ScreenPinError(.invalidInput, operation: "duplicateExportAction")
            }
            switch action.state {
            case .running(let task): return try await task.value.get()
            case .finished(let result): return try result.get()
            }
        }
        guard actions.count < Limits.maxPendingReceipts else {
            throw ScreenPinError(.resourceLimit, operation: "pendingExports", retryable: true)
        }
        let task = Task { await perform(intent) }
        actions[id] = Action(intent: intent, state: .running(task))
        let result = await task.value
        actions[id]?.state = .finished(result)
        return try result.get()
    }

    private func perform(_ intent: Intent) async -> Result<ExportReceipt, ScreenPinError> {
        let owner = LeaseOwner.operation(OperationID())
        let result: Result<ExportReceipt, ScreenPinError>
        do throws(ScreenPinError) {
            result = .success(try await renderAndWrite(intent, owner: owner))
        } catch { result = .failure(error) }
        await images.releaseAll(owner: owner)
        return result
    }

    private func renderAndWrite(_ intent: Intent, owner: LeaseOwner) async throws(ScreenPinError)
        -> ExportReceipt
    {
        let request = intent.request
        let read = try await documents.checkout(request.documentID, owner: owner)
        guard read.snapshot.contentRevision == request.expectedRevision else {
            throw ScreenPinError(.staleRevision, operation: "exportImage", retryable: true)
        }
        let raster = try await images.render(read, purpose: .export, owner: owner)
        await images.release(read.source.leaseID)
        let encoded = try await images.encode(raster, format: request.format, owner: owner)
        await images.release(raster.leaseID)
        guard !Task.isCancelled else { throw ScreenPinError(.cancelled, operation: "exportImage") }
        let destination: ExportDestination
        switch intent.target {
        case .clipboard:
            destination = .clipboard(changeCount: try await clipboard.writePNG(encoded))
        case .file(let url):
            try await files.writeImage(encoded, to: url)
            destination = .file(url)
        }
        return ExportReceipt(
            actionID: request.actionID,
            documentID: request.documentID,
            revision: request.expectedRevision,
            destination: destination
        )
    }
}
