import ScreenPinCore

/// Settings writes are conditional on the version that the caller actually read.
public protocol PersistencePort: Sendable {
    func loadSettings() async throws(ScreenPinError) -> SettingsLoad
    func saveSettings(_ settings: SettingsV1) async throws(ScreenPinError) -> SettingsV1
    func writeBlob(_ image: EncodedImageLease, generation: UInt64) async throws(ScreenPinError)
        -> BlobRef
    func readBlob(_ ref: BlobRef, owner: LeaseOwner) async throws(ScreenPinError) -> RasterLease

    func loadRecovery() async throws(ScreenPinError) -> RecoveryLoad
    func beginRecovery(_ operation: OperationID, generation: UInt64) async throws(ScreenPinError)
    func saveRecovery(_ pins: [PersistedPinV1], generation: UInt64, operation: OperationID)
        async throws(ScreenPinError)
    func cancelRecovery(_ operation: OperationID) async

    func setRestoreEnabled(_ enabled: Bool, actionID: ActionID, expectedGeneration: UInt64)
        async throws(ScreenPinError) -> SettingsV1
    func retryCleanup() async throws(ScreenPinError) -> SettingsV1?
}
