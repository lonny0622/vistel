import AppKit

@MainActor final class ScrollPreviewView: NSView {
    private let image = NSImageView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        image.imageScaling = .scaleAxesIndependently
        image.imageFrameStyle = .none
        image.frame = bounds
        image.setAccessibilityLabel("长截图预览")
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.08).cgColor
        addSubview(image)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    // A nil position follows the newest rows. Otherwise keep the same rows in view as the stitch grows.
    private var distanceFromTop: CGFloat?
    var scaledHeight: CGFloat {
        guard let size = image.image?.size, size.width > 0 else { return 0 }
        return bounds.width * size.height / size.width
    }

    func show(_ input: CGImage?) {
        image.image = input.map { NSImage(cgImage: $0, size: .zero) }
        if input == nil { distanceFromTop = nil }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let height = scaledHeight
        let overflow = height - bounds.height
        if overflow <= 0 || (distanceFromTop ?? 0) >= overflow { distanceFromTop = nil }
        let bottom = overflow <= 0 ? -overflow / 2 : (distanceFromTop ?? overflow) - overflow
        image.frame = CGRect(x: 0, y: bottom, width: bounds.width, height: height)
    }

    override func scrollWheel(with event: NSEvent) {
        let overflow = scaledHeight - bounds.height
        guard overflow > 0 else { return }
        let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 20)
        let next = max(0, (distanceFromTop ?? overflow) - delta)
        distanceFromTop = next < overflow ? next : nil
        needsLayout = true
    }
}
