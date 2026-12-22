import Foundation
import ScreenPinCore
import Testing

@testable import ScreenPinMacPlatform

@Test func recoveryDisabledNeverInventsIntentOrDeletesExports() async throws {
    let fixture = try await RecoveryFixture(enabled: false)
    defer { fixture.remove() }
    let store = fixture.store
    let exported = fixture.root.appending(path: "export.png")
    try Data([9]).write(to: exported)
    let original = try await store.setRestoreEnabled(
        false,
        actionID: ActionID(),
        expectedGeneration: 1
    )
    #expect(original.generation == 1 && original.recoveryCleanup == .preserve)
    #expect(try await store.retryCleanup() == nil)
    let enabled = try await store.setRestoreEnabled(
        true,
        actionID: ActionID(),
        expectedGeneration: 1
    )
    #expect(enabled.generation == 2)
    let png = try await fixture.images.encode(fixture.source, format: .png, owner: fixture.owner)
    let ref = try await store.writeBlob(png, generation: 2)
    await fixture.images.release(png.leaseID)
    let blob = fixture.root.appending(path: "Recovery/blobs").appending(path: ref.name)
    await #expect(throws: ScreenPinError.self) {
        try await store.setRestoreEnabled(false, actionID: ActionID(), expectedGeneration: 1)
    }
    #expect(FileManager.default.fileExists(atPath: blob.path))
    let off = try await store.setRestoreEnabled(false, actionID: ActionID(), expectedGeneration: 2)
    #expect(!off.restorePinsOnLaunch && off.recoveryCleanup == .preserve)
    #expect(!FileManager.default.fileExists(atPath: blob.path))
    #expect(try await store.loadRecovery() == .disabled)
    #expect(try Data(contentsOf: exported) == Data([9]))
}

@Test func recoveryPendingSurvivesFailureRebindsAndCanBeRevoked() async throws {
    for reenable in [true, false] {
        let fixture = try await RecoveryFixture()
        defer { fixture.remove() }
        let store = fixture.store
        let pin = try await fixture.pin()
        try await store.commit([pin])
        let current = fixture.root.appending(path: "Recovery/manifest.json")
        let bytes = try Data(contentsOf: current)
        let action = ActionID()
        try FileManager.default.removeItem(at: current)
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: false)
        await #expect(throws: ScreenPinError.self) {
            try await store.setRestoreEnabled(false, actionID: action, expectedGeneration: 1)
        }
        guard case .ready(let off) = try await store.loadSettings() else {
            Issue.record("Missing pending intent")
            return
        }
        #expect(off.recoveryCleanup == .requested(actionID: action, settingsGeneration: 2))
        let next = try await store.saveSettings(off)
        #expect(next.recoveryCleanup == .requested(actionID: action, settingsGeneration: 3))
        try FileManager.default.removeItem(at: current)
        try bytes.write(to: current)
        let restarted = PinRecoveryStore(root: fixture.root)
        if reenable {
            _ = try await restarted.setRestoreEnabled(
                true,
                actionID: ActionID(),
                expectedGeneration: 3
            )
            #expect(try await restarted.retryCleanup() == nil)
            #expect(try Data(contentsOf: current) == bytes)
        } else {
            let recovered = try await restarted.retryCleanup()
            #expect(recovered?.recoveryCleanup == .preserve)
            #expect(!FileManager.default.fileExists(atPath: current.path))
        }
    }
}

@Test func recoveryFailedSettingsCommitDoesNotClearOrAcceptStaleSnapshots() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let store = fixture.store
    let pin = try await fixture.pin()
    try await store.commit([pin])
    let original = try await store.loadRecovery()
    await store.inject { $0 == "settings.json" && $1 == .rename }
    await #expect(throws: ScreenPinError.self) {
        try await store.setRestoreEnabled(false, actionID: ActionID(), expectedGeneration: 1)
    }
    #expect(try await store.loadRecovery() == original)
    await store.inject(nil)
    let operation = OperationID()
    try await store.beginRecovery(operation, generation: 1)
    let off = try await store.setRestoreEnabled(false, actionID: ActionID(), expectedGeneration: 1)
    _ = try await store.setRestoreEnabled(
        true,
        actionID: ActionID(),
        expectedGeneration: off.generation
    )
    await #expect(throws: ScreenPinError.self) {
        try await store.saveRecovery([pin], generation: 1, operation: operation)
    }
    #expect(try await store.loadRecovery() == .empty)
}
