import AppKit
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class OCRViewState: NSView {
    let key: OCRSessionKey
    let size: PixelSize
    let lines: [RecognizedLine]
    private var image: CGImage?
    private(set) var native: LiveTextController?
    private(set) var map: CanvasTransform
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(input: OCRSnapshot, image: CGImage, result: LiveTextResult, canvas: CanvasView) {
        key = input.key
        size = input.image.size
        lines = result.lines
        map = canvas.transform
        self.image = image
        super.init(frame: canvas.bounds)
        canvas.installOCR(self)
        native = LiveTextController(result: result, host: self)
        update(canvas.transform)
        setAccessibilityLabel("图像文字选择")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    func update(_ transform: CanvasTransform) {
        map = transform
        frame = CGRect(origin: .zero, size: transform.documentSize)
        native?.update(imageFrame: transform.imageFrame)
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    func clear() {
        native?.clear()
        native = nil
        image = nil
        (superview as? CanvasView)?.installOCR(nil)
        removeFromSuperview()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        let tiles = map.visibleTiles(
            in: dirtyRect.intersection(visibleRect),
            size: size,
            backing: window?.backingScaleFactor ?? 1
        )
        for tile in tiles {
            autoreleasepool {
                guard let part = image.cropping(to: tile) else { return }
                NSImage(cgImage: part, size: tile.size).draw(
                    in: map.analysisFrame(tile, size: size),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1,
                    respectFlipped: true,
                    hints: nil
                )
            }
        }
    }
}
