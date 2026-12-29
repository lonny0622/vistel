import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging

/// Keeps the old background until its same-revision replacement is ready.
@MainActor final class EditorViewState {
    private let images: ImagePipeline
    private var preview: RasterLease
    private var masks: [Annotation]
    private var crop: PixelRect

    init(images: ImagePipeline, preview: RasterLease, snapshot: DocumentSnapshot) {
        self.images = images
        self.preview = preview
        masks = snapshot.annotations.filter { $0.kind.isMosaic }
        crop = snapshot.crop
    }

    func refresh(
        _ snapshot: DocumentSnapshot,
        documents: DocumentStore,
        canvas: CanvasView,
        token: ViewToken
    ) async throws(ScreenPinError) {
        let next = snapshot.annotations.filter { $0.kind.isMosaic }
        guard masks != next || crop != snapshot.crop || canvas.preview.image == nil else { return }
        let owner = LeaseOwner.view(token.id)
        let read = try await documents.checkout(snapshot.id, owner: owner)
        var replacement: RasterLease?
        do throws(ScreenPinError) {
            let updated = try await images.canvasBackground(read, owner: owner)
            replacement = updated
            let image = try await images.presentationCGImage(updated)
            guard !Task.isCancelled, read.snapshot.contentRevision == snapshot.contentRevision,
                canvas.window != nil
            else { throw ScreenPinError(.cancelled, operation: "refreshPreview") }
            let previous = preview
            preview = updated
            masks = next
            crop = snapshot.crop
            canvas.replaceBackground(image, crop: crop)
            canvas.window?.contentView?.needsLayout = true
            await images.release(previous.leaseID)
            await images.release(read.source.leaseID)
        } catch {
            if let replacement { await images.release(replacement.leaseID) }
            await images.release(read.source.leaseID)
            throw error
        }
    }
}
