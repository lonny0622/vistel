import CoreGraphics
import Dispatch
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging

@MainActor private final class StreamEpoch {
    let request: ScrollRequest
    let number: UInt64
    let owner = LeaseOwner.operation(OperationID())
    let samples = AsyncStream<ScreenSample>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let sink: AsyncStream<FrameObservation>.Continuation
    var pending: [LeaseID: CapturedFrame] = [:]
    var opening: Task<Result<Void, ScreenPinError>, Never>?
    var pump: Task<Void, Never>?
    var stopping: Task<Void, Never>?

    init(_ request: ScrollRequest, number: UInt64, sink: AsyncStream<FrameObservation>.Continuation)
    {
        self.request = request
        self.number = number
        self.sink = sink
    }

    func shutdown(driver: any StreamDriver, images: ImagePipeline) async {
        opening?.cancel()
        pump?.cancel()
        _ = await opening?.value
        await driver.stop()
        samples.continuation.finish()
        await pump?.value
        sink.finish()
        await images.releaseAll(owner: owner)
    }

    func matches(_ token: SessionToken, epoch: UInt64) -> Bool {
        request.token == token && number == epoch
    }
}

/// One source per session. Each open epoch owns all unacknowledged output leases.
@MainActor public final class ScreenStreamSource: FrameStreamPort {
    private let images: ImagePipeline
    private let driver: any StreamDriver
    private var active: StreamEpoch?
    private var session: SessionToken?
    private var lastEpoch: UInt64 = 0
    private var sequence: UInt64 = 0

    init(images: ImagePipeline, driver: any StreamDriver) {
        self.images = images
        self.driver = driver
    }

    isolated deinit {
        guard let active, active.stopping == nil else { return }
        Task { @MainActor [driver, images] in await active.shutdown(driver: driver, images: images)
        }
    }

    public func validate(_ region: CaptureRegion) throws(ScreenPinError) {
        try driver.validate(region)
    }

