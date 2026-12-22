import ScreenPinCore

/// Settings writes are conditional on the version that the caller actually read.
public protocol PersistencePort: Sendable {
    func loadSettings() async throws(ScreenPinError) -> SettingsLoad
    func saveSettings(_ settings: SettingsV1) async throws(ScreenPinError) -> SettingsV1
}
