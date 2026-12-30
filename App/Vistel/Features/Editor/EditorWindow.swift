import AppKit
import VistelCore

@MainActor class EditorWindow: NSWindow {
    var pinShortcut: Hotkey?
    var didClose: (() -> Void)?
    override var canBecomeKey: Bool { editorContent?.inline != nil || super.canBecomeKey }
    override var subtitle: String { didSet { editorContent?.inline?.notify(subtitle) } }
    var commands: EditorController?
    var editorContent: EditorContentView? { contentView as? EditorContentView }

    func closeEditor() {
        if let inline = editorContent?.inline { inline.onExit?() } else { performClose(nil) }
    }

    override func resignKey() {
        editorContent?.hints.cancel()
        editorContent?.canvas.ocr?.stopDrag()
        super.resignKey()
    }

    override func orderOut(_ sender: Any?) {
        editorContent?.hints.cancel()
        super.orderOut(sender)
    }

    @discardableResult override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let previous = firstResponder
        let accepted = super.makeFirstResponder(responder)
        if accepted, previous !== firstResponder, let view = editorContent {
            view.hints.focus(firstResponder, in: view)
        }
        return accepted
    }

    private func trackHints(_ event: NSEvent) {
        guard let view = editorContent else { return }
        switch event.type {
        case .mouseMoved: view.hints.pointer(event.locationInWindow, in: view)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .leftMouseDragged,
            .rightMouseDragged, .otherMouseDragged, .scrollWheel:
            view.hints.cancel()
        default: break
        }
    }

    override func sendEvent(_ event: NSEvent) {
        trackHints(event)
        if event.type == .keyDown, event.keyCode == 53, attachedSheet == nil,
            editorContent?.inline == nil, editorContent?.canvas.router.mode == .ocr
        {
            if !event.isARepeat { commands?.ocr?.escape() }
            return
        }
        if event.type == .keyDown, event.keyCode != 53, let pinShortcut, attachedSheet == nil,
            !(firstResponder is NSText), editorContent?.toolbar.isEnabled(.pin) == true,
            ShortcutRecorder.shortcut(code: UInt32(event.keyCode), flags: event.modifierFlags)
                == pinShortcut
        {
            if !event.isARepeat { commands?.perform(.pin) }
            return
        }
        if editorContent?.inline?.handle(event, in: self) == true { return }
        super.sendEvent(event)
    }

    private func handleTextCommand(_ event: NSEvent) -> Bool {
        if attachedSheet == nil, let input = firstResponder as? NSTextView {
            return editText(input, event: event)
        }
        if editorContent?.inline?.fullScreen(event, in: self) == true { return true }
        guard attachedSheet == nil, let canvas = editorContent?.canvas else { return false }
        if canvas.ocr?.commands?.handle(event) == true { return true }
        // Consume text commands while the overlay is still being prepared.
        return canvas.router.mode == .ocr
            && event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command
            && ["a", "c"].contains(event.charactersIgnoringModifiers?.lowercased() ?? "")
    }

    // The menu-bar app has no standard Edit menu to route these responder actions.
    private func editText(_ input: NSTextView, event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !input.hasMarkedText(), flags == .command || flags == [.command, .shift],
            let key = event.charactersIgnoringModifiers?.lowercased(),
            flags == .command || key == "z"
        else { return false }
        if event.isARepeat && (key == "v" || key == "x") { return true }
        switch key {
        case "a": input.selectAll(nil)
        case "v" where input.isEditable: input.paste(nil)
        case "x" where input.isEditable: input.cut(nil)
        case "z" where input.allowsUndo:
            if flags.contains(.shift) {
                input.undoManager?.redo()
            } else {
                input.undoManager?.undo()
            }
        default: return false
        }
        return true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        editorContent?.hints.cancel()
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
