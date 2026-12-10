import AppKit
import ScreenPinCore

@MainActor enum DocumentWindowFactory {
    static func makeWindow(snapshot: DocumentSnapshot, image: CGImage) -> NSWindow {
        let size = snapshot.sourceSize
        let frame = CGRect(
            x: 0,
            y: 0,
            width: min(768, max(240, size.width)),
            height: min(512, max(160, size.height))
        )
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "屏笺"
        window.isReleasedWhenClosed = false
        let imageView = NSImageView(frame: frame)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.image = NSImage(
            cgImage: image,
            size: NSSize(width: size.width, height: size.height)
        )
        imageView.setAccessibilityLabel("图像预览")
        window.contentView = imageView
        window.center()
        return window
    }
}
