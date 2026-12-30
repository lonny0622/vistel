import AppKit
import VistelCore
import VistelMacPlatform

@MainActor final class SelectionOverlayWindow: EditorWindow {
    init(space: CaptureSpace, content: NSView) {
        let frame = ScreenCoordinateMapper.appKitRect(space.appKitFrame)
        super.init(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        title = "Vistel · 选择区域"
        animationBehavior = .none
        level = .screenSaver
        isReleasedWhenClosed = false
        isRestorable = false
        tabbingMode = .disallowed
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
