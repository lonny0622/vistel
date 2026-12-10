import AppKit
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class SelectionOverlayWindow: NSPanel {
    init(space: CaptureSpace, content: SelectionContentView) {
        let frame = ScreenCoordinateMapper.appKitRect(space.appKitFrame)
        super.init(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        contentView = content
        setFrame(frame, display: false)
        initialFirstResponder = content
    }

    override var canBecomeKey: Bool { true }
}
