import Foundation
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging

/// One owner per application data root. No suspension during a settings transaction.
public actor PinRecoveryStore: PersistencePort {
    let paths: ApplicationDataPaths
    var settingsStore: JSONSettingsStore { JSONSettingsStore(paths: paths, writer: writer) }

    let images: ImagePipeline
    var writer = AtomicFileWriter()
    var staged: [OperationID: Set<String>] = [:]
    var latest: OperationID?
    public internal(set) var rejectedPins = 0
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

extension PinRecoveryStore {
    var current: URL { paths.recovery.appending(path: "manifest.json") }
    var previous: URL { paths.recovery.appending(path: "manifest.previous.json") }
    typealias State = RecoveryManifestCodec.State

    func manifests() throws(ScreenPinError) -> (State, State) {
        guard try paths.prepare(paths.recovery, create: false) else { return (.missing, .missing) }
        return try (RecoveryManifestCodec.read(current), RecoveryManifestCodec.read(previous))
    }

    public func loadRecovery() throws(ScreenPinError) -> RecoveryLoad {
        rejectedPins = 0
        guard case .ready(let settings) = try loadSettings(), settings.restorePinsOnLaunch else {
            return .disabled
        }
        do throws(ScreenPinError) {
            let (first, backup) = try manifests()
            guard let record = first.record ?? backup.record else {
                if case .missing = first, case .missing = backup { return .empty }
                return .protected(ScreenPinError(.corruptData, operation: "recoveryManifests"))
            }
            rejectedPins = record.rejected
            return .loaded(record.manifest, source: first.record == nil ? .previous : .current)
        } catch { return .protected(error) }
    }

    public func beginRecovery(_ operation: OperationID, generation: UInt64) throws(ScreenPinError) {
        try requireEnabled(generation)
        if case .protected(let error) = try loadRecovery() { throw error }
        latest = operation
        staged[operation] = []
    }

    public func cancelRecovery(_ operation: OperationID) {
        staged[operation] = nil
        if latest == operation { latest = nil }
    }

    public func saveRecovery(_ pins: [PersistedPinV1], generation: UInt64, operation: OperationID)
        throws(ScreenPinError)
    {
        defer { cancelRecovery(operation) }
        try requireEnabled(generation)
        guard latest == operation, staged[operation] != nil else {
            throw ScreenPinError(.staleRevision, operation: "recoverySnapshot")
        }
        let (first, backup) = try manifests()
        let old = first.record
        let prior = backup.record
        if old == nil && prior == nil {
            guard case .missing = first, case .missing = backup else {
                throw ScreenPinError(.corruptData, operation: "noValidManifest")
            }
        }
        let last = max(old?.manifest.generation ?? 0, prior?.manifest.generation ?? 0)
        guard last < UInt64.max else {
            throw ScreenPinError(.resourceLimit, operation: "manifestGeneration")
        }
        let manifest = RecoveryManifestV1(
            generation: last + 1,
            writtenAt: ISO8601DateFormatter().string(from: Date()),
            pins: pins
        )
        let data = try RecoveryManifestCodec.encode(manifest)
        try verifyBlobs(pins)
        _ = try paths.prepare(paths.recovery, create: true)
        let rotate = try canRotate(old)
        try writer.replace(data, at: current) { () throws(ScreenPinError) in
            if rotate, let old { try writer.replace(old.data, at: previous) }
            try requireEnabled(generation)
        }
        let retained = rotate ? old : prior
        if retained?.rejected == 0 || (retained == nil && first.record == nil && prior == nil) {
            try collect(keeping: pins + (retained?.manifest.pins ?? []))
        }
    }

    private func verifyBlobs(_ pins: [PersistedPinV1]) throws(ScreenPinError) {
        let blobs = BlobStore(paths: paths)
        for pin in pins { try blobs.verify(pin.document.blob) }
    }

    private func canRotate(_ record: RecoveryManifestCodec.Record?) throws(ScreenPinError) -> Bool {
        guard let record, record.rejected == 0 else { return false }
        do throws(ScreenPinError) { try verifyBlobs(record.manifest.pins) } catch {
            if error.code == .notFound || error.code == .corruptData { return false }
            throw error
        }
        return true
    }

    func collect(keeping pins: [PersistedPinV1]) throws(ScreenPinError) {
        var keep = Set(pins.map { $0.document.blob.name }).union(reading.keys)
        for names in staged.values { keep.formUnion(names) }
        let directory = BlobStore(paths: paths).directory
        guard try ApplicationDataPaths.check(directory, directory: true) else { return }
        do {
            for url in try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            ) {
                let name = url.lastPathComponent
                guard name.hasSuffix(".png"), name.utf8.count == 68,
                    name.dropLast(4).utf8.allSatisfy({
                        (48...57).contains($0) || (97...102).contains($0)
                    }), !keep.contains(name), try ApplicationDataPaths.check(url, directory: false)
                else { continue }
                try FileManager.default.removeItem(at: url)
            }
        } catch { throw ScreenPinError(.ioFailed, operation: "collectBlobs") }
    }
}

extension PinRecoveryStore {
    private struct RecoveryDeletionAuthorization {
        let actionID: ActionID
        let settingsGeneration: UInt64
    }

    public func setRestoreEnabled(_ enabled: Bool, actionID: ActionID, expectedGeneration: UInt64)
        throws(ScreenPinError) -> SettingsV1
    {
        let current = try editableSettings()
        guard expectedGeneration == current.generation else {
            throw ScreenPinError(.staleRevision, operation: "toggleRecovery")
        }
        guard current.restorePinsOnLaunch != enabled else { return current }
        var next = current.draft
        next.pin.restorePinsOnLaunch = enabled
        next.pin.recoveryCleanup =
            enabled
            ? .preserve : .requested(actionID: actionID, settingsGeneration: current.generation)
        let updated = try advance(next, from: expectedGeneration)
        latest = nil
        staged.removeAll()
        guard !enabled else { return updated }
        return try retryCleanup() ?? updated
    }

    public func retryCleanup() throws(ScreenPinError) -> SettingsV1? {
        guard case .ready(let settings) = try loadSettings(), !settings.restorePinsOnLaunch,
            case .requested(let action, let generation) = settings.recoveryCleanup,
            generation == settings.generation
        else { return nil }
        let authorization = RecoveryDeletionAuthorization(
            actionID: action,
            settingsGeneration: generation
        )
        return try clearRecovery(authorization)
    }

    private func clearRecovery(_ authorization: RecoveryDeletionAuthorization)
        throws(ScreenPinError) -> SettingsV1
    {
        guard case .ready(let settings) = try loadSettings(), !settings.restorePinsOnLaunch,
            settings.generation == authorization.settingsGeneration,
            settings.recoveryCleanup
                == .requested(
                    actionID: authorization.actionID,
                    settingsGeneration: authorization.settingsGeneration
                )
        else { throw ScreenPinError(.staleRevision, operation: "clearRecovery") }
        guard reading.isEmpty, staged.isEmpty else {
            throw ScreenPinError(.busy, operation: "clearRecovery", retryable: true)
        }
        if try paths.prepare(paths.recovery, create: false) {
            _ = try manifests()
            for url in [previous, current]
            where try ApplicationDataPaths.check(url, directory: false) {
                do { try FileManager.default.removeItem(at: url) } catch {
                    throw ScreenPinError(.ioFailed, operation: "removeManifest", retryable: true)
                }
            }
            try collect(keeping: [])
        }
        var cleared = settings.draft
        cleared.pin.recoveryCleanup = .preserve
        return try advance(cleared, from: settings.generation)
    }
}
