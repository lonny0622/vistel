import AppKit
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class HotkeyRouter {
    private var service: HotkeyService?
    private var registered: Hotkey?
    var capture: (() -> Void)?
    var recording = false

    func install(_ key: Hotkey) -> Bool {
        guard registered != key else { return true }
        let candidate = HotkeyService()
        guard
            candidate.register(
                key,
                action: { [weak self] in
                    guard let self, !recording, registered == key else { return }
                    capture?()
                }
            )
        else { return false }
        service?.remove()
        service = candidate
        registered = key
        return true
    }

    func stop() {
        service?.remove()
        registered = nil
    }
}
