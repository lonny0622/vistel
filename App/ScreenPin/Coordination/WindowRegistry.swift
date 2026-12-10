import AppKit
import ScreenPinCore

@MainActor final class WindowRegistry {
    enum Owner: Equatable {
        case application
        case session(SessionID)
        case document(DocumentID)
    }

    private struct Entry {
        let window: NSWindow
        let owner: Owner
    }

    private var entries: [ObjectIdentifier: Entry] = [:]
    var count: Int { entries.count }

    func register(_ window: NSWindow, owner: Owner) {
        entries[ObjectIdentifier(window)] = Entry(window: window, owner: owner)
    }

    func remove(_ window: NSWindow) { entries.removeValue(forKey: ObjectIdentifier(window)) }

    func windows(ownedBy owner: Owner) -> [NSWindow] {
        entries.values.filter { $0.owner == owner }.map(\.window)
    }

    func close(ownedBy owner: Owner) {
        for window in windows(ownedBy: owner) {
            remove(window)
            window.close()
        }
    }

    var foremostDocument: NSWindow? {
        NSApplication.shared.orderedWindows.first { window in
            guard window.isVisible, let entry = entries[ObjectIdentifier(window)] else {
                return false
            }
            if case .document = entry.owner { return true }
            return false
        }
    }
}
