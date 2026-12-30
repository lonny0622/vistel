import ScreenPinCore

@testable import ScreenPinApplication

struct ScrollFixture {
    let request: ScrollRequest
    let raster: DocumentTestRaster
    let documents: DocumentStore
    let input: ScrollTestInput
    let engine: ScrollTestEngine
    let session: ScrollSession
    var token: SessionToken { request.token }

    init(clock: any ScrollClock = MonotonicScrollClock()) throws {
        let raster = try DocumentTestRaster()
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 1),
            epoch: 1,
            appKitFrame: try ScreenRect(x: 0, y: 0, width: 2, height: 2),
            pixelSize: raster.source.size
        )
        request = ScrollRequest(
            token: try SessionToken(id: SessionID(), generation: 1),
            region: try CaptureRegion(space: space, pixels: PixelRect(size: raster.source.size)),
            mode: .automatic
        )
        self.raster = raster
        documents = DocumentStore(raster: raster)
        input = ScrollTestInput(raster: raster)
        let engine = ScrollTestEngine(raster: raster)
        self.engine = engine
        session = ScrollSession(
            resources: .init(
                source: input,
                raster: raster,
                documents: documents,
                makeEngine: { engine }
            ),
            clock: clock
        )
    }

    func start() async throws {
        try await session.startScroll(request)
        try await session.confirmScrollTarget(token)
    }

    func next(epochOverride: UInt64? = nil) async throws {
        try await session.advance(token) {
            (epoch: UInt64, _: ScrollMode) async throws(ScreenPinError) in
            try await input.frame(request, epoch: epochOverride ?? epoch)
        }
    }
}

actor ScrollTestInput: ScrollCapturePort {
    let raster: DocumentTestRaster
    private(set) var stopped: [UInt64] = []
    private(set) var opened: [UInt64] = []
    private(set) var ended = false
    private var sequence: UInt64 = 0
    private var denied = false

    init(raster: DocumentTestRaster) { self.raster = raster }
    func deny() { denied = true }

    var prepareGate: AsyncStream<Void>?
    var openGate: AsyncStream<Void>?
    var openFailure: ScreenPinError?
    private(set) var preparing = false

    func blockPreparation(on gate: AsyncStream<Void>) { prepareGate = gate }
    func blockOpening(on gate: AsyncStream<Void>) { openGate = gate }
    func failNextOpen(_ error: ScreenPinError) { openFailure = error }

    func prepare(_ request: ScrollRequest) async throws(ScreenPinError) {
        if let prepareGate {
            preparing = true
            for await _ in prepareGate { break }
        }
        if denied { throw ScreenPinError(.permissionDenied, operation: "prepare") }
    }

    func frame(_ request: ScrollRequest, epoch: UInt64) async throws(ScreenPinError)
        -> CapturedFrame
    {
        sequence += 1
        let stamp = try FrameHeartbeat(
            request: request,
            sequence: sequence,
            monotonicNanos: sequence,
            streamEpoch: epoch
        )
        let image = try await raster.retain(raster.source.leaseID, owner: .session(request.token))
        return try CapturedFrame(stamp: stamp, region: request.region, image: image)
    }

    func open(_ request: ScrollRequest, epoch: UInt64) async throws(ScreenPinError) -> (
        frame: CapturedFrame, mode: ScrollMode
    ) {
        opened.append(epoch)
        if let openFailure {
            self.openFailure = nil
            throw openFailure
        }
        if let openGate {
            for await _ in openGate { break }
            if Task.isCancelled { throw ScreenPinError(.cancelled, operation: "testOpen") }
        }
        return (try await frame(request, epoch: epoch), request.mode)
    }
    func stop(_ token: SessionToken, epoch: UInt64) { stopped.append(epoch) }
    func end(_ token: SessionToken) { ended = true }
}

actor ScrollTestEngine: StitchPort {
    private let raster: DocumentTestRaster
    private let owner = LeaseOwner.operation(OperationID())
    private var image: RasterLease?
    private var revision: UInt64 = 0
    private var pending: StitchCandidate?
    private(set) var discarded: [CandidateID] = []
    var measuredShift = 0
    func reportShift(_ shift: Int) { measuredShift = shift }
    var measurementFailures = 0
    func simulateUnstableFrames(_ count: Int) { measurementFailures = count }
    private var rejectFinal = false
    private var nextOutcome: StitchOutcome = .duplicate
    private(set) var ended = false
    private var suspendProposal = false
    private var releaseProposal: CheckedContinuation<Void, Never>?
    var proposing: Bool { releaseProposal != nil }

    init(raster: DocumentTestRaster) { self.raster = raster }
    func failFinal() { rejectFinal = true }
    func setOutcome(_ outcome: StitchOutcome) { nextOutcome = outcome }
    func delay() { suspendProposal = true }
    func resume() {
        releaseProposal?.resume()
        releaseProposal = nil
    }

    func begin(_ frame: CapturedFrame) async throws(ScreenPinError) -> CommittedImage {
        image = try await raster.retain(frame.image.leaseID, owner: owner)
        revision = 1
        return try CommittedImage(revision: 1, size: frame.image.size)
    }

    func propose(_ frame: CapturedFrame) async throws(ScreenPinError) -> StitchCandidate {
        let candidate = StitchCandidate(
            baseRevision: revision,
            frameSequence: frame.sequence,
            alignment: try StitchAlignment(shiftY: 1, overlap: 1, confidence: 1),
            projectedSize: try PixelSize(width: 2, height: 3)
        )
        pending = candidate
        if suspendProposal {
            suspendProposal = false
            await withCheckedContinuation { releaseProposal = $0 }
        }
        return candidate
    }

    func commit(_ candidate: CandidateID, expectedRevision: UInt64?) async throws(ScreenPinError)
        -> StitchOutcome
    {
        guard let pending, pending.id == candidate, revision == expectedRevision else {
            throw ScreenPinError(.staleRevision, operation: "testCommit")
        }
        self.pending = nil
        if case .committed(let newRevision, let size) = nextOutcome {
            revision = newRevision
            if let image { await raster.release(image.leaseID) }
            image = await raster.createRaster(size: size, owner: owner)
        }
        return nextOutcome
    }

    func discard(_ candidate: CandidateID) {
        if pending?.id == candidate {
            discarded.append(candidate)
            pending = nil
        }
    }

    func preview(at revision: UInt64, owner: LeaseOwner) async throws(ScreenPinError) -> RasterLease
    {
        guard revision == self.revision, let image else {
            throw ScreenPinError(.staleRevision, operation: "testPreview")
        }
        return try await raster.retain(image.leaseID, owner: owner)
    }

    func finalize(owner: LeaseOwner) async throws(ScreenPinError) -> RasterLease {
        guard !rejectFinal else { throw ScreenPinError(.resourceLimit, operation: "finalize") }
        return try await preview(at: revision, owner: owner)
    }

    func end() async {
        ended = true
        await raster.releaseAll(owner: owner)
    }
}
