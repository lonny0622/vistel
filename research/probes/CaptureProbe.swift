import AppKit
import ApplicationServices

struct CaptureProbeFailure: LocalizedError {
    let errorDescription: String?

    init(_ message: String) { errorDescription = message }
}

@MainActor struct CaptureProbeDisplay: Equatable {
    let id: CGDirectDisplayID
    let frame: CGRect
    let scale: CGFloat

    var localBounds: CGRect { CGRect(origin: .zero, size: frame.size) }

    static var current: [Self] {
        NSScreen.screens.compactMap { screen in
            guard
                let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                    as? NSNumber
            else { return nil }
            return Self(
                id: number.uint32Value,
                frame: screen.frame,
                scale: screen.backingScaleFactor
            )
        }
    }

    static func select(_ identifier: String) throws -> Self {
        guard let id = CGDirectDisplayID(identifier), CGDisplayIsActive(id) != 0,
            let display = current.first(where: { $0.id == id })
        else { throw CaptureProbeFailure("The requested display is not available in this session") }
        return display
    }

    func checkCurrent() throws {
        guard Self.current.contains(self) else {
            throw CaptureProbeFailure(
                "The selected display geometry or scale changed during the probe"
            )
        }
    }
}

@main @MainActor struct CaptureProbe {
    static let probeBundleID = "local.snaprill.research.capture"
    static let fixtureBundleID = "local.snaprill.research.capture-fixture"

    static func main() {
        do { try dispatch(Array(CommandLine.arguments.dropFirst())) } catch let failure
            as CaptureProbeFailure
        {
            print("failure=\(failure.localizedDescription)")
            exit(EXIT_FAILURE)
        } catch {
            let diagnostic = error as NSError
            print("failure_domain=\(diagnostic.domain) failure_code=\(diagnostic.code)")
            exit(EXIT_FAILURE)
        }
    }

    private static func dispatch(_ arguments: [String]) throws {
        switch arguments.first {
        case "--status" where arguments.count == 1: reportStatus()
        case "--focus", "--focus-desktop-trial", "--focus-fixture", "--focus-trial-fixture":
            try dispatchFocus(arguments)
        case "--scroll-evidence", "--live-text-evidence", "--chrome-evidence":
            try dispatchEvidence(arguments)
        case "--capture"
        where arguments.count == 2 && Bundle.main.bundleIdentifier == probeBundleID:
            guard reportStatus() else {
                throw CaptureProbeFailure("Screen Recording is unavailable")
            }
            runCapture(on: try CaptureProbeDisplay.select(arguments[1]))
        case "--fixture"
        where arguments.count == 3 && Bundle.main.bundleIdentifier == fixtureBundleID:
            let display = try CaptureProbeDisplay.select(arguments[1])
            let application = NSApplication.shared
            application.setActivationPolicy(.accessory)
            let fixture = CaptureFixture(display: display, token: arguments[2])
            withExtendedLifetime(fixture) { application.run() }
        default:
            throw CaptureProbeFailure(
                "Expected a status, capture, focus, or evidence command in the research bundle"
            )
        }
    }

    private static func dispatchEvidence(_ arguments: [String]) throws {
        guard arguments.count == 2, Bundle.main.bundleIdentifier == probeBundleID else {
            throw CaptureProbeFailure("Evidence mode requires a directory and the probe bundle")
        }
        let directory = URL(fileURLWithPath: arguments[1], isDirectory: true)
        switch arguments[0] {
        case "--scroll-evidence": try ScrollEvidenceProbe.launch(directory: directory)
        case "--live-text-evidence": try LiveTextEvidenceProbe.launch(directory: directory)
        case "--chrome-evidence": try ChromeEvidenceProbe.launch(directory: directory)
        default: throw CaptureProbeFailure("Unknown evidence command")
        }
    }

    private static func dispatchFocus(_ arguments: [String]) throws {
        guard arguments.count == 2 else { throw CaptureProbeFailure("Expected a focus log path") }
        let mode = arguments[0]
        let fixture = mode == "--focus-fixture" || mode == "--focus-trial-fixture"
        let identity = fixture ? fixtureBundleID : probeBundleID
        guard Bundle.main.bundleIdentifier == identity else {
            throw CaptureProbeFailure("Focus mode requires its matching research bundle")
        }
        if fixture {
            let logURL = URL(fileURLWithPath: arguments[1])
            try FocusProbeFixture.launch(logURL: logURL, activate: mode == "--focus-trial-fixture")
        } else {
            let directory = URL(fileURLWithPath: arguments[1], isDirectory: true)
            try FocusProbe.launch(
                directory: directory,
                desktopTrial: mode == "--focus-desktop-trial"
            )
        }
    }

    @discardableResult private static func reportStatus() -> Bool {
        let screenRecording = CGPreflightScreenCaptureAccess()
        print("bundle_id=\(Bundle.main.bundleIdentifier ?? "none")")
        print("screen_recording=\(screenRecording) accessibility=\(AXIsProcessTrusted())")
        logDisplayStatus()
        return screenRecording
    }

    private static func logDisplayStatus() {
        var count: UInt32 = 0
        let countResult = CGGetActiveDisplayList(0, nil, &count)
        guard countResult == .success, count > 0 else {
            print("active_displays=\(count) display_query_code=\(countResult.rawValue)")
            return
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let result = CGGetActiveDisplayList(count, &displays, &count)
        guard result == .success else {
            print("display_query_code=\(result.rawValue)")
            return
        }
        print("active_displays=\(count)")
        for id in displays.prefix(Int(count)) {
            let mode = CGDisplayCopyDisplayMode(id)
            print(
                "display_id=\(id) quartz_points=\(CGDisplayBounds(id)) mode_pixels=\(mode?.pixelWidth ?? 0)x\(mode?.pixelHeight ?? 0)"
            )
        }
    }

    private static func runCapture(on display: CaptureProbeDisplay) {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                try await CaptureProbeRun(display: display).run()
                print("capture_probe=passed")
                exit(EXIT_SUCCESS)
            } catch let failure as CaptureProbeFailure {
                print("failure=\(failure.localizedDescription)")
            } catch {
                let diagnostic = error as NSError
                print("failure_domain=\(diagnostic.domain) failure_code=\(diagnostic.code)")
            }
            exit(EXIT_FAILURE)
        }
        application.run()
    }
}
