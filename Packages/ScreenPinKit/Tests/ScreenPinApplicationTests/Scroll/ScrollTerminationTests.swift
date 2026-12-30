import Foundation
import ScreenPinCore
import Testing

@testable import ScreenPinApplication

@Test func scrollRoundIdleStillNeedsDelayAndIndependentVerification() throws {
    var round = ScrollRound(start: 10)
    round.observe(nil, at: 11)
    #expect(!round.shouldVerify(at: 200_000_009))
    #expect(round.shouldVerify(at: 200_000_010))
    let changed = round.converged(23, at: 250_000_010)
    #expect(!changed)
    round.observe(31, at: 430_000_010)
    #expect(!round.shouldVerify(at: 630_000_009))
    let stable = round.converged(31, at: 630_000_010)
    #expect(stable)
    #expect(try round.remaining(at: 1_200_000_009) == 1)
    let failure = #expect(throws: ScreenPinError.self) { try round.remaining(at: 1_200_000_010) }
    #expect(failure?.code == .timeout)
}

@Test func scrollRoundSilentStreamDefersUntilEightHundredMilliseconds() {
    var round = ScrollRound(start: 0)
    round.observe(0, at: 100_000_000)
    #expect(!round.shouldVerify(at: 799_999_999))
    #expect(round.shouldVerify(at: 800_000_000))
    let stable = round.converged(0, at: 900_000_000)
    #expect(stable)
}

@Test func scrollTerminationInitialImmobilityIsManualEvenWithAXMaximum() {
    var policy = ScrollTerminationPolicy()
    #expect(policy.record(shift: 0, height: 100, delivery: 0, status: .maximum) == .proceed)
    #expect(
        policy.record(shift: 0, height: 100, delivery: 900_000_000, status: .maximum) == .manual
    )
}

@Test func scrollTerminationRequiresThreeConsecutiveMaximumObservations() {
    var policy = ScrollTerminationPolicy()
    _ = policy.record(shift: 25, height: 100, delivery: 0, status: .unknown)
    for status in [ScrollPosition.maximum, .maximum, .belowMaximum, .maximum, .maximum] {
        #expect(policy.record(shift: 0, height: 100, delivery: 1, status: status) == .proceed)
    }
    #expect(
        policy.record(shift: 0, height: 100, delivery: 2, status: .maximum)
            == .finish(.confirmedBottom)
    )
}

@Test func scrollTerminationProbableNeedsTimeAndMovementRestartsEvidence() {
    var policy = ScrollTerminationPolicy()
    for start: UInt64 in [0, 2_000_000_000] {
        _ = policy.record(shift: 28, height: 100, delivery: start, status: .unknown)
        for delta: UInt64 in [10, 800_000_010, 1_500_000_009] {
            let action = policy.record(
                shift: 0,
                height: 100,
                delivery: start + delta,
                status: .unknown
            )
            #expect(action == .proceed)
        }
    }
    #expect(
        policy.record(shift: 0, height: 100, delivery: 3_500_000_010, status: .unknown)
            == .finish(.probableBottom)
    )
}

@Test func scrollTerminationCalibratesDistanceFromMeasuredPixels() throws {
    var policy = ScrollTerminationPolicy()
    let region = try ScrollFixture().request.region
    #expect(policy.distance(for: region) == 0.7)
    _ = policy.record(shift: 1, height: 100, delivery: 0, status: .unknown)
    #expect(policy.distance(for: region) == 1)
    _ = policy.record(shift: 50, height: 100, delivery: 1, status: .unknown)
    #expect(policy.distance(for: region) == 0.7)
}

@Test func scrollTerminationPauseDoesNotConsumeActiveDuration() {
    let clock = TestMonotonicClock()
    var timer = ScrollElapsedTime(clock: clock)
    timer.start { Issue.record("Early timeout") }
    clock.set(50_000_000_000)
    timer.pause()
    clock.set(450_000_000_000)
    #expect(timer.nanos == 50_000_000_000)
    timer.start { Issue.record("Early timeout") }
    clock.set(520_000_000_000)
    #expect(timer.nanos == ScrollTerminationPolicy.activeLimit)
    timer.pause()
}

@Test func scrollStallAfterMotionFallsBackWithoutClaimingBottom() {
    var policy = ScrollTerminationPolicy()
    for start: UInt64 in [0, 2_000_000_000] {
        _ = policy.record(shift: 15, height: 100, delivery: start, status: .belowMaximum)
        for delta: UInt64 in [1, 700_000_000, 1_500_000_000] {
            #expect(
                policy.record(shift: 0, height: 100, delivery: start + delta, status: .belowMaximum)
                    == .proceed
            )
        }
    }
    #expect(
        policy.record(shift: 0, height: 100, delivery: 3_500_000_001, status: .belowMaximum)
            == .manual
    )
}

@Test func scrollStallWithConflictingPositionsStopsAutomaticInput() {
    var policy = ScrollTerminationPolicy()
    _ = policy.record(shift: 8, height: 100, delivery: 0, status: .unknown)
    #expect(policy.record(shift: 0, height: 100, delivery: 1, status: .maximum) == .proceed)
    #expect(
        policy.record(shift: 0, height: 100, delivery: 800_000_001, status: .belowMaximum)
            == .proceed
    )
    #expect(
        policy.record(shift: 0, height: 100, delivery: 1_600_000_001, status: .unknown) == .manual
    )
}
