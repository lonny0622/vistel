import Foundation
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging

/// One owner per application data root. No suspension during a settings transaction.
public actor PinRecoveryStore: PersistencePort {
    let paths: ApplicationDataPaths
    var settingsStore: JSONSettingsStore { JSONSettingsStore(paths: paths) }

    let images: ImagePipeline
    var reading: [String: Int] = [:]
    public init(root: URL, images: ImagePipeline = ImagePipeline()) {
        self.images = images
        paths = ApplicationDataPaths(root: root)
    }

    public func loadSettings() throws(ScreenPinError) -> SettingsLoad { try settingsStore.load() }

    public func saveSettings(_ settings: SettingsV1) throws(ScreenPinError) -> SettingsV1 {
        let previous = try editableSettings()
        guard previous.generation == settings.generation, previous.draft.pin == settings.draft.pin
        else { throw ScreenPinError(.staleRevision, operation: "saveSettings") }
        return try advance(settings.draft, from: previous.generation)
    }

    func editableSettings() throws(ScreenPinError) -> SettingsV1 {
        switch try loadSettings() {
        case .ready(let settings): return settings
        case .missing: return try SettingsV1(validating: SettingsDraft(), generation: 1)
        case .corrupt: throw ScreenPinError(.corruptData, operation: "settings")
        case .incompatible: throw ScreenPinError(.incompatibleSchema, operation: "settings")
        }
    }

    func advance(_ draft: SettingsDraft, from generation: UInt64) throws(ScreenPinError)
        -> SettingsV1
    {
        guard generation < UInt64.max else {
            throw ScreenPinError(.resourceLimit, operation: "generation")
        }
        var next = draft
        if case .requested(let action, _) = draft.pin.recoveryCleanup {
            next.pin.recoveryCleanup = .requested(
                actionID: action,
                settingsGeneration: generation + 1
            )
        }
        let settings = try SettingsV1(validating: next, generation: generation + 1)
        try settingsStore.save(settings)
        return settings
    }
}
