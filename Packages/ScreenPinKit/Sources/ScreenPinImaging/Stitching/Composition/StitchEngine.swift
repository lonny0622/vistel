import ScreenPinApplication
import ScreenPinCore

/// One engine per capture. Only a successful commit can replace the current pixels.
public actor StitchEngine: StitchPort, ScrollMeasuring {
    private let images: ImagePipeline
    private let owner = LeaseOwner.operation(OperationID())
    private var canvas: StitchCanvas?
    private var pending: StitchProposal?
    private var applied: [CandidateID: (UInt64, StitchOutcome)] = [:]
    private var ended = false
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var sequence: UInt64 = 0
    private var epoch: UInt64 = 0

    public init(images: ImagePipeline) { self.images = images }

    public func begin(_ frame: CapturedFrame) async throws(ScreenPinError) -> CommittedImage {
        try enter()
        defer { leave() }
        guard canvas == nil else { throw stale() }
        let first = try CommittedImage(revision: 1, size: frame.image.size)
        let held = try await hold(frame)
        guard !ended, !Task.isCancelled else {
            await images.release(held.image.leaseID)
            throw cancelled()
        }
        canvas = StitchCanvas(latest: held, result: held.image, revision: 1)
        sequence = frame.sequence
        epoch = frame.streamEpoch
        return first
    }

    public func measure(_ frame: CapturedFrame) async throws(ScreenPinError) -> StitchAlignment {
        try enter()
        defer { leave() }
        guard let canvas, frame.token == canvas.latest.token, frame.region == canvas.latest.region,
            frame.image.owner == .session(frame.token), frame.sequence > sequence,
            frame.streamEpoch >= epoch
        else { throw stale() }
        let proposal = try await canvas.propose(frame, images: images)
        guard !ended, !Task.isCancelled else { throw cancelled() }
        if case .reject(let reason) = proposal.decision {
            let code: ErrorCode = reason == .layoutChanged ? .layoutChanged : .ambiguousAlignment
            throw ScreenPinError(code, operation: "scrollMeasure")
        }
        return proposal.candidate.alignment
    }

    public func propose(_ frame: CapturedFrame) async throws(ScreenPinError) -> StitchCandidate {
        try enter()
        defer { leave() }
        guard let canvas, frame.token == canvas.latest.token, frame.region == canvas.latest.region,
            frame.sequence > sequence, frame.streamEpoch >= epoch
        else { throw stale() }
        if let pending { await discard(pending.candidate.id) }
        let held = try await hold(frame)
        do throws(ScreenPinError) {
            let proposal = try await canvas.propose(held, images: images)
            guard !ended, !Task.isCancelled else { throw cancelled() }
            sequence = frame.sequence
            epoch = frame.streamEpoch
            pending = proposal
            return proposal.candidate
        } catch {
            await images.release(held.image.leaseID)
            throw error
        }
    }

    public func discard(_ candidate: CandidateID) async {
        guard let pending, pending.candidate.id == candidate else { return }
        self.pending = nil
        await images.release(pending.frame.image.leaseID)
    }

    public func commit(_ candidate: CandidateID, expectedRevision: UInt64?)
        async throws(ScreenPinError) -> StitchOutcome
    {
        try enter()
        defer { leave() }
        if let receipt = applied[candidate] {
            guard receipt.0 == expectedRevision else { throw stale() }
            return receipt.1
        }
        guard let canvas, let pending, pending.candidate.id == candidate,
            pending.candidate.baseRevision == expectedRevision, canvas.revision == expectedRevision
        else { throw stale() }
        self.pending = nil
        do throws(ScreenPinError) {
            let outcome = try await apply(pending, to: canvas)
            applied[candidate] = (canvas.revision, outcome)
            return outcome
        } catch {
            await images.release(pending.frame.image.leaseID)
            throw error
        }
    }

    private func apply(_ proposal: StitchProposal, to current: StitchCanvas)
        async throws(ScreenPinError) -> StitchOutcome
    {
        switch proposal.decision {
        case .reject(let reason):
            await images.release(proposal.frame.image.leaseID)
            return .rejected(reason)
        case .duplicate(let mask):
            canvas?.mask = mask
            await images.release(proposal.frame.image.leaseID)
            return .duplicate
        case .append(_, _, let edges):
            guard current.revision < UInt64.max else {
                throw ScreenPinError(.resourceLimit, operation: "stitchRevision")
            }
            let next = try await current.append(proposal, edges: edges, images: images)
            guard !ended, !Task.isCancelled else {
                await images.release(next.result.leaseID)
                throw cancelled()
            }
            canvas = next
            await images.release(current.latest.image.leaseID)
            if current.result.leaseID != current.latest.image.leaseID {
                await images.release(current.result.leaseID)
            }
            return .committed(revision: next.revision, size: next.result.size)
        }
    }

    public func preview(at revision: UInt64, owner: LeaseOwner) async throws(ScreenPinError)
        -> RasterLease
    {
        try enter()
        defer { leave() }
        guard let canvas, canvas.revision == revision else { throw stale() }
        let result = try await StitchPreviewRenderer.render(
            canvas.result,
            owner: owner,
            images: images
        )
        return try await checked(result)
    }

    public func finalize(owner: LeaseOwner) async throws(ScreenPinError) -> RasterLease {
        try enter()
        defer { leave() }
        guard let canvas, pending == nil else { throw stale() }
        let result = try await images.retain(canvas.result.leaseID, owner: owner)
        return try await checked(result)
    }

    public func end() async {
        ended = true
        if busy { await withCheckedContinuation { waiters.append($0) } }
        canvas = nil
        pending = nil
        applied.removeAll()
        await images.releaseAll(owner: owner)
    }

    private func hold(_ frame: CapturedFrame) async throws(ScreenPinError) -> CapturedFrame {
        guard frame.image.owner == .session(frame.token) else { throw stale() }
        let retained = try await images.retain(frame.image.leaseID, owner: owner)
        do throws(ScreenPinError) {
            guard retained.rasterID == frame.image.rasterID else { throw stale() }
            return try CapturedFrame(stamp: frame.stamp, region: frame.region, image: retained)
        } catch {
            await images.release(retained.leaseID)
            throw error
        }
    }

    private func checked(_ lease: RasterLease) async throws(ScreenPinError) -> RasterLease {
        guard !Task.isCancelled, !ended else {
            await images.release(lease.leaseID)
            throw cancelled()
        }
        return lease
    }

    private func enter() throws(ScreenPinError) {
        guard !ended, !Task.isCancelled else { throw cancelled() }
        guard !busy else { throw ScreenPinError(.busy, operation: "stitch") }
        busy = true
    }

    private func leave() {
        busy = false
        let waiting = waiters
        waiters.removeAll()
        for waiter in waiting { waiter.resume() }
    }

    private func cancelled() -> ScreenPinError { ScreenPinError(.cancelled, operation: "stitch") }
    private func stale() -> ScreenPinError { ScreenPinError(.staleRevision, operation: "stitch") }
}
