import AppKit

@MainActor enum DocumentWindowFactory {
    static func makeWindow(image: CGImage) -> EditorWindow {
        let size = NSSize(width: image.width, height: image.height)
        let frame = CGRect(
            x: 0,
            y: 0,
            width: min(768, max(240, size.width)),
            height: min(512, max(160, size.height))
        )
        let window = EditorWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "屏笺"
        window.isReleasedWhenClosed = false
        let imageView = NSImageView(frame: frame)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.image = NSImage(cgImage: image, size: size)
        imageView.setAccessibilityLabel("图像预览")
        window.contentView = imageView
        window.center()
        return window
    }
}
