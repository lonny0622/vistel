import ScreenPinCore

/// One engine per session. begin/propose retain any pixels needed beyond the call.
public protocol StitchPort: Sendable {
    func begin(_ frame: CapturedFrame) async throws(ScreenPinError) -> CommittedImage
    func propose(_ frame: CapturedFrame) async throws(ScreenPinError) -> StitchCandidate
    func commit(_ candidate: CandidateID, expectedRevision: UInt64?) async throws(ScreenPinError)
        -> StitchOutcome
    func discard(_ candidate: CandidateID) async
    func preview(at revision: UInt64, owner: LeaseOwner) async throws(ScreenPinError) -> RasterLease
    func finalize(owner: LeaseOwner) async throws(ScreenPinError) -> RasterLease
    func end() async
}

/// Measures without proposing, committing or retaining the borrowed input past the call.
public protocol ScrollMeasuring: Sendable {
    func measure(_ frame: CapturedFrame) async throws(ScreenPinError) -> StitchAlignment
}
