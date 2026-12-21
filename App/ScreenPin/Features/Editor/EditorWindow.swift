import AppKit

@MainActor class EditorWindow: NSWindow {
    var commands: EditorController?
    var editorContent: EditorContentView? { contentView as? EditorContentView }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if attachedSheet == nil, editorContent?.canvas.ocr?.commands?.handle(event) == true {
            return true
        }
        guard let commands, attachedSheet == nil, let command = ToolbarViewState.shortcut(event)
        else { return super.performKeyEquivalent(with: event) }
        if let text = firstResponder as? NSText {
            if command == .copyImage {
                if !event.isARepeat, text.selectedRange.length > 0 { text.copy(nil) }
                return true
            }
            if command != .savePNG && command != .close {
                return super.performKeyEquivalent(with: event)
            }
        }
        guard editorContent?.toolbar.isEnabled(command) == true else { return true }
        if !event.isARepeat { commands.perform(command) }
        return true
    }
}
