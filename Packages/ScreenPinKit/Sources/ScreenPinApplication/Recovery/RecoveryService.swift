import ScreenPinCore

/// Load one pin at a time so rejected images do not consume the other windows' budgets.
public struct RecoveryService: Sendable {
    private let documents: DocumentStore
    private let images: any RasterPort & ImageCodecPort
    private let store: any PersistencePort
    public let builder: RecoverySnapshotBuilder

    public init(
        documents: DocumentStore,
        images: any RasterPort & ImageCodecPort,
        store: any PersistencePort
    ) {
        self.documents = documents
        self.images = images
        self.store = store
        builder = RecoverySnapshotBuilder(documents: documents, images: images, store: store)
    }

    /// On success ownership of the initial view passes to the window coordinator.
    public func restore(_ pin: PersistedPinV1) async throws(ScreenPinError) -> DocumentHandle {
        let source = try await store.readBlob(pin.document.blob, owner: .operation(OperationID()))
        do throws(ScreenPinError) {
            let handle = try await documents.restore(pin.document, image: source)
            await images.release(source.leaseID)
            return handle
        } catch {
            await images.release(source.leaseID)
            throw error
        }
    }
}
