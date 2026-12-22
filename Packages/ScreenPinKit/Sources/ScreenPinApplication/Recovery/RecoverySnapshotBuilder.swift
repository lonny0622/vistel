import ScreenPinCore

/// The caller supplies live pin windows only. Every checkout and encoded lease is scoped to one pin.
public struct RecoverySnapshotBuilder: Sendable {
    private let documents: DocumentStore
    private let images: any RasterPort & ImageCodecPort
    private let store: any PersistencePort

    public init(
        documents: DocumentStore,
        images: any RasterPort & ImageCodecPort,
        store: any PersistencePort
    ) {
        self.documents = documents
        self.images = images
        self.store = store
    }

    public func snapshot(_ state: PinState, generation: UInt64) async throws(ScreenPinError)
        -> PersistedPinV1
    {
        let owner = LeaseOwner.operation(OperationID())
        let read = try await documents.checkout(state.documentID, owner: owner)
        let encoded: EncodedImageLease
        do throws(ScreenPinError) {
            encoded = try await images.encode(read.source, format: .png, owner: owner)
        } catch {
            await images.release(read.source.leaseID)
            throw error
        }
        await images.release(read.source.leaseID)
        let blob: BlobRef
        do throws(ScreenPinError) {
            blob = try await store.writeBlob(encoded, generation: generation)
        } catch {
            await images.release(encoded.leaseID)
            throw error
        }
        await images.release(encoded.leaseID)
        let document = try PersistedDocumentV1(snapshot: read.snapshot, blob: blob)
        return try PersistedPinV1(state: state, document: document)
    }
}
