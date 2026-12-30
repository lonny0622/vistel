import ScreenPinCore
import Testing

@testable import ScreenPinMacPlatform

@MainActor private final class RecordingStream {
    var events: [String] = []
    var failures: Set<String> = []

    private func record(_ event: String) throws {
        events.append(event)
        if failures.contains(event) { throw ScreenPinError(.captureFailed, operation: event) }
    }

    var connection: ScreenStreamLifetime.Connection {
        .init(
            attach: { try self.record("attach") },
            start: { try self.record("start") },
            stop: { try self.record("stop") },
            detach: { try self.record("detach") }
        )
    }
}

@MainActor @Test func screenStreamStartupFailureRollsBackOnlyRegisteredOutput() async throws {
    let lifetime = ScreenStreamLifetime()
    let stream = RecordingStream()
    stream.failures = ["attach"]
    await #expect(throws: ScreenPinError.self) { try await lifetime.start(stream.connection) }
    await lifetime.stop()
    #expect(stream.events == ["attach"])
    stream.events = []
    stream.failures = ["start", "stop"]
    await #expect(throws: ScreenPinError.self) { try await lifetime.start(stream.connection) }
    await lifetime.stop()
    #expect(stream.events == ["attach", "start", "detach"])
    #expect(lifetime.canStart)
    stream.events = []
    stream.failures = []
    try await lifetime.start(stream.connection)
    await #expect(throws: ScreenPinError.self) { try await lifetime.start(stream.connection) }
    await lifetime.stop()
    await lifetime.stop()
    #expect(stream.events == ["attach", "start", "stop", "detach"])
    #expect(lifetime.canStart)
}

@MainActor @Test func screenStreamUncertainStopPreventsOverlappingCapture() async throws {
    for failure in ["stop", "detach"] {
        let lifetime = ScreenStreamLifetime()
        let stream = RecordingStream()
        stream.failures = [failure]
        try await lifetime.start(stream.connection)
        await lifetime.stop()
        #expect(!lifetime.canStart)
        await #expect(throws: ScreenPinError.self) { try await lifetime.start(stream.connection) }
        #expect(stream.events == ["attach", "start", "stop", "detach"])
    }
}
