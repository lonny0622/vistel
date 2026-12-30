import AppKit
import Foundation

/// Treats workspace changes as reasons to cancel a capture session.
@MainActor public final class WorkspaceStateObserver {
    public enum Interruption: String, Sendable {
        case workspaceChanged
        case sessionInactive
        case displaysAsleep
        case screenLocked
    }

    private let workspace: NotificationCenter
    private let distributed: NotificationCenter
    private var subscriptions: [(NotificationCenter, NSObjectProtocol)] = []
    private var generation: UUID?

    public convenience init() {
        self.init(
            workspace: NSWorkspace.shared.notificationCenter,
            distributed: DistributedNotificationCenter.default()
        )
    }

    init(workspace: NotificationCenter, distributed: NotificationCenter) {
        self.workspace = workspace
        self.distributed = distributed
    }

    public func start(onInterruption: @escaping @MainActor @Sendable (Interruption) -> Void) {
        guard generation == nil else { return }
        generation = UUID()
        observe(
            workspace,
            NSWorkspace.activeSpaceDidChangeNotification,
            .workspaceChanged,
            onInterruption
        )
        observe(
            workspace,
            NSWorkspace.sessionDidResignActiveNotification,
            .sessionInactive,
            onInterruption
        )
        observe(workspace, NSWorkspace.screensDidSleepNotification, .displaysAsleep, onInterruption)
        // The distributed signal is an extra cancellation hint, never an authorization or unlock signal.
        observe(
            distributed,
            Notification.Name("com.apple.screenIsLocked"),
            .screenLocked,
            onInterruption
        )
    }

    isolated deinit { stop() }

    public func stop() {
        generation = nil
        for (center, subscription) in subscriptions { center.removeObserver(subscription) }
        subscriptions.removeAll()
    }

    private func observe(
        _ center: NotificationCenter,
        _ name: Notification.Name,
        _ event: Interruption,
        _ handle: @escaping @MainActor @Sendable (Interruption) -> Void
    ) {
        guard let generation else { return }
        let subscription = center.addObserver(forName: name, object: nil, queue: nil) {
            [weak self] _ in
            Task { @MainActor [weak self] in
                guard self?.generation == generation else { return }
                handle(event)
            }
        }
        subscriptions.append((center, subscription))
    }
}
