import AppKit
import Foundation
import Testing

@testable import ScreenPinMacPlatform

@MainActor @Test(.timeLimit(.minutes(1)))
func workspaceObserverDiscardsNotificationsFromStoppedGeneration() async {
    let workspace = NotificationCenter()
    let lockSignals = NotificationCenter()
    let observer = WorkspaceStateObserver(workspace: workspace, distributed: lockSignals)
    let (events, sink) = AsyncStream<WorkspaceStateObserver.Interruption>.makeStream()
    defer {
        observer.stop()
        sink.finish()
    }
    observer.start { _ = sink.yield($0) }
    var next = events.makeAsyncIterator()
    lockSignals.post(name: Notification.Name("com.apple.screenIsLocked"), object: nil)
    #expect(await next.next() == .screenLocked)
    workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    observer.stop()
    observer.start { _ = sink.yield($0) }
    workspace.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
    #expect(await next.next() == .sessionInactive)
}
