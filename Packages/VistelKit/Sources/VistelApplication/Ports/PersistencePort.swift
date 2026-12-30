import VistelCore

/// Settings writes are conditional on the version that the caller actually read.
public protocol PersistencePort: Sendable {
    func loadSettings() async throws(VistelError) -> SettingsLoad
    func saveSettings(_ settings: SettingsV1) async throws(VistelError) -> SettingsV1
    func writeBlob(_ image: EncodedImageLease, generation: UInt64) async throws(VistelError)
        -> BlobRef
    func readBlob(_ ref: BlobRef, owner: LeaseOwner) async throws(VistelError) -> RasterLease

    func loadRecovery() async throws(VistelError) -> RecoveryLoad
    func beginRecovery(_ operation: OperationID, generation: UInt64) async throws(VistelError)
    func saveRecovery(_ pins: [PersistedPinV1], generation: UInt64, operation: OperationID)
        async throws(VistelError)
    func cancelRecovery(_ operation: OperationID) async

    func setRestoreEnabled(_ enabled: Bool, actionID: ActionID, expectedGeneration: UInt64)
        async throws(VistelError) -> SettingsV1
    func retryCleanup() async throws(VistelError) -> SettingsV1?
}
