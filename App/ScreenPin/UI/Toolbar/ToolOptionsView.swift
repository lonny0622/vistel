import AppKit
import ScreenPinCore

@MainActor final class ToolOptionsView: NSView {
    let color = NSColorWell()
    let width = NSStepper()
    private let label = NSTextField(labelWithString: "")
    var didChange: ((StrokeStyle) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        color.setAccessibilityLabel("描边颜色")
        width.setAccessibilityLabel("线宽，单位为原图像素")
        width.minValue = 0.5
        width.maxValue = 64
        width.increment = 0.5
        width.autorepeat = false
        width.valueWraps = false
        for control in [color as NSControl, width] {
            control.target = self
            control.action = #selector(changed)
            addSubview(control)
        }
        addSubview(label)
        color.frame = CGRect(x: 10, y: 3, width: 36, height: 26)
        label.frame = CGRect(x: 54, y: 6, width: 82, height: 20)
        width.frame = CGRect(x: 136, y: 2, width: 20, height: 28)
        isHidden = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    func update(_ router: CanvasEventRouter) {
        let style = router.selection?.kind.stroke ?? router.style
        if case .shape = router.mode {
            isHidden = false
        } else {
            isHidden = router.selection == nil
        }
        if isHidden { color.deactivate() }
        let tint = style.color
        color.color = NSColor(
            srgbRed: tint.red,
            green: tint.green,
            blue: tint.blue,
            alpha: tint.alpha
        )
        width.doubleValue = style.width
        label.stringValue = "线宽 \(style.width.formatted()) px"
    }

    @objc private func changed() {
        guard let value = color.color.usingColorSpace(.sRGB) else { return }
        let tint = ColorRGBA(
            red: value.redComponent,
            green: value.greenComponent,
            blue: value.blueComponent,
            alpha: value.alphaComponent
        )
        didChange?(StrokeStyle(color: tint, width: width.doubleValue))
    }
}
