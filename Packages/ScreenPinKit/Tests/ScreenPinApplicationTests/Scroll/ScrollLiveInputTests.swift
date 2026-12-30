import ScreenPinCore
import Testing

@testable import ScreenPinApplication

extension ScrollTestEngine: ScrollMeasuring {
    func measure(_ frame: CapturedFrame) throws(ScreenPinError) -> StitchAlignment {
        if measurementFailures > 0 {
            measurementFailures -= 1
            throw ScreenPinError(.layoutChanged, operation: "scrollMeasure")
        }
        return try StitchAlignment(
            shiftY: measuredShift,
            overlap: frame.image.size.height - measuredShift,
            confidence: 1
        )
    }
}

@MainActor private final class LivePorts: ScrollPort, FrameStreamPort {
    let fixture: ScrollFixture
    var sink: AsyncStream<FrameObservation>.Continuation?
    weak var live: ScrollLiveInput?
    var deliveries = 0
    var verifications = 0
    var loseFocus = false
    var released = false
    var stopped = false
    var hasTarget = true
    var scrollPosition: ScrollPosition = .unknown

    init(_ fixture: ScrollFixture) { self.fixture = fixture }

    func session(clock: any ScrollClock = MonotonicScrollClock()) -> ScrollSession {
        let source = ScrollLiveInput(frames: self, scroll: self, raster: fixture.raster)
        live = source
        let engine = fixture.engine
        return ScrollSession(
            resources: ScrollResources(
                source: source,
                raster: fixture.raster,
                documents: fixture.documents,
                makeEngine: { engine }
            ),
            clock: clock
        )
    }

    func resolveScrollTarget(for region: CaptureRegion, token: SessionToken) throws(ScreenPinError)
        -> ScrollTarget?
    {
        guard hasTarget else { return nil }
        let window = WindowDescriptor(
            id: SystemWindowID(rawValue: 112),
            pid: 42,
            bounds: region.space.appKitFrame,
            region: region,
            title: nil,
            ownerName: "Fixture"
        )
        return ScrollTarget(
            window: window,
            region: region,
            anchor: try LogicalPoint(x: 1, y: 1),
            driver: .directedEvent
        )
    }

    func releaseTarget(_ id: ScrollTargetToken) { released = true }

    func position(of target: ScrollTarget, token: SessionToken) throws(ScreenPinError)
        -> ScrollPosition
    {
        guard !loseFocus else { throw ScreenPinError(.targetLost, operation: "fixtureFocus") }
        return scrollPosition
    }

    func scrollOnce(target: ScrollTarget, distance: Double, token: SessionToken)
        throws(ScreenPinError)
    {
        deliveries += 1
        let idle = try FrameHeartbeat(
            request: fixture.request,
            sequence: UInt64(deliveries + 1),
            monotonicNanos: 1,
            streamEpoch: 1
        )
        sink?.yield(.idle(idle))
    }

    func validate(_ region: CaptureRegion) throws(ScreenPinError) {
        guard region == fixture.request.region else {
            throw ScreenPinError(.displayChanged, operation: "fixture")
        }
    }

