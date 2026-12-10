import AppKit

@MainActor final class EditorWindow: NSWindow {
    var commands: EditorController?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard let commands, modifiers == .command, attachedSheet == nil else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "c":
            if !event.isARepeat { commands.copyImage(nil) }
            return true
        case "s":
            if !event.isARepeat { commands.savePNG(nil) }
            return true
        default: return super.performKeyEquivalent(with: event)
        }
    }
}
