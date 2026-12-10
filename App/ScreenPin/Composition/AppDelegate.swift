import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = StatusItemController()

    func applicationDidFinishLaunching(_ notification: Notification) { statusItem.install() }

    func applicationWillTerminate(_ notification: Notification) { statusItem.remove() }
}
