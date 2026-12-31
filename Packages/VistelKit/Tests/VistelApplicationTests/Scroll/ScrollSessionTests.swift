import Testing
import VistelCore

@testable import VistelApplication

@Test func scrollWaitsForConfirmationAndPublishesOnlyCommits() async throws {
    let fixture = try ScrollFixture()
    let session = fixture.session
    try await session.startScroll(fixture.request)
    #expect(await fixture.input.opened.isEmpty)
    let stream = try await session.scrollProgress(for: fixture.token)
    var iterator = stream.makeAsyncIterator()
    #expect(await iterator.next()?.state == .awaitingTarget)
    let second = await #expect(throws: VistelError.self) {
        try await session.scrollProgress(for: fixture.token)
    }
    #expect(second?.code == .busy)
    try await session.confirmScrollTarget(fixture.token)
    try await fixture.next()
    guard case .running(let progress) = await iterator.next()?.state else {
        Issue.record("Missing first preview")
        return
    }
    #expect(progress.image.revision == 1)
    let size = try PixelSize(width: 2, height: 3)
    await fixture.engine.setOutcome(.committed(revision: 2, size: size))
    try await fixture.next()
    let stale = await #expect(throws: VistelError.self) {
        try await session.previewScroll(fixture.token, at: 1, owner: .operation(OperationID()))
    }
    #expect(stale?.code == .staleRevision)
    let owner = LeaseOwner.view(ViewTokenID())
    let preview = try await session.previewScroll(fixture.token, at: 2, owner: owner)
    #expect(preview.size == size && preview.owner == owner)
    await fixture.raster.release(preview.leaseID)
    let handle = try await session.finishScroll(fixture.token)
    #expect(try await session.finishScroll(fixture.token) == handle)
    await session.cancelScroll(fixture.token)
    #expect(
        await iterator.next()?.state
            == .finished(documentID: handle.documentID, reason: .userFinished)
    )
    #expect(await iterator.next() == nil)
    #expect(try await fixture.documents.snapshot(handle.documentID).crop == PixelRect(size: size))
    await fixture.documents.closeView(handle.initialView)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@Test func scrollPauseCancelsDelayedProposalAndSerializesResume() async throws {
    let fixture = try ScrollFixture()
    try await fixture.start()
    await fixture.engine.delay()
    let step = Task { try await fixture.next() }
    try await waitForScroll { await fixture.engine.proposing }
    let simultaneous = await #expect(throws: VistelError.self) { try await fixture.next() }
    #expect(simultaneous?.code == .busy)
    let pause = Task { await fixture.session.pauseScroll(fixture.token) }
    try await waitForScroll { await fixture.input.stopped == [1] }
    await fixture.engine.resume()
    await pause.value
    let cancelled = await #expect(throws: VistelError.self) { try await step.value }
    #expect(cancelled?.code == .cancelled)
    #expect(await fixture.engine.discarded.count == 1)
    await fixture.session.pauseScroll(fixture.token)
    #expect(await fixture.input.stopped == [1])
    guard case .paused(let progress, .user) = await fixture.session.state else {
        Issue.record("Missing pause")
        return
    }
    #expect(progress.image.revision == 1)
    try await fixture.session.resumeScroll(fixture.token, mode: .manual)
    #expect(await fixture.input.opened == [1, 2])
    guard case .running(let resumed) = await fixture.session.state else {
        Issue.record("Missing resume")
        return
    }
    #expect(resumed.mode == .manual)
    await fixture.session.cancelScroll(fixture.token)
    await fixture.session.cancelScroll(fixture.token)
    #expect(await fixture.input.stopped == [1, 2])
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@Test func scrollFailureRetainsPartialUntilExplicitDiscard() async throws {
    let fixture = try ScrollFixture()
    try await fixture.start()
    await fixture.engine.setOutcome(.rejected(.ambiguousAlignment))
    try await fixture.next()
    guard case .paused(let last, .ambiguousAlignment) = await fixture.session.state else {
        Issue.record("Rejected proposal should pause")
        return
    }
    await fixture.engine.failFinal()
    let error = await #expect(throws: VistelError.self) {
        try await fixture.session.finishScroll(fixture.token)
    }
    #expect(error?.code == .resourceLimit)
    guard case .failed(_, let partial) = await fixture.session.state else {
        Issue.record("Missing failure")
        return
    }
    #expect(last.image == partial)
    let preview = try await fixture.session.previewScroll(
        fixture.token,
        at: 1,
        owner: .view(ViewTokenID())
    )
    await fixture.raster.release(preview.leaseID)
    await fixture.session.cancelScroll(fixture.token)
    #expect(await fixture.engine.ended)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@Test func scrollDenialAndEarlyCancellationLeaveNoFrames() async throws {
    let denied = try ScrollFixture()
    await denied.input.deny()
    let failure = await #expect(throws: VistelError.self) {
        try await denied.session.startScroll(denied.request)
    }
    #expect(failure?.code == .permissionDenied)
    guard case .failed(_, nil) = await denied.session.state else {
        Issue.record("Expected no partial")
        return
    }
    #expect(await denied.engine.ended)
    let fixture = try ScrollFixture()
    try await fixture.session.startScroll(fixture.request)
    await fixture.session.cancelScroll(denied.token)
    #expect(await fixture.session.state == .awaitingTarget)
    await fixture.session.cancelScroll(fixture.token)
    let finish = await #expect(throws: VistelError.self) {
        try await fixture.session.finishScroll(fixture.token)
    }
    #expect(finish?.code == .cancelled)
    #expect(await fixture.input.opened.isEmpty)
    #expect(await fixture.input.ended)
}

