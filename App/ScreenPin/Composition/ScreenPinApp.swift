import AppKit
import ScreenPinMacPlatform

@main @MainActor struct ScreenPinApp {
    static func main() {
        let application = NSApplication.shared
        guard let identifier = Bundle.main.bundleIdentifier else { return }
        #if SNAPRILL_DEVELOPMENT
            if identifier == "local.snaprill.screenpin.development",
                CommandLine.arguments.dropFirst().contains("--check-screen-recording")
            {
                let allowed = PermissionService().screenRecordingAllowed
                print("screen_recording_allowed=\(allowed)")
                return
            }
            if identifier == "local.snaprill.screenpin.development",
                CommandLine.arguments.dropFirst().contains("--check-scroll-access")
            {
                let service = PermissionService()
                print("accessibility_allowed=\(service.accessibilityAllowed)")
                print("directed_events_allowed=\(service.directedEventsAllowed)")
                return
            }
        #endif
        let lockURL = FileManager.default.temporaryDirectory.appendingPathComponent(
            "\(identifier).lock"
        )
        do {
            guard let lock = try ApplicationInstanceLock(url: lockURL) else {
                let ownPID = ProcessInfo.processInfo.processIdentifier
                NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first {
                    $0.processIdentifier != ownPID
                }?.activate(options: [])
                return
            }
            let delegate = AppDelegate()
            application.delegate = delegate
            withExtendedLifetime((lock, delegate)) { application.run() }
        } catch { NSLog("Snaprill could not obtain its application instance lock") }
    }
}
