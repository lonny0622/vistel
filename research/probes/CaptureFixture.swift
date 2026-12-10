import AppKit

@MainActor final class CaptureFixture: NSObject {
    static let changePhase = Notification.Name(
        "local.snaprill.research.capture-fixture.change-phase"
    )

    private let window: NSPanel
    private let pattern: FixturePatternView

    init(display: CaptureProbeDisplay, token: String) {
        window = NSPanel(
            contentRect: display.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        pattern = FixturePatternView(frame: display.localBounds)
        super.init()
        window.contentView = pattern
        window.level = .screenSaver
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(changePattern),
            name: Self.changePhase,
            object: token
        )
        scheduleExit()
    }

    @objc private func changePattern(_ notification: Notification) {
        pattern.phase = 1
        pattern.display()
    }

    private func scheduleExit() {
        // The fixture has its own exit deadline if the coordinating probe is interrupted.
        Task { @MainActor in
            do { try await Task.sleep(for: .seconds(25)) } catch { return }
            NSApplication.shared.terminate(nil)
        }
    }
}

@MainActor private final class FixturePatternView: NSView {
    var phase = 0
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let cellWidth = bounds.width / CGFloat(CaptureProbePixels.gridSize)
        let cellHeight = bounds.height / CGFloat(CaptureProbePixels.gridSize)
        for row in 0..<CaptureProbePixels.gridSize {
            for column in 0..<CaptureProbePixels.gridSize {
                let point = CGPoint(
                    x: (CGFloat(column) + 0.5) * cellWidth,
                    y: (CGFloat(row) + 0.5) * cellHeight
                )
                CaptureProbePixels.expectedColor(at: point, in: bounds, phase: phase).appKitColor
                    .setFill()
                NSBezierPath(
                    rect: CGRect(
                        x: CGFloat(column) * cellWidth,
                        y: CGFloat(row) * cellHeight,
                        width: cellWidth,
                        height: cellHeight
                    )
                ).fill()
            }
        }
    }
}
