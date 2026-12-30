import ScreenPinCore

@MainActor struct ScrollVerification {
    struct ResultFrame {
        let frame: CapturedFrame
        let shift: Int
        let start: UInt64
        let position: ScrollPosition
    }
    let input: ScrollLiveInput
    let request: ScrollRequest
    let target: ScrollTarget
    let epoch: UInt64

    func observe(_ measuring: any ScrollMeasuring) async throws(ScreenPinError) -> ResultFrame? {
        var retries = 0
        var round = ScrollRound(start: input.clock.nowNanos())
        while true {
            try input.check(epoch)
            if input.manualRequested { return nil }
            _ = try round.remaining(at: input.clock.nowNanos())
            try await collect(&round, measuring: measuring)
            if round.shouldVerify(at: input.clock.nowNanos()) {
                do throws(ScreenPinError) {
                    if let result = try await check(&round, measuring: measuring) { return result }
                } catch  where transient(error) && retries < 2 {
                    // Recheck the same displacement, without posting another wheel.
                    retries += 1
                    for _ in 0..<6 {
                        if input.manualRequested { return nil }
                        try await input.waitTick()
                    }
                }
            }
            try await input.waitTick()
        }
    }

    private func collect(_ round: inout ScrollRound, measuring: any ScrollMeasuring)
        async throws(ScreenPinError)
    {
        let (frame, heartbeat) = input.take()
        if let frame {
            if let estimate = try await sample(frame, measuring: measuring) {
                round.observe(estimate.shiftY, at: input.clock.nowNanos())
            }
        }
        if heartbeat != nil { round.observe(nil, at: input.clock.nowNanos()) }
    }

    private func transient(_ error: ScreenPinError) -> Bool {
        error.operation == "scrollMeasure"
            && (error.code == .layoutChanged || error.code == .ambiguousAlignment)
    }

    private func sample(_ frame: CapturedFrame, measuring: any ScrollMeasuring)
        async throws(ScreenPinError) -> StitchAlignment?
    {
        do throws(ScreenPinError) {
            let alignment = try await measuring.measure(frame)
            await input.raster.release(frame.image.leaseID)
            return alignment
        } catch {
            await input.raster.release(frame.image.leaseID)
            if transient(error) { return nil }
            throw error
        }
    }

    private func check(_ round: inout ScrollRound, measuring: any ScrollMeasuring)
        async throws(ScreenPinError) -> ResultFrame?
    {
        try input.check(epoch)
        _ = try input.scroll.position(of: target, token: request.token)
        let remaining = try round.remaining(at: input.clock.nowNanos())
        let frame = try await verify(remaining: remaining)
        do throws(ScreenPinError) {
            let alignment = try await measuring.measure(frame)
            try input.check(epoch)
            let position = try input.scroll.position(of: target, token: request.token)
            let now = input.clock.nowNanos()
            _ = try round.remaining(at: now)
            guard round.converged(alignment.shiftY, at: now) else {
                await input.raster.release(frame.image.leaseID)
                return nil
            }
            return ResultFrame(
                frame: frame,
                shift: alignment.shiftY,
                start: round.start,
                position: position
            )
        } catch {
            await input.raster.release(frame.image.leaseID)
            throw error
        }
    }

    /// Stop waiting at the round deadline even if the screenshot service returns later.
    private func verify(remaining: UInt64) async throws(ScreenPinError) -> CapturedFrame {
        let (stream, sink) = AsyncStream<Result<CapturedFrame, ScreenPinError>>.makeStream(
            bufferingPolicy: .bufferingOldest(1)
        )
        let capture = Task {
            defer { sink.finish() }
            do throws(ScreenPinError) {
                let image = try await input.frames.verifyFrame(
                    in: request.region,
                    token: request.token,
                    streamEpoch: epoch
                )
                if case .enqueued = sink.yield(.success(image)) { return }
                await input.raster.release(image.image.leaseID)
            } catch { sink.yield(.failure(error)) }
        }
        let deadline = Task {
            do { try await Task.sleep(nanoseconds: remaining) } catch { return }
            sink.finish()
        }
        defer {
            capture.cancel()
            deadline.cancel()
            sink.finish()
        }
        var iterator = stream.makeAsyncIterator()
        guard let result = await iterator.next() else {
            throw ScreenPinError(
                Task.isCancelled ? .cancelled : .timeout,
                operation: "scrollVerification"
            )
        }
        return try result.get()
    }
}
