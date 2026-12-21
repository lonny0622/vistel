import AppKit

@MainActor final class ScrollPreviewView: NSView {
    private let image = NSImageView()
    private let position = NSSegmentedControl(
        labels: ["全图", "头", "尾"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private var source: CGImage?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        image.imageScaling = .scaleProportionallyUpOrDown
        image.imageFrameStyle = .grayBezel
        image.setAccessibilityLabel("长截图预览")
        position.controlSize = .small
        position.target = self
        position.action = #selector(refresh)
        position.selectedSegment = 0
        position.setAccessibilityLabel("预览位置")
        addSubview(image)
        addSubview(position)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        image.frame = CGRect(x: 0, y: 25, width: bounds.width, height: bounds.height - 25)
        position.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 22)
    }

    func show(_ input: CGImage?) {
        source = input
        refresh()
    }

    @objc private func refresh() {
        guard let source else {
            image.image = nil
            return
        }
        let height = min(source.height, max(1, Int(Double(source.width) * 1.25)))
        let top = position.selectedSegment == 1 ? 0 : source.height - height
        let region = CGRect(x: 0, y: top, width: source.width, height: height)
        let displayed =
            position.selectedSegment == 0 ? source : source.cropping(to: region) ?? source
        image.image = NSImage(cgImage: displayed, size: .zero)
    }
}
