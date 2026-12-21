import Carbon
import Foundation

/// A temporary pause shortcut, active only while its owner is running.
@MainActor public final class HotkeyService {
    private var handler: EventHandlerRef?
    private var hotkey: EventHotKeyRef?
    private var identifier: UInt32?
    private var action: (@MainActor () -> Void)?

    public init() {}

    public func registerPause(_ action: @escaping @MainActor () -> Void) -> Bool {
        remove()
        let target = GetApplicationEventTarget()
        var kind = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard InstallEventHandler(target, pauseKeyPressed, 1, &kind, context, &handler) == noErr
        else { return false }
        let key = EventHotKeyID(signature: pauseSignature, id: UInt32.random(in: 1...UInt32.max))
        guard
            RegisterEventHotKey(
                UInt32(kVK_ANSI_P),
                UInt32(controlKey | optionKey),
                key,
                target,
                0,
                &hotkey
            ) == noErr
        else {
            remove()
            return false
        }
        identifier = key.id
        self.action = action
        return true
    }

    fileprivate func receive(_ value: UInt32) { if identifier == value { action?() } }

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

private let pauseSignature: OSType = 0x5350_5041

private func pauseKeyPressed(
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
        ) == noErr, key.signature == pauseSignature
    else { return OSStatus(eventNotHandledErr) }
    let service = Unmanaged<HotkeyService>.fromOpaque(context).takeUnretainedValue()
    let value = key.id
    Task { @MainActor in service.receive(value) }
    return noErr
}
