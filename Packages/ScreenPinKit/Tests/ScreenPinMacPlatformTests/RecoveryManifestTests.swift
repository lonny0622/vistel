import Foundation
import ScreenPinApplication
import ScreenPinCore
import Testing

@testable import ScreenPinMacPlatform

extension PinRecoveryStore {
    func inject(_ fault: (@Sendable (String, WriteStep) -> Bool)?) {
        writer = AtomicFileWriter(failure: fault)
    }

    func commit(_ pins: [PersistedPinV1]) throws(ScreenPinError) {
        let operation = OperationID()
        try beginRecovery(operation, generation: 1)
        try saveRecovery(pins, generation: 1, operation: operation)
    }
}

@Test func recoveryRotationFaultsPreserveCurrent() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let store = fixture.store
    let pin = try await fixture.pin()
    try await store.commit([pin])
    let current = fixture.root.appending(path: "Recovery/manifest.json")
    let original = try Data(contentsOf: current)
    for name in ["manifest.json", "manifest.previous.json"] {
        for step in WriteStep.allCases {
            await store.inject { $0 == name && $1 == step }
            await #expect(throws: ScreenPinError.self) { try await store.commit([]) }
            #expect(try Data(contentsOf: current) == original)
            guard case .loaded(let manifest, .current) = try await store.loadRecovery() else {
                Issue.record("Lost current")
                return
            }
            #expect(manifest.pins == [pin] && manifest.generation == 1)
        }
    }
    await store.inject(nil)
    try await store.commit([])
    guard case .loaded(let result, .current) = try await store.loadRecovery() else {
        Issue.record("Missing empty snapshot")
        return
    }
    #expect(result.pins.isEmpty && result.generation == 2)
    #expect(
        try Data(
            contentsOf: current.deletingLastPathComponent().appending(
                path: "manifest.previous.json"
            )
        ) == original
    )
}

@Test func recoveryFallbackProtectsFutureVersions() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let pin = try await fixture.pin()
    let store = fixture.store
    let url = fixture.root.appending(path: "Recovery/manifest.json")
    try await store.commit([pin])
    try await store.commit([])
    try FileManager.default.removeItem(at: url)
    for index in 0...1 {
        if index == 1 { try Data([0]).write(to: url) }
        guard case .loaded(let previous, .previous) = try await store.loadRecovery() else {
            Issue.record("Missing previous")
            return
        }
        #expect(previous.pins == [pin])
    }
    let future = Data(#"{"schemaVersion":7}"#.utf8)
    try future.write(to: url)
    guard case .protected(let error) = try await store.loadRecovery() else {
        Issue.record("Unknown schema")
        return
    }
    #expect(error.code == .incompatibleSchema)
    await #expect(throws: ScreenPinError.self) { try await store.commit([]) }
    #expect(try Data(contentsOf: url) == future)
    #expect(
        FileManager.default.fileExists(
            atPath: fixture.root.appending(path: "Recovery/blobs").appending(
                path: pin.document.blob.name
            ).path
        )
    )
}

@Test func recoveryBlobFaultsBeforeCommitLeaveStateUntouched() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let store = fixture.store
    try await store.commit([])
    let original = try await store.loadRecovery()
    for step in WriteStep.allCases {
        await store.inject { $0.hasSuffix(".png") && $1 == step }
        let png = try await fixture.images.encode(
            fixture.source,
            format: .png,
            owner: fixture.owner
        )
        await #expect(throws: ScreenPinError.self) { try await store.writeBlob(png, generation: 1) }
        await fixture.images.release(png.leaseID)
        #expect(try await store.loadRecovery() == original)
    }
}

@Test func recoveryKeepsBothGenerationsAndInflightBlob() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let store = fixture.store
    let pin = try await fixture.pin()
    try await store.commit([pin])
    let operation = OperationID()
    try await store.beginRecovery(operation, generation: 1)
    let image = try await fixture.images.encode(
        fixture.source,
        format: .png,
        owner: .operation(operation)
    )
    let ref = try await store.writeBlob(image, generation: 1)
    await fixture.images.release(image.leaseID)
    let path = fixture.root.appending(path: "Recovery/blobs").appending(path: ref.name).path
    try await store.commit([])
    #expect(FileManager.default.fileExists(atPath: path))
    try await store.commit([])
    #expect(FileManager.default.fileExists(atPath: path))
    await #expect(throws: ScreenPinError.self) {
        try await store.saveRecovery([pin], generation: 1, operation: operation)
    }
    try await store.commit([])
    #expect(!FileManager.default.fileExists(atPath: path))
}

