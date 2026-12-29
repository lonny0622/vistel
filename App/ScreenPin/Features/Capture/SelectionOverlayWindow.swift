import AppKit
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class SelectionOverlayWindow: NSWindow {
    init(space: CaptureSpace, content: NSView) {
        let frame = ScreenCoordinateMapper.appKitRect(space.appKitFrame)
        super.init(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        title = "屏笺 · 选择区域"
        level = .screenSaver
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        contentView = content
        setFrame(frame, display: false)
        initialFirstResponder = content
    }

    override var canBecomeKey: Bool { true }
}
