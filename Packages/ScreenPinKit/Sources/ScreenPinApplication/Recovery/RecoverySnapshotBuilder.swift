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

    public func snapshot(
        _ state: PinState,
        generation: UInt64,
        operation: OperationID = OperationID()
    ) async throws(ScreenPinError) -> PersistedPinV1 {
        let owner = LeaseOwner.operation(operation)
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

extension RecoverySnapshotBuilder {
    public static func validate(_ document: PersistedDocumentV1) throws(ScreenPinError) {
        guard document.contentRevision > 0, document.contentRevision < UInt64.max,
            document.annotations.count <= Limits.maxAnnotations,
            Set(document.annotations.map(\.id)).count == document.annotations.count
        else { throw ScreenPinError(.corruptData, operation: "persistedDocument") }
        try DocumentValidator.validateCrop(document.crop, in: document.blob.size)
        for annotation in document.annotations {
            try DocumentValidator.validate(annotation, in: document.blob.size)
        }
    }

    public func save(_ pins: [PinState], generation: UInt64) async throws(ScreenPinError) {
        let operation = OperationID()
        try await store.beginRecovery(operation, generation: generation)
        do throws(ScreenPinError) {
            var snapshot: [PersistedPinV1] = []
            for pin in pins {
                snapshot.append(
                    try await self.snapshot(pin, generation: generation, operation: operation)
                )
            }
            try await store.saveRecovery(snapshot, generation: generation, operation: operation)
        } catch {
            await store.cancelRecovery(operation)
            throw error
        }
    }
}
