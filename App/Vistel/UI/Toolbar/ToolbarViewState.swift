import AppKit

struct ToolbarViewState {
    var selected = ToolbarAction.select
    var pinned: Bool?
    var scrollAvailable = false
    var canUndo = false
    var canRedo = false

    func isSelected(_ action: ToolbarAction) -> Bool {
        if action == .pin { return pinned == true }
        return action == selected
    }

    func title(_ action: ToolbarAction) -> String {
        action == .pin && pinned != nil ? "置顶" : action.label
    }

    func unavailable(_ action: ToolbarAction) -> String? {
        switch action {
        case .scrollCapture where !scrollAvailable: "当前画面无法继续截长图"
        case .undo where !canUndo: "暂无可撤销的操作"
        case .redo where !canRedo: "暂无可重做的操作"
        default: nil
        }
    }

    func help(_ action: ToolbarAction) -> String {
        let name = title(action)
        if let reason = unavailable(action) { return name + " · " + reason }
        if let key = Self.keys[action] { return name + " (" + key.uppercased() + ")" }
        return name
    }

    static let keys: [ToolbarAction: String] = [
        .select: "v", .pan: "h", .rectangle: "r", .ellipse: "e", .line: "l", .arrow: "a", .pen: "p",
        .highlighter: "b", .number: "n", .text: "t", .mosaic: "m", .crop: "x", .zoomOut: "-",
        .zoomIn: "=", .fit: "0", .ocr: "o", .scrollCapture: "s", .actualSize: "1", .pin: "i",
        .saveJPEG: "j", .copyImage: "⌘c", .savePNG: "⌘s", .close: "⌘w", .undo: "⌘z", .redo: "⇧⌘z",
    ]

    static func shortcut(_ event: NSEvent) -> ToolbarAction? {
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return nil }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let prefix: String
        switch flags {
        case []: prefix = ""
        case .command: prefix = "⌘"
        case [.command, .shift]: prefix = "⇧⌘"
        case .shift where key == "+": return .zoomIn
        default: return nil
        }
        return keys.first { $0.value == prefix + key }?.key
    }
}
