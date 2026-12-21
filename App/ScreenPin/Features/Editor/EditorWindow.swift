import AppKit

@MainActor class EditorWindow: NSWindow {
    var commands: EditorController?
    var editorContent: EditorContentView? { contentView as? EditorContentView }

    override func resignKey() {
        editorContent?.canvas.ocr?.stopDrag()
        super.resignKey()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53, attachedSheet == nil,
            editorContent?.canvas.router.mode == .ocr
        {
            if !event.isARepeat { commands?.ocr?.escape() }
            return
        }
        super.sendEvent(event)
    }

    private func handleTextCommand(_ event: NSEvent) -> Bool {
        guard attachedSheet == nil, let canvas = editorContent?.canvas else { return false }
        if canvas.ocr?.commands?.handle(event) == true { return true }
        // Consume text commands while the overlay is still being prepared.
        return canvas.router.mode == .ocr
            && event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command
            && ["a", "c"].contains(event.charactersIgnoringModifiers?.lowercased() ?? "")
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleTextCommand(event) { return true }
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