@Test func scrollLatePreviewCannotEscapeClosedSession() async throws {
    let fixture = try ScrollFixture()
    try await fixture.start()
    await fixture.raster.pauseNextRetain()
    let late = Task {
        try await fixture.session.previewScroll(fixture.token, at: 1, owner: .view(ViewTokenID()))
    }
    await fixture.raster.waitForPausedRetain()
    await fixture.session.cancelScroll(fixture.token)
    await fixture.raster.resumeRetain()
    let failure = await #expect(throws: VistelError.self) { try await late.value }
    #expect(failure?.code == .staleRevision)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@Test func scrollFirstFinisherWinsAgainstCancelAndRepeatedFinish() async throws {
    let fixture = try ScrollFixture()
    try await fixture.start()
    await fixture.raster.pauseNextRetain()
    let first = Task { try await fixture.session.finishScroll(fixture.token) }
    await fixture.raster.waitForPausedRetain()
    let second = Task { try await fixture.session.finishScroll(fixture.token) }
    let cancel = Task { await fixture.session.cancelScroll(fixture.token) }
    await fixture.raster.resumeRetain()
    let handle = try await first.value
    await cancel.value
    #expect(try await second.value == handle)
    await fixture.documents.closeView(handle.initialView)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

func waitForScroll(_ predicate: () async -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(3)
    while ContinuousClock.now < end {
        if await predicate() { return }
        await Task.yield()
    }
    throw VistelError(.timeout, operation: "testScrollWait")
}

@Test func scrollIgnoresOldEpochAndPausesWhenProgressConsumerLeaves() async throws {
    let fixture = try ScrollFixture()
    try await fixture.start()
    await fixture.session.pauseScroll(fixture.token)
    try await fixture.session.resumeScroll(fixture.token, mode: .manual)
    let before = await fixture.session.state
    let leases = await fixture.raster.activeLeaseIDs
    try await fixture.next(epochOverride: 1)
    #expect(await fixture.session.state == before)
    #expect(await fixture.raster.activeLeaseIDs == leases)
    let stream = try await fixture.session.scrollProgress(for: fixture.token)
    let subscriber = Task { for await _ in stream { await Task.yield() } }
    subscriber.cancel()
    await subscriber.value
    try await waitForScroll {
        if case .paused = await fixture.session.state { return true }
        return false
    }
    #expect(await fixture.input.stopped == [1, 2])
    await fixture.session.cancelScroll(fixture.token)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@Test func scrollStopsOnLostPermissionAndRetainsOnlyLastCommit() async throws {
    let fixture = try ScrollFixture()
    try await fixture.start()
    let failure = await #expect(throws: VistelError.self) {
        try await fixture.session.advance(fixture.token) { (_, _) async throws(VistelError) in
            throw VistelError(.permissionDenied, operation: "observing")
        }
    }
    #expect(failure?.code == .permissionDenied)
    guard case .paused(let last, .permissionLost) = await fixture.session.state else {
        Issue.record("Permission failure should pause")
        return
    }
    #expect(last.image.revision == 1)
    let handle = try await fixture.session.finishScroll(fixture.token)
    await fixture.documents.closeView(handle.initialView)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@Test func scrollMirrorRecoversAlignmentWithoutWheelOrReopening() async throws {
    let fixture = try ScrollFixture()
    try await fixture.session.startScroll(fixture.request)
    try await fixture.session.confirmScrollTarget(fixture.token, mode: .mirror)
    await fixture.engine.setOutcome(.rejected(.ambiguousAlignment))
    try await fixture.next()
    guard case .running(let waiting) = await fixture.session.state else {
        Issue.record("Touch input must keep the stream open")
        return
    }
    #expect(waiting.mode == .mirror && waiting.needsOverlap && waiting.image.revision == 1)
    let size = try PixelSize(width: 2, height: 3)
    await fixture.engine.setOutcome(.committed(revision: 2, size: size))
    try await fixture.next()
    guard case .running(let recovered) = await fixture.session.state else {
        Issue.record("Expected the new overlapping frame")
        return
    }
    #expect(!recovered.needsOverlap && recovered.image.size == size)
    #expect(await fixture.input.opened == [1])
    await fixture.session.cancelScroll(fixture.token)
}

@Test func scrollCorruptFrameEndsCaptureWithReadablePartial() async throws {
    let fixture = try ScrollFixture()
    try await fixture.start()
    let failure = await #expect(throws: VistelError.self) {
        try await fixture.session.advance(fixture.token) { (_, _) async throws(VistelError) in
            throw VistelError(.corruptData, operation: "scrollFrame")
        }
    }
    guard case .failed(let terminal, let partial) = await fixture.session.state else {
        Issue.record("Fatal frame error should end capture")
        return
    }
    #expect(terminal.code == .corruptData && failure?.code == terminal.code)
    #expect(partial?.revision == 1)
    #expect(await fixture.input.ended)
    #expect(await fixture.input.stopped == [1])
    let preview = try await fixture.session.previewScroll(
        fixture.token,
        at: 1,
        owner: .view(ViewTokenID())
    )
    await fixture.raster.release(preview.leaseID)
    await fixture.session.cancelScroll(fixture.token)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}
