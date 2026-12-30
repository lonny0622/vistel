import AppKit
import VistelCore

@MainActor enum DocumentWindowFactory {
    static func makeWindow(
        image: CGImage,
        crop: PixelRect,
        pinned: Bool = false,
        selection: (SelectionOverlayWindow, InlineEditor)? = nil
    ) -> EditorWindow {
        if let (overlay, inline) = selection {
            // No suspension between replacing the frozen selection and installing its canvas.
            overlay.disableScreenUpdatesUntilFlush()
            overlay.initialFirstResponder = nil
            overlay.contentView = EditorContentView(
                frame: CGRect(origin: .zero, size: overlay.frame.size),
                image: image,
                crop: crop
            )
            inline.install(in: overlay)
            return overlay
        }
        let size = NSSize(width: image.width, height: image.height)
        let frame = CGRect(
            x: 0,
            y: 0,
            width: min(900, max(360, size.width)),
            height: min(620, max(220, size.height + 44))
        )
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let window: EditorWindow =
            pinned
            ? PinWindow(
                contentRect: frame,
                styleMask: [.borderless, .resizable, .closable],
                backing: .buffered,
                defer: false
            ) : EditorWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        window.title = "Vistel"
        window.isReleasedWhenClosed = false
        // Editor windows are transient. AppKit restoration must not retain captured documents.
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.animationBehavior = .none
        window.contentMinSize = NSSize(width: 160, height: 120)
        window.contentView = EditorContentView(frame: frame, image: image, crop: crop)
        window.center()
        return window
    }
}
