import Foundation
import ScreenPinCore

/// An expired UI waiter never frees the physical slot. Only the returning SDK task does.
@MainActor public final class ImageAnalysisQueue {
    public static let shared = ImageAnalysisQueue()
    public typealias Work = @MainActor () async throws(ScreenPinError) -> LiveTextResult
    private typealias Outcome = Result<LiveTextResult, ScreenPinError>

    private final class Request {
        let id: UUID
        var waiter: CheckedContinuation<Outcome, Never>?
        var worker: Task<Void, Never>?
        var timer: Task<Void, Never>?

        init(id: UUID, waiter: CheckedContinuation<Outcome, Never>) {
            self.id = id
            self.waiter = waiter
        }
    }

    private var running: Request?
    private let timeout: Duration
    public var isBusy: Bool { running != nil }

    public init(timeout: Duration = Limits.analysisTimeout) { self.timeout = timeout }

    public func analyze(_ work: @escaping Work) async throws(ScreenPinError) -> LiveTextResult {
        guard running == nil else {
            throw ScreenPinError(.busy, operation: "analyzeImage", retryable: true)
        }
        let id = UUID()
        let outcome: Outcome = await withTaskCancellationHandler {
            await withCheckedContinuation { waiter in
                if Task.isCancelled {
                    waiter.resume(
                        returning: .failure(ScreenPinError(.cancelled, operation: "analyzeImage"))
                    )
                    return
                }
                start(Request(id: id, waiter: waiter), work: work)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.interrupt(id, code: .cancelled) }
        }
        if Task.isCancelled { throw ScreenPinError(.cancelled, operation: "analyzeImage") }
        return try outcome.get()
    }

    private func start(_ request: Request, work: @escaping Work) {
        running = request
        let id = request.id
        request.timer = Task { @MainActor [weak self, timeout] in
            do { try await Task.sleep(for: timeout) } catch { return }
            self?.interrupt(id, code: .timeout)
        }
        request.worker = Task { @MainActor in
            let result: Outcome
            do throws(ScreenPinError) { result = .success(try await work()) } catch {
                result = .failure(error)
            }
            guard running?.id == id else { return }
            running?.timer?.cancel()
            let waiter = running?.waiter
            running = nil
            waiter?.resume(returning: result)
        }
    }

    private func interrupt(_ id: UUID, code: ErrorCode) {
        guard let running, running.id == id, let waiter = running.waiter else { return }
        running.waiter = nil
        running.timer?.cancel()
        running.worker?.cancel()
        waiter.resume(
            returning: .failure(
                ScreenPinError(code, operation: "analyzeImage", retryable: code == .timeout)
            )
        )
    }
}
