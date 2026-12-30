import Carbon
import Foundation
import ScreenPinCore

/// Each owner registers one action. Only consume events for this registration.
@MainActor public final class HotkeyService {
    private nonisolated let signature = UInt32.random(in: 1...UInt32.max)
    private var handler: EventHandlerRef?
    private var hotkey: EventHotKeyRef?
    private var identifier: UInt32?
    private var action: (@MainActor () -> Void)?

    public init() {}

    public func registerPause(_ action: @escaping @MainActor () -> Void) -> Bool {
        register(
            Hotkey(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(controlKey | optionKey)),
            action: action
        )
    }

    public func register(_ shortcut: Hotkey, action: @escaping @MainActor () -> Void) -> Bool {
        remove()
        let target = GetApplicationEventTarget()
        var kind = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard InstallEventHandler(target, shortcutPressed, 1, &kind, context, &handler) == noErr
        else { return false }
        let key = EventHotKeyID(signature: signature, id: UInt32.random(in: 1...UInt32.max))
        guard
            RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, key, target, 0, &hotkey)
                == noErr
        else {
            remove()
            return false
        }
        identifier = key.id
        self.action = action
        return true
    }

    fileprivate nonisolated func receive(_ value: UInt32, signature: UInt32) -> OSStatus {
        guard signature == self.signature else { return OSStatus(eventNotHandledErr) }
        Task { @MainActor [weak self] in
            guard self?.identifier == value else { return }
            self?.action?()
        }
        return noErr
    }

    public func remove() {
        identifier = nil
        action = nil
        if let hotkey { UnregisterEventHotKey(hotkey) }
        if let handler { RemoveEventHandler(handler) }
        hotkey = nil
        handler = nil
    }

    isolated deinit { remove() }
}

private func shortcutPressed(
    _ handler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ context: UnsafeMutableRawPointer?
) -> OSStatus {
    var key = EventHotKeyID()
    guard let context, let event,
        GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &key
        ) == noErr
    else { return OSStatus(eventNotHandledErr) }
    let service = Unmanaged<HotkeyService>.fromOpaque(context).takeUnretainedValue()
    return service.receive(key.id, signature: key.signature)
}
