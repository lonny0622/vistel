import Foundation
import ScreenCaptureKit

@MainActor struct ScrollEvidenceVerification {
    let target: FocusProbeTarget
    let filter: SCContentFilter
    let configuration: SCStreamConfiguration
    let journal: ScrollEvidenceJournal

    private let settle: UInt64 = 200_000_000
    private let noPixels: UInt64 = 800_000_000
    private let deadline: UInt64 = 1_200_000_000

    func run() async throws {
        let observedIdle = try await waitForIdle()
        let initial = try await image(label: "top")
        guard let start = target.verticalScrollValue(), start < 0.1 else {
            throw CaptureProbeFailure("The synthetic page did not start near the top")
        }
        journal.record("top_native_idle=\(observedIdle) ax_position=\(start) verdict=not_bottom")

        let moved = try await verify(position: 0.25, label: "moved")
        guard moved != initial, journal.distinctPixels > 0 else {
            throw CaptureProbeFailure("Expected both live pixels and an independent changed frame")
        }
        let bottom = try await verify(position: 1, label: "bottom-arrival")
        guard moved != bottom else {
            throw CaptureProbeFailure("Bottom did not show a new page region")
        }
        try await confirmBottom(against: bottom)
    }

    private func confirmBottom(against expected: String) async throws {
        for sequence in 1...3 {
            let observed = try await verify(position: 1, label: "bottom-verify-\(sequence)")
            guard observed == expected, let value = target.verticalScrollValue(), value >= 0.999
            else {
                throw CaptureProbeFailure(
                    "Bottom observation lacks matching pixels or the AX maximum"
                )
            }
            journal.record("bottom_zero_displacement=\(sequence) ax_maximum=true")
        }
        journal.record("verdict=confirmed_bottom independent_zero_displacements=3")
    }

    private func waitForIdle() async throws -> Bool {
        let clock = ContinuousClock()
        let limit = clock.now + .milliseconds(1_100)
        repeat {
            try checkTarget()
            if journal.idleCount > 0 { return true }
            try await Task.sleep(for: .milliseconds(30))
        } while clock.now < limit
        journal.record(
            "native_idle_missing_in_static_window=true complete_frames=\(journal.completeCount)"
        )
        return false
    }

    private func verify(position: Double, label: String) async throws -> String {
        guard target.setScrollPosition(position) else {
            throw CaptureProbeFailure("The owned fixture did not accept its AX scroll position")
        }
        let sent = DispatchTime.now().uptimeNanoseconds
        guard ready(at: sent, sent: sent) == nil else {
            throw CaptureProbeFailure("Zero displacement became eligible before the settle floor")
        }
        journal.record(
            "scroll=\(label) requested_ax=\(position) sent_ns=\(sent) early_zero_rejected=true"
        )
        while DispatchTime.now().uptimeNanoseconds - sent < deadline {
            try checkTarget()
            let now = DispatchTime.now().uptimeNanoseconds
            if let gate = ready(at: now, sent: sent) {
                let digest = try await image(label: label)
                try checkTarget()
                let after = DispatchTime.now().uptimeNanoseconds
                guard after - sent <= deadline else { break }
                if journal.lastPixelChange <= gate.quiet {
                    journal.record(
                        "independent=\(label) elapsed_ms=\((after - sent) / 1_000_000) quiet_ms=\((now - gate.quiet) / 1_000_000) trigger=\(gate.trigger)"
                    )
                    return digest
                }
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw CaptureProbeFailure(
            "No stable independent verification within the 1.2-second round: \(label)"
        )
    }

    private func ready(at now: UInt64, sent: UInt64) -> (quiet: UInt64, trigger: String)? {
        let quiet = max(sent, journal.lastPixelChange)
        guard now >= quiet + settle else { return nil }
        if journal.lastIdle >= quiet { return (quiet, "idle") }
        if now >= quiet + noPixels { return (quiet, "no_distinct_pixels") }
        return nil
    }

    private func checkTarget() throws {
        guard target.isFrontmost, target.agreesWithDesktop, FocusProbeDesktopTrial.desktopIsUnlocked
        else {
            throw CaptureProbeFailure("The controlled scroll target changed during verification")
        }
        if let failure = journal.failure { throw CaptureProbeFailure(failure) }
        if journal.interruptedAt != 0 {
            throw CaptureProbeFailure("The frame stream stopped during verification")
        }
    }

    private func image(label: String) async throws -> String {
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
        let digest = try ScrollEvidenceImage.fingerprint(image)
        try journal.save(image, named: "independent-\(label).png")
        journal.record("independent_frame=\(label) body_sha256=\(digest)")
        return digest
    }
}