extension PinRecoveryStore {
    func rotateDuringRead(_ name: String) throws(ScreenPinError) -> Bool {
        guard reading[name] != nil else { return false }
        try commit([])
        try commit([])
        return FileManager.default.fileExists(
            atPath: paths.recovery.appending(path: "blobs").appending(path: name).path
        )
    }
}

@Test func recoveryOverlappingReadsAndCollection() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let store = fixture.store
    let pin = try await fixture.pin()
    let ref = pin.document.blob
    try await store.commit([pin])
    let result = try await store.readBlob(ref, owner: fixture.owner) {
        do {
            let kept = try await store.rotateDuringRead(ref.name)
            #expect(kept)
        } catch { Issue.record(error) }
    }
    #expect(result.size == ref.size)
    await fixture.images.release(result.leaseID)
    try await store.commit([])
    let url = fixture.root.appending(path: "Recovery/blobs").appending(path: ref.name)
    #expect(!FileManager.default.fileExists(atPath: url.path))
}

@Test func recoveryRejectsSubstitutedDirectoryAndPreservesTarget() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let files = FileManager.default
    let target = fixture.root.appending(path: "exports")
    try files.createDirectory(at: target, withIntermediateDirectories: false)
    let sentinel = target.appending(path: "manifest.json")
    try Data([42]).write(to: sentinel)
    try files.createSymbolicLink(
        at: fixture.root.appending(path: "Recovery"),
        withDestinationURL: target
    )
    await #expect(throws: ScreenPinError.self) {
        try await fixture.store.setRestoreEnabled(
            false,
            actionID: ActionID(),
            expectedGeneration: 1
        )
    }
    #expect(try Data(contentsOf: sentinel) == Data([42]))
}

@Test func recoveryManifestSizeLimitProtectsPreviousAndBlocksWrites() async throws {
    let fixture = try await RecoveryFixture()
    defer { fixture.remove() }
    let store = fixture.store
    try await store.commit([])
    try await store.commit([])
    let current = fixture.root.appending(path: "Recovery/manifest.json")
    let previous = current.deletingLastPathComponent().appending(path: "manifest.previous.json")
    let backup = try Data(contentsOf: previous)
    var bytes = try Data(contentsOf: current)
    bytes.append(Data(repeating: 32, count: 16 * 1024 * 1024 - bytes.count))
    try bytes.write(to: current)
    guard case .loaded(_, .current) = try await store.loadRecovery() else {
        Issue.record("16 MiB is inclusive")
        return
    }
    bytes.append(32)
    try bytes.write(to: current)
    guard case .protected(let error) = try await store.loadRecovery() else {
        Issue.record("Oversized data must be protected")
        return
    }
    #expect(error.code == .resourceLimit)
    await #expect(throws: ScreenPinError.self) { try await store.commit([]) }
    #expect(try Data(contentsOf: current) == bytes)
    #expect(try Data(contentsOf: previous) == backup)
}

@Test func atomicWritePreservesCancellationAfterCreatingOrWriting() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { do { try FileManager.default.removeItem(at: directory) } catch { Issue.record(error) } }
    let file = directory.appending(path: "settings.json")
    try Data([42]).write(to: file)
    for trigger in [WriteStep.create, .write, .flush] {
        let result = await Task {
            let writer = AtomicFileWriter { _, step in
                if step == trigger { withUnsafeCurrentTask { $0?.cancel() } }
                return false
            }
            do throws(ScreenPinError) {
                try writer.replace(Data([1]), at: file)
                return false
            } catch { return error.code == .cancelled }
        }.value
        #expect(result)
        #expect(try Data(contentsOf: file) == Data([42]))
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["settings.json"]
        )
    }
}
