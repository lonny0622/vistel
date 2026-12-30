import AppKit
import ScreenPinCore

/// Only receives keystrokes while recording in the settings window.
@MainActor final class ShortcutRecorder: NSButton {
    private static let letters: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B",
        12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4",
        22: "6", 23: "5", 25: "9", 26: "7", 28: "8", 29: "0", 31: "O", 32: "U", 34: "I", 35: "P",
        37: "L", 38: "J", 40: "K", 45: "N", 46: "M", 49: "空格",
    ]
    private static let masks: [(NSEvent.ModifierFlags, UInt32, String)] = [
        (.control, 4096, "⌃"), (.option, 2048, "⌥"), (.shift, 512, "⇧"), (.command, 256, "⌘"),
    ]
    var onRecord: ((Hotkey?) -> Void)?
    var recordingChanged: ((Bool) -> Void)?
    var key = Hotkey.defaultCapture { didSet { if !recording { title = Self.label(key) } } }
    private var recording = false
    override var acceptsFirstResponder: Bool { true }

    static func label(_ key: Hotkey) -> String {
        let prefix = masks.filter { key.modifiers & $0.1 != 0 }.map(\.2).joined()
        let function = Hotkey.functionKeys.firstIndex(of: key.keyCode).map { "F\($0 + 1)" }
        return prefix + (function ?? letters[key.keyCode] ?? "键 \(key.keyCode)")
    }

    static func shortcut(code: UInt32, flags: NSEvent.ModifierFlags) -> Hotkey? {
        let mask = masks.filter { flags.contains($0.0) }.reduce(UInt32.zero) { $0 | $1.1 }
        guard Hotkey.functionKeys.contains(code) || (letters[code] != nil && mask & 0x1900 != 0)
        else { return nil }
        return Hotkey(keyCode: code, modifiers: mask)
    }

    @objc func beginRecording() {
        guard window?.makeFirstResponder(self) == true else { return }
        recording = true
        title = "请按快捷键…"
        recordingChanged?(true)
    }

    @objc func stopRecording() {
        guard recording else { return }
        recording = false
        title = Self.label(key)
        recordingChanged?(false)
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if recording {
            keyDown(with: event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }
        guard !event.isARepeat else { return }
        stopRecording()
        if event.keyCode != 53 {
            onRecord?(Self.shortcut(code: UInt32(event.keyCode), flags: event.modifierFlags))
        }
    }
}
