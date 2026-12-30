import AppKit

@MainActor final class ScrollPreviewView: NSView {
    private let image = NSImageView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        image.imageScaling = .scaleProportionallyUpOrDown
        image.imageFrameStyle = .none
        image.autoresizingMask = [.width, .height]
        image.frame = bounds
        image.setAccessibilityLabel("长截图预览")
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.08).cgColor
        addSubview(image)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    func show(_ input: CGImage?) { image.image = input.map { NSImage(cgImage: $0, size: .zero) } }
}
