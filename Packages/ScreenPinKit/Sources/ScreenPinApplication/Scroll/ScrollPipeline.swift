import ScreenPinCore

public struct ScrollResources: Sendable {
    let source: any ScrollCapturePort
    let raster: any RasterPort
    let documents: DocumentStore
    let makeEngine: @Sendable () -> any StitchPort

    public init(
        source: any ScrollCapturePort,
        raster: any RasterPort,
        documents: DocumentStore,
        makeEngine: @escaping @Sendable () -> any StitchPort
    ) {
        self.source = source
        self.raster = raster
        self.documents = documents
        self.makeEngine = makeEngine
    }
}

/// Only committed revisions can reach the session. Input leases are consumed even on cancellation.
actor ScrollPipeline {
    private let engine: any StitchPort
    private let raster: any RasterPort
    private let documents: DocumentStore
    private var sequence: UInt64 = 0
    private(set) var current: CommittedImage?
    private var ended = false
    private var rejection:
        (epoch: UInt64, since: ContinuousClock.Instant, reason: ScrollPauseReason)?

    init(engine: any StitchPort, raster: any RasterPort, documents: DocumentStore) {
        self.engine = engine
        self.raster = raster
        self.documents = documents
    }

    func step(_ input: ScrollLiveInput, request: ScrollRequest, epoch: UInt64, mode: ScrollMode)
        async throws(ScreenPinError) -> ScrollScheduler.Update
    {
        guard let current, let measuring = engine as? any ScrollMeasuring else {
            throw ScreenPinError(.invalidInput, operation: "scrollStep")
        }
        do throws(ScreenPinError) {
            switch try await input.step(epoch: epoch, mode: mode, measuring: measuring) {
            case .frame(let frame):
                let result = try await ingest(frame, request: request, epoch: epoch, mode: mode)
                guard mode == .manual, case .observed(_, _, let reason?) = result,
                    reason == .layoutChanged || reason == .ambiguousAlignment
                else {
                    rejection = nil
                    return result
                }
                if rejection?.epoch != epoch { rejection = (epoch, .now, reason) }
                return pendingRejection(epoch: epoch, image: current)
            case .waiting: return pendingRejection(epoch: epoch, image: current)
            case .manual: return .observed(current, .manual, nil)
            case .finish(let reason): return .stop(reason)
            }
        } catch  where error.code == .resourceLimit {
            return .stop(error.operation == "pixelSize" ? .pixelLimit : .memoryLimit)
        }
    }

    private func pendingRejection(epoch: UInt64, image: CommittedImage) -> ScrollScheduler.Update {
        guard let rejection, rejection.epoch == epoch,
            ContinuousClock.now - rejection.since >= .milliseconds(350)
        else { return .ignored }
        self.rejection = nil
        return .observed(image, .manual, rejection.reason)
    }

    func ingest(_ frame: CapturedFrame, request: ScrollRequest, epoch: UInt64, mode: ScrollMode)
        async throws(ScreenPinError) -> ScrollScheduler.Update
    {
        guard frame.token == request.token, frame.streamEpoch == epoch, frame.sequence > sequence
        else {
            await raster.release(frame.image.leaseID)
            return .ignored
        }
        let update: ScrollScheduler.Update
        do throws(ScreenPinError) {
            guard !Task.isCancelled, !ended, frame.region == request.region,
                frame.image.owner == .session(request.token)
            else { throw ScreenPinError(.cancelled, operation: "scrollStaleFrame") }
            sequence = frame.sequence
            if let current {
                update = try await append(frame, to: current, mode: mode)
            } else {
                let first = try await engine.begin(frame)
                guard first.revision == 1, first.size == frame.image.size else {
                    throw ScreenPinError(.invalidInput, operation: "scrollFirstFrame")
                }
                current = first
                update = .observed(first, mode, nil)
            }
        } catch {
            await raster.release(frame.image.leaseID)
            throw error
        }
        await raster.release(frame.image.leaseID)
        return update
    }

    private func append(_ frame: CapturedFrame, to image: CommittedImage, mode: ScrollMode)
        async throws(ScreenPinError) -> ScrollScheduler.Update
    {
        let candidate = try await engine.propose(frame)
        do throws(ScreenPinError) {
            guard !Task.isCancelled else {
                throw ScreenPinError(.cancelled, operation: "scrollPropose")
            }
            guard candidate.frameSequence == frame.sequence,
                candidate.baseRevision == image.revision
            else { throw ScreenPinError(.staleRevision, operation: "scrollCandidate") }
            let outcome = try await engine.commit(candidate.id, expectedRevision: image.revision)
            switch outcome {
            case .committed(let revision, let size):
                guard image.revision < UInt64.max, revision == image.revision + 1,
                    size == candidate.projectedSize, size.width == image.size.width,
                    size.height > image.size.height
                else { throw ScreenPinError(.invalidInput, operation: "scrollCommit") }
                let committed = try CommittedImage(revision: revision, size: size)
                current = committed
                return .observed(committed, mode, nil)
            case .duplicate: return .observed(image, mode, nil)
            case .rejected(let reason): return .observed(image, mode, reason)
            }
        } catch {
            await engine.discard(candidate.id)
            throw error
        }
    }

    func preview(_ revision: UInt64, owner: LeaseOwner) async throws(ScreenPinError) -> RasterLease
    {
        guard !ended, current?.revision == revision else {
            throw ScreenPinError(.staleRevision, operation: "scrollPreview")
        }
        let lease = try await engine.preview(at: revision, owner: owner)
        guard !ended, current?.revision == revision, !Task.isCancelled, lease.owner == owner else {
            await raster.release(lease.leaseID)
            throw ScreenPinError(.staleRevision, operation: "scrollPreview")
        }
        return lease
    }

    func makeDocument() async throws(ScreenPinError) -> DocumentHandle {
        let owner = LeaseOwner.operation(OperationID())
        let result = try await engine.finalize(owner: owner)
        do throws(ScreenPinError) {
            guard result.size == current?.size, result.owner == owner else {
                throw ScreenPinError(.invalidInput, operation: "scrollFinalImage")
            }
            let handle = try await documents.create(image: result, origin: .scrollCapture)
            await raster.release(result.leaseID)
            return handle
        } catch {
            await raster.release(result.leaseID)
            throw error
        }
    }

    func end() async {
        guard !ended else { return }
        ended = true
        await engine.end()
    }
}
