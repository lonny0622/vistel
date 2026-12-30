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

@MainActor private final class ObserverProbe { var events = 0 }

@MainActor @Test func workspaceObserverReleasesCallbacksWithoutExplicitStop() async {
    let workspace = NotificationCenter()
    let signals = NotificationCenter()
    var observer: WorkspaceStateObserver? = WorkspaceStateObserver(
        workspace: workspace,
        distributed: signals
    )
    var probe: ObserverProbe? = ObserverProbe()
    let released = { [weak probe] in probe == nil }
    for _ in 0..<100 {
        observer?.start { [probe] _ in probe?.events += 1 }
        observer?.stop()
    }
    observer?.start { [probe] _ in probe?.events += 1 }
    probe = nil
    #expect(!released())
    observer = nil
    let deadline = ContinuousClock.now + .seconds(1)
    while !released(), ContinuousClock.now < deadline { await Task.yield() }
    #expect(released())
    workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
}
