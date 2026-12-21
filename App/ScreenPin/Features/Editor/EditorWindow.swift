import AppKit

@MainActor final class EditorWindow: NSWindow {
    var commands: EditorController?
    var editorContent: EditorContentView? { contentView as? EditorContentView }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if let commands, attachedSheet == nil, !(firstResponder is NSText),
            event.charactersIgnoringModifiers?.lowercased() == "z",
            modifiers == .command || modifiers == [.command, .shift]
        {
            commands.perform(modifiers.contains(.shift) ? .redo : .undo)
            return true
        }
        guard let commands, modifiers == .command, attachedSheet == nil else {
            return super.performKeyEquivalent(with: event)
        }
        let key = event.charactersIgnoringModifiers?.lowercased()
        guard let key, let command = Self.shortcuts[key] else {
            return super.performKeyEquivalent(with: event)
        }
        guard !event.isARepeat else { return true }
        if command == .copyImage, let text = firstResponder as? NSText {
            if text.selectedRange.length > 0 { text.copy(nil) }
        } else {
            commands.perform(command)
        }
        return true
    }

    private static let shortcuts: [String: ToolbarAction] = [
        "c": .copyImage, "s": .savePNG, "w": .close,
    ]
}