    func startFrames(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        async throws(ScreenPinError) -> AsyncStream<FrameObservation>
    {
        let pair = AsyncStream<FrameObservation>.makeStream(bufferingPolicy: .bufferingNewest(1))
        sink = pair.continuation
        let first = try await fixture.input.frame(fixture.request, epoch: streamEpoch)
        pair.continuation.yield(.pixels(first))
        return pair.stream
    }

    func accept(_ frame: CapturedFrame) -> CapturedFrame { frame }

    func verifyFrame(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        async throws(ScreenPinError) -> CapturedFrame
    {
        verifications += 1
        return try await fixture.input.frame(fixture.request, epoch: streamEpoch)
    }

    func stopFrames(_ token: SessionToken, streamEpoch: UInt64) {
        stopped = true
        sink?.finish()
        sink = nil
    }
}

@MainActor @Test func scrollLiveIdleChecksIndependentFramesThenDisablesDriver() async throws {
    let fixture = try ScrollFixture()
    let ports = LivePorts(fixture)
    let session = ports.session()
    try await session.startScroll(fixture.request)
    #expect(ports.deliveries == 0)
    try await session.confirmScrollTarget(fixture.token)
    try await session.step(fixture.token)
    try await session.step(fixture.token)
    guard case .running(let progress) = await session.state else {
        Issue.record("Expected manual fallback")
        return
    }
    #expect(progress.mode == .manual && progress.image.revision == 1)
    #expect(ports.released && ports.verifications == 2)
    try await session.step(fixture.token)
    #expect(ports.deliveries == 2)
    await session.cancelScroll(fixture.token)
    #expect(ports.stopped)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@MainActor @Test func scrollLiveFocusLostBeforeVerificationPausesAndReleases() async throws {
    let fixture = try ScrollFixture()
    let ports = LivePorts(fixture)
    let session = ports.session()
    try await session.startScroll(fixture.request)
    try await session.confirmScrollTarget(fixture.token)
    ports.loseFocus = true
    let failure = await #expect(throws: ScreenPinError.self) {
        try await session.step(fixture.token)
    }
    #expect(failure?.code == .targetLost)
    guard case .paused(_, .targetChanged) = await session.state else {
        Issue.record("Lost target should pause")
        return
    }
    #expect(ports.verifications == 0 && ports.released && ports.stopped)
    await session.cancelScroll(fixture.token)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@MainActor @Test func scrollLiveNoTargetNeverSendsInputOrTimesOutAsBottom() async throws {
    let fixture = try ScrollFixture()
    let ports = LivePorts(fixture)
    ports.hasTarget = false
    let session = ports.session()
    try await session.startScroll(fixture.request)
    try await session.confirmScrollTarget(fixture.token)
    try await session.step(fixture.token)
    #expect(ports.deliveries == 0 && ports.verifications == 0)
    let handle = try await session.finishScroll(fixture.token)
    await fixture.documents.closeView(handle.initialView)
    #expect(ports.stopped)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@MainActor @Test func scrollLiveActiveLimitStopsBeforeNextDelivery() async throws {
    let fixture = try ScrollFixture()
    let ports = LivePorts(fixture)
    let clock = TestMonotonicClock()
    let session = ports.session(clock: clock)
    try await session.startScroll(fixture.request)
    clock.set(600_000_000_000)
    try await session.confirmScrollTarget(fixture.token)
    clock.set(720_000_000_000)
    try await session.step(fixture.token)
    let handle = try await session.finishScroll(fixture.token)
    #expect(await session.state == .finished(documentID: handle.documentID, reason: .durationLimit))
    #expect(ports.deliveries == 0 && ports.stopped && ports.released)
    await fixture.documents.closeView(handle.initialView)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@MainActor @Test func manualTakeoverStopsAutomaticInputWithoutReopeningStream() async throws {
    let fixture = try ScrollFixture()
    let ports = LivePorts(fixture)
    let session = ports.session()
    try await session.startScroll(fixture.request)
    try await session.confirmScrollTarget(fixture.token)
    let step = Task { try await session.step(fixture.token) }
    while ports.deliveries == 0 && !ports.stopped { await Task.yield() }
    ports.live?.takeOverManually()
    try await step.value
    try await session.step(fixture.token)
    guard case .running(let progress) = await session.state else {
        Issue.record("Expected an active manual stream")
        return
    }
    #expect(progress.mode == .manual && progress.image.revision == 1)
    #expect(ports.deliveries == 1 && ports.released && !ports.stopped)
    await session.cancelScroll(fixture.token)
    #expect(ports.stopped)
}

@MainActor @Test func transientLayoutChangeRechecksWithoutAnotherWheel() async throws {
    let fixture = try ScrollFixture()
    let ports = LivePorts(fixture)
    let session = ports.session()
    try await session.startScroll(fixture.request)
    try await session.confirmScrollTarget(fixture.token)
    await fixture.engine.simulateUnstableFrames(1)
    try await session.step(fixture.token)
    #expect(ports.deliveries == 1 && ports.verifications == 2)
    await fixture.engine.simulateUnstableFrames(3)
    await #expect(throws: ScreenPinError.self) { try await session.step(fixture.token) }
    #expect(ports.deliveries == 2 && ports.verifications == 5)
    guard case .paused(_, .layoutChanged) = await session.state else {
        Issue.record("A persistent layout change must preserve the last good frame")
        return
    }
    await session.cancelScroll(fixture.token)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}

@MainActor @Test func scrollLiveStuckScrollbarKeepsImageAndStopsDeliveries() async throws {
    let fixture = try ScrollFixture()
    let ports = LivePorts(fixture)
    ports.scrollPosition = .belowMaximum
    let session = ports.session()
    try await session.startScroll(fixture.request)
    try await session.confirmScrollTarget(fixture.token)
    let size = try PixelSize(width: 2, height: 3)
    await fixture.engine.setOutcome(.committed(revision: 2, size: size))
    await fixture.engine.reportShift(1)
    try await session.step(fixture.token)
    await fixture.engine.reportShift(0)
    await fixture.engine.setOutcome(.duplicate)
    for _ in 0..<10 where !ports.released { try await session.step(fixture.token) }
    guard case .running(let progress) = await session.state else {
        Issue.record("A stuck scrollbar must not finalize the capture")
        return
    }
    #expect(progress.mode == .manual && progress.image.revision == 2)
    #expect(ports.released && !ports.stopped)
    let count = ports.deliveries
    try await session.step(fixture.token)
    #expect(ports.deliveries == count)
    let handle = try await session.finishScroll(fixture.token)
    #expect(try await fixture.documents.snapshot(handle.documentID).crop == PixelRect(size: size))
    await fixture.documents.closeView(handle.initialView)
    #expect(await fixture.raster.activeLeaseIDs == [fixture.raster.source.leaseID])
}
