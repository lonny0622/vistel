import AppKit
import ScreenPinCore

@MainActor final class ToolOptionsView: NSView {
    let color = NSColorWell()
    let width = NSStepper()
    private let confirm = NSButton(title: "确认裁剪", target: nil, action: nil)
    private let cancel = NSButton(title: "取消", target: nil, action: nil)
    private let label = NSTextField(labelWithString: "")
    private weak var router: CanvasEventRouter?
    private enum Tool { case stroke, text, mosaic }
    private var tool: Tool = .stroke

    private var swatches: [NSButton] = []
    private let palette: [(String, NSColor)] = [
        ("红色", .systemRed), ("黄色", .systemYellow), ("绿色", .systemGreen), ("蓝色", .systemBlue),
        ("白色", .white), ("黑色", .black),
    ]
    func useInlinePalette() {
        for (index, entry) in palette.enumerated() {
            let button = NSButton(title: "", target: self, action: #selector(chooseColor(_:)))
            button.isBordered = false
            button.wantsLayer = true
            button.tag = index
            button.frame = CGRect(x: 10 + index * 25, y: 7, width: 18, height: 18)
            button.layer?.backgroundColor = entry.1.cgColor
            button.layer?.cornerRadius = 9
            button.layer?.borderColor = NSColor.separatorColor.cgColor
            button.layer?.borderWidth = 1
            button.setAccessibilityLabel(entry.0)
            button.toolTip = entry.0
            swatches.append(button)
            addSubview(button)
        }
    }

    var preferredWidth: CGFloat { swatches.first?.isHidden == false ? 280 : 172 }

    @objc private func chooseColor(_ button: NSButton) {
        color.color = palette[button.tag].1
        changed()
    }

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
        confirm.target = self
        confirm.action = #selector(confirmCrop)
        cancel.target = self
        cancel.action = #selector(cancelCrop)
        confirm.frame = CGRect(x: 2, y: 1, width: 94, height: 30)
        cancel.frame = CGRect(x: 96, y: 1, width: 64, height: 30)
        addSubview(confirm)
        addSubview(cancel)
        color.frame = CGRect(x: 10, y: 3, width: 36, height: 26)
        label.frame = CGRect(x: 54, y: 6, width: 82, height: 20)
        width.frame = CGRect(x: 136, y: 2, width: 20, height: 28)
        isHidden = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    @objc private func confirmCrop() { router?.confirmCrop() }
    @objc private func cancelCrop() { router?.select(.select) }

    func update(_ router: CanvasEventRouter) {
        self.router = router
        let kind = router.selection?.kind
        isHidden =
            kind == nil && (router.mode == .select || router.mode == .pan || router.mode == .ocr)
        for button in swatches { button.isHidden = true }
        width.frame.origin.x = 136
        let cropping = router.mode == .crop
        confirm.isHidden = !cropping
        cancel.isHidden = !cropping
        width.isHidden = cropping
        label.isHidden = cropping
        color.isHidden = cropping
        if cropping {
            color.deactivate()
            return
        }
        if isHidden {
            color.deactivate()
            return
        }
        switch kind {
        case .text(_, _, let style): showText(style)
        case .mosaic(_, let block): showMask(block)
        default:
            if router.mode == .text {
                showText(router.textStyle)
            } else if router.mode == .mosaic {
                showMask(router.blockSize)
            } else {
                tool = .stroke
                let style = kind?.stroke ?? router.style
                showColor(style.color)
                configure("线宽", value: style.width, range: 0.5...64)
            }
        }
    }

    private func showText(_ style: TextStyle) {
        tool = .text
        showColor(style.color)
        configure("字号", value: style.size, range: 8...256)
    }

    private func showMask(_ block: Int) {
        tool = .mosaic
        color.deactivate()
        color.isHidden = true
        configure("色块", value: Double(block), range: 4...64)
    }

    private func configure(_ title: String, value: Double, range: ClosedRange<Double>) {
        let inline = !swatches.isEmpty && tool != .mosaic
        if inline {
            color.isHidden = true
            width.frame.origin.x = 250
            for button in swatches {
                button.isHidden = false
                button.layer?.borderWidth = color.color == palette[button.tag].1 ? 2 : 1
            }
        }
        width.minValue = range.lowerBound
        width.maxValue = range.upperBound
        width.increment = tool == .stroke ? 0.5 : 1
        width.doubleValue = value
        width.setAccessibilityLabel(title + "，单位为原图像素")
        label.frame = CGRect(
            x: inline ? 162 : (color.isHidden ? 8 : 54),
            y: 6,
            width: color.isHidden && !inline ? 126 : 82,
            height: 20
        )
        label.stringValue = "\(title) \(value.formatted()) px"
    }

    private func showColor(_ tint: ColorRGBA) {
        color.setAccessibilityLabel(tool == .text ? "文字颜色" : "描边颜色")
        color.color = NSColor(
            srgbRed: tint.red,
            green: tint.green,
            blue: tint.blue,
            alpha: tint.alpha
        )
    }

    @objc private func changed() {
        if tool == .mosaic {
            router?.setBlockSize(width.integerValue)
            return
        }
        guard let value = color.color.usingColorSpace(.sRGB) else { return }
        let tint = ColorRGBA(
            red: value.redComponent,
            green: value.greenComponent,
            blue: value.blueComponent,
            alpha: value.alphaComponent
        )
        if tool == .text {
            router?.setTextStyle(TextStyle(color: tint, size: width.doubleValue))
        } else {
            router?.setStyle(StrokeStyle(color: tint, width: width.doubleValue))
        }
    }
}
