import VistelCore

public enum ScrollPosition: Equatable, Sendable { case unknown, belowMaximum, maximum }

@MainActor public protocol ScrollPort: Sendable {
    func resolveScrollTarget(for region: CaptureRegion, token: SessionToken)
        async throws(VistelError) -> ScrollTarget?
    func position(of target: ScrollTarget, token: SessionToken) throws(VistelError)
        -> ScrollPosition
    func releaseTarget(_ id: ScrollTargetToken) async
    func scrollOnce(target: ScrollTarget, distance: Double, token: SessionToken)
        async throws(VistelError)
}

extension ScrollPort {
    /// A failed driver must never be retried with another input channel in the same step.
    public func attemptScroll(target: ScrollTarget, distance: Double, token: SessionToken)
        async throws(VistelError) -> ScrollMode
    {
        do throws(VistelError) {
            try await scrollOnce(target: target, distance: distance, token: token)
            return .automatic
        } catch  where error.code == .unsupported {
            await releaseTarget(target.id)
            return .manual
        }
    }
}
