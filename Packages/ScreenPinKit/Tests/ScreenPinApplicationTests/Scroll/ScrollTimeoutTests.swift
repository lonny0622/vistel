import Foundation
import ScreenPinCore
import Testing

@testable import ScreenPinApplication

/// Separate time advancement from alarm delivery to test both sides of the race.
actor TestMonotonicClock: ScrollClock {
    private nonisolated let offset = Progress(totalUnitCount: 1_000_000_000_000)
    private var alarms: [OperationID: (UInt64, AsyncStream<Void>.Continuation)] = [:]

    nonisolated func nowNanos() -> UInt64 { UInt64(offset.completedUnitCount) }
    nonisolated func set(_ value: UInt64) { offset.completedUnitCount = Int64(value) }
    var deadlines: [UInt64] { alarms.values.map { $0.0 } }

    func sleep(untilNanos deadline: UInt64) async throws {
        let id = OperationID()
        let wait = AsyncStream<Void>.makeStream()
        alarms[id] = (deadline, wait.continuation)
        defer { alarms[id] = nil }
        for await _ in wait.stream { break }
        try Task.checkCancellation()
    }

    func fireDueAlarms() {
        for (deadline, sink) in alarms.values where deadline <= nowNanos() { sink.finish() }
    }
}

@Test func scrollTimeoutInterruptsPreparationAndFirstFrame() async throws {
    for duringOpen in [false, true] {
        let clock = TestMonotonicClock()
        let fixture = try ScrollFixture(clock: clock)
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        if duringOpen {
            try await fixture.session.startScroll(fixture.request)
            clock.set(5_000_000_000)
            await fixture.input.blockOpening(on: gate.stream)
        } else {
            await fixture.input.blockPreparation(on: gate.stream)
        }
        let starting = Task {
            if duringOpen {
                try await fixture.session.confirmScrollTarget(fixture.token)
            } else {
                try await fixture.session.startScroll(fixture.request)
            }
        }
        try await waitForScroll {
            if duringOpen { return await fixture.input.opened == [1] }
            return await fixture.input.preparing
        }
        let deadline = clock.nowNanos() + ScrollTerminationPolicy.activeLimit
        try await waitForScroll { await clock.deadlines == [deadline] }
        clock.set(deadline)
        await clock.fireDueAlarms()
        try await waitForScroll { await fixture.session.state.isTerminal }
        let failure = await #expect(throws: ScreenPinError.self) { try await starting.value }
        #expect(failure?.code == .timeout)
        guard case .failed(let error, nil) = await fixture.session.state else {
            Issue.record("Expected a timeout without an image")
            return
        }
        #expect(error.code == .timeout)
        #expect(await fixture.input.stopped == (duringOpen ? [1] : []))
        #expect(await fixture.input.ended)
        #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
    }
}

@Test func scrollTimeoutInterruptsRunningWorkAndKeepsLastCommitAfterResume() async throws {
    let clock = TestMonotonicClock()
    let fixture = try ScrollFixture(clock: clock)
    try await fixture.start()
    clock.set(40_000_000_000)
    await fixture.session.pauseScroll(fixture.token)
    try await waitForScroll { await clock.deadlines.isEmpty }
    clock.set(340_000_000_000)
    try await fixture.session.resumeScroll(fixture.token, mode: .manual)
    try await waitForScroll { await clock.deadlines == [420_000_000_000] }
    await fixture.engine.delay()
    let pending = Task { try await fixture.next() }
    try await waitForScroll { await fixture.engine.proposing }
    clock.set(420_000_000_000)
    await clock.fireDueAlarms()
    try await waitForScroll { await fixture.input.stopped == [1, 2] }
    await fixture.engine.resume()
    let error = await #expect(throws: ScreenPinError.self) { try await pending.value }
    #expect(error?.code == .cancelled)
    #expect(await fixture.engine.discarded.count == 1)
    let handle = try await fixture.session.finishScroll(fixture.token)
    #expect(
        await fixture.session.state
            == .finished(documentID: handle.documentID, reason: .durationLimit)
    )
    await fixture.documents.closeView(handle.initialView)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@Test func scrollOpeningFailureWaitsForExplicitRetryWithFreshEpoch() async throws {
    let fixture = try ScrollFixture()
    let error = ScreenPinError(.captureFailed, operation: "streamCapture", retryable: true)
    await fixture.input.failNextOpen(error)
    await #expect(throws: error) { try await fixture.start() }
    #expect(await fixture.session.state == .awaitingTarget)
    #expect(await fixture.input.stopped == [1])
    #expect(await fixture.input.opened == [1])
    try await fixture.session.confirmScrollTarget(fixture.token)
    await fixture.session.pauseScroll(fixture.token)
    await fixture.input.failNextOpen(error)
    await #expect(throws: error) {
        try await fixture.session.resumeScroll(fixture.token, mode: .automatic)
    }
    guard case .paused(let progress, .streamInterrupted) = await fixture.session.state else {
        Issue.record("Resume failure must keep the last good image")
        return
    }
    #expect(progress.image.revision == 1)
    try await fixture.session.resumeScroll(fixture.token, mode: .manual)
    await fixture.session.cancelScroll(fixture.token)
    #expect(await fixture.input.stopped == [1, 2, 3, 4])
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}
