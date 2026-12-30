import Foundation
import ScreenPinCore
import ScreenPinMacPlatform
import Testing

@Test func settingsRejectInvalidDraftsAndCleanup() throws {
    var draft = SettingsDraft()
    let defaults = try SettingsV1(validating: draft, generation: 1)
    #expect(!defaults.restorePinsOnLaunch && defaults.recoveryCleanup == .preserve)
    #expect(draft.capture.scrollPauseHotkey == Hotkey(keyCode: 35, modifiers: 6144))
    for mask: UInt32 in [0, 1, 1024, 65535, 6144] {
        draft.capture.pinHotkey = Hotkey(keyCode: 35, modifiers: mask)
        #expect(throws: ScreenPinError.self) { try SettingsV1(validating: draft, generation: 1) }
    }
    draft = SettingsDraft()
    draft.annotation.defaultStroke.width = .nan
    #expect(throws: ScreenPinError.self) { try SettingsV1(validating: draft, generation: 1) }
    draft = SettingsDraft()
    draft.pin.recoveryCleanup = .requested(actionID: ActionID(), settingsGeneration: 2)
    #expect(throws: ScreenPinError.self) { try SettingsV1(validating: draft, generation: 1) }
    draft.pin.restorePinsOnLaunch = true
    #expect(throws: ScreenPinError.self) { try SettingsV1(validating: draft, generation: 2) }
}

@Test func capturePreferencesUpgradeAndPersist() throws {
    let original = try SettingsV1(validating: SettingsDraft(), generation: 1)
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    var legacy = try #require(
        JSONSerialization.jsonObject(with: encoder.encode(original)) as? [String: Any]
    )
    legacy.removeValue(forKey: "confirmCaptureExit")
    legacy["captureHotkey"] = NSNull()
    let loaded = try decoder.decode(
        SettingsV1.self,
        from: JSONSerialization.data(withJSONObject: legacy)
    )
    var draft = loaded.draft
    #expect(draft.capture.captureHotkey == Hotkey(keyCode: 122, modifiers: 0))
    #expect(draft.capture.confirmCaptureExit)
    draft.capture.confirmCaptureExit = false
    draft.capture.captureHotkey = Hotkey(keyCode: 1, modifiers: 768)
    let custom = try SettingsV1(validating: draft, generation: 2)
    #expect(try decoder.decode(SettingsV1.self, from: encoder.encode(custom)) == custom)
    for key in [
        Hotkey(keyCode: 0, modifiers: 0), Hotkey(keyCode: 53, modifiers: 0),
        draft.capture.scrollPauseHotkey,
    ] {
        draft.capture.captureHotkey = key
        #expect(throws: ScreenPinError.self) { try SettingsV1(validating: draft, generation: 2) }
    }
}

@Test func settingsProtectMissingDamagedAndNewFiles() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record(error) } }
    let sentinel = root.appending(path: "Recovery/manifest.json")
    let settings = root.appending(path: "Settings/settings.json")
    let store = PinRecoveryStore(root: root)
    try FileManager.default.createDirectory(
        at: sentinel.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try Data([42]).write(to: sentinel)
    #expect(try await store.loadSettings() == .missing)
    #expect(!FileManager.default.fileExists(atPath: settings.path))
    let initial = try SettingsV1(validating: SettingsDraft(), generation: 1)
    let saved = try await store.saveSettings(initial)
    #expect(try await store.loadSettings() == .ready(saved))
    for data in [
        Data([0]), Data(#"{"schemaVersion":9}"#.utf8),
        Data(#"{"schemaVersion":1,"generation":1}"#.utf8),
    ] {
        try data.write(to: settings)
        let result = try await store.loadSettings()
        if data == Data(#"{"schemaVersion":9}"#.utf8) {
            #expect(result == .incompatible(schemaVersion: 9))
        } else if case .corrupt = result {
        } else {
            Issue.record("Expected corrupt settings")
        }
        await #expect(throws: ScreenPinError.self) { try await store.saveSettings(saved) }
        #expect(try Data(contentsOf: settings) == data)
        #expect(try Data(contentsOf: sentinel) == Data([42]))
    }
}

@Test func settingsSerializationAndConcurrentWriters() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record(error) } }
    let store = PinRecoveryStore(root: root)
    let initial = try SettingsV1(validating: SettingsDraft(), generation: 1)
    async let first = attemptSave(store, initial)
    async let second = attemptSave(store, initial)
    let results = await [first, second].compactMap { $0 }
    #expect(results.count == 1 && results.first?.generation == 2)
    var draft = initial.draft
    draft.pin.restorePinsOnLaunch = true
    let forged = try SettingsV1(validating: draft, generation: 2)
    await #expect(throws: ScreenPinError.self) { try await store.saveSettings(forged) }
    let url = root.appending(path: "Settings/settings.json")
    let data = try Data(contentsOf: url)
    var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    fields.removeValue(forKey: "defaultText")
    try JSONSerialization.data(withJSONObject: fields).write(to: url)
    let saved = try #require(results.first)
    #expect(try await store.loadSettings() == .ready(saved))
    fields["mosaicBlockSize"] = -1
    try JSONSerialization.data(withJSONObject: fields).write(to: url)
    if case .corrupt = try await store.loadSettings() {} else { Issue.record("Invalid block") }
}

private func attemptSave(_ store: PinRecoveryStore, _ settings: SettingsV1) async -> SettingsV1? {
    do { return try await store.saveSettings(settings) } catch {
        if error.code != .staleRevision { Issue.record(error) }
        return nil
    }
}