    public func startFrames(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        async throws(ScreenPinError) -> AsyncStream<FrameObservation>
    {
        guard active == nil else { throw ScreenPinError(.busy, operation: "startFrames") }
        guard streamEpoch > lastEpoch, session == nil || session == token else { throw stale() }
        guard !Task.isCancelled else { throw cancelled() }
        let pair = AsyncStream<FrameObservation>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let request = ScrollRequest(token: token, region: region, mode: .manual)
        let epoch = StreamEpoch(request, number: streamEpoch, sink: pair.continuation)
        active = epoch
        lastEpoch = streamEpoch
        session = token
        pair.continuation.onTermination = { [weak self] _ in
            Task { await self?.stopFrames(token, streamEpoch: streamEpoch) }
        }
        let opening = Task<Result<Void, ScreenPinError>, Never> { [driver] in
            do throws(ScreenPinError) {
                try await driver.start(region, sink: epoch.samples.continuation)
                return .success(())
            } catch { return .failure(error) }
        }
        epoch.opening = opening
        let result = await withTaskCancellationHandler {
            await opening.value
        } onCancel: {
            opening.cancel()
        }
        epoch.opening = nil
        guard case .success = result, active === epoch, epoch.stopping == nil, !Task.isCancelled
        else {
            await stopFrames(token, streamEpoch: streamEpoch)
            if case .failure(let error) = result { throw error }
            throw cancelled()
        }
        startPump(epoch)
        return pair.stream
    }

    private func startPump(_ epoch: StreamEpoch) {
        epoch.pump = Task { [weak self] in
            defer { epoch.sink.finish() }
            for await sample in epoch.samples.stream {
                guard let self, !Task.isCancelled else { return }
                do throws(ScreenPinError) {
                    let value = try await self.convert(sample, epoch: epoch)
                    await self.send(value, epoch: epoch)
                } catch {
                    if !Task.isCancelled { await self.send(.interrupted(error), epoch: epoch) }
                    return
                }
            }
        }
    }

    private func convert(_ sample: ScreenSample, epoch: StreamEpoch) async throws(ScreenPinError)
        -> FrameObservation
    {
        try driver.validate(epoch.request.region)
        let heartbeat = try stamp(for: epoch, time: sample.time)
        switch sample.content {
        case .idle: return .idle(heartbeat)
        case .pixels(let image):
            let frame = try await store(image, stamp: heartbeat, epoch: epoch, owner: epoch.owner)
            return .pixels(frame)
        case .interrupted(let error): throw error
        }
    }

    private func send(_ value: FrameObservation, epoch: StreamEpoch) async {
        if case .pixels(let frame) = value { epoch.pending[frame.image.leaseID] = frame }
        switch epoch.sink.yield(value) {
        case .enqueued: break
        case .dropped(let dropped): await release(dropped, epoch: epoch)
        case .terminated: await release(value, epoch: epoch)
        @unknown default: await release(value, epoch: epoch)
        }
    }

    private func release(_ value: FrameObservation, epoch: StreamEpoch) async {
        if case .pixels(let frame) = value {
            epoch.pending[frame.image.leaseID] = nil
            await images.release(frame.image.leaseID)
        }
    }

    /// Consume a single epoch lease. A stop that wins the race invalidates this handoff.
    public func accept(_ frame: CapturedFrame) async throws(ScreenPinError) -> CapturedFrame {
        guard let epoch = active, epoch.matches(frame.token, epoch: frame.streamEpoch),
            epoch.pending[frame.image.leaseID] == frame, epoch.stopping == nil
        else { throw stale() }
        epoch.pending[frame.image.leaseID] = nil
        let lease: RasterLease
        do {
            lease = try await images.retain(frame.image.leaseID, owner: .session(frame.token))
        } catch {
            await images.release(frame.image.leaseID)
            throw error
        }
        await images.release(frame.image.leaseID)
        return try await transfer(lease, stamp: frame.stamp, epoch: epoch)
    }

    public func verifyFrame(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        async throws(ScreenPinError) -> CapturedFrame
    {
        guard let epoch = active, epoch.matches(token, epoch: streamEpoch),
            epoch.request.region == region, epoch.stopping == nil
        else { throw stale() }
        let image = try await driver.verify(region)
        let heartbeat = try stamp(for: epoch, time: DispatchTime.now().uptimeNanoseconds)
        return try await store(image, stamp: heartbeat, epoch: epoch, owner: .session(token))
    }

    private func store(
        _ image: CGImage,
        stamp: FrameHeartbeat,
        epoch: StreamEpoch,
        owner: LeaseOwner
    ) async throws(ScreenPinError) -> CapturedFrame {
        let region = epoch.request.region
        guard Double(image.width) == region.pixels.width,
            Double(image.height) == region.pixels.height
        else { throw ScreenPinError(.displayChanged, operation: "frameDimensions") }
        let lease = try await images.importImage(image, owner: owner)
        return try await transfer(lease, stamp: stamp, epoch: epoch)
    }

    private func transfer(_ lease: RasterLease, stamp: FrameHeartbeat, epoch: StreamEpoch)
        async throws(ScreenPinError) -> CapturedFrame
    {
        do throws(ScreenPinError) {
            guard active === epoch, epoch.stopping == nil, !Task.isCancelled else {
                throw cancelled()
            }
            return try CapturedFrame(stamp: stamp, region: epoch.request.region, image: lease)
        } catch {
            await images.release(lease.leaseID)
            throw error
        }
    }

    private func stamp(for epoch: StreamEpoch, time: UInt64) throws(ScreenPinError)
        -> FrameHeartbeat
    {
        guard active === epoch, epoch.stopping == nil, !Task.isCancelled else { throw cancelled() }
        guard sequence < UInt64.max else {
            throw ScreenPinError(.resourceLimit, operation: "frameSequence")
        }
        sequence += 1
        return try FrameHeartbeat(
            request: epoch.request,
            sequence: sequence,
            monotonicNanos: time,
            streamEpoch: epoch.number
        )
    }

    public func stopFrames(_ token: SessionToken, streamEpoch: UInt64) async {
        guard let epoch = active, epoch.matches(token, epoch: streamEpoch) else { return }
        if let stopping = epoch.stopping {
            await stopping.value
            return
        }
        let stopping = Task {
            await epoch.shutdown(driver: driver, images: images)
            active = nil
        }
        epoch.stopping = stopping
        await stopping.value
    }

    private func stale() -> ScreenPinError {
        ScreenPinError(.staleRevision, operation: "streamEpoch")
    }
    private func cancelled() -> ScreenPinError {
        ScreenPinError(.cancelled, operation: "streamEpoch")
    }
}
