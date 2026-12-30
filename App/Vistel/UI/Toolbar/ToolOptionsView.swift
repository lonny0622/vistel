import AppKit
import VistelCore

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
    private var weights: [IconButton] = []
    private let done = IconButton("check", label: "完成")
    private let discard = IconButton("x", label: "取消", size: 15)
    private var input: TextInteraction? { (superview as? EditorContentView)?.canvas.textInput }
    private let palette = zip(
        ["红色", "黄色", "绿色", "蓝色", "白色", "黑色"],
        DesignTheme.palette.map { DesignTheme.color($0) }
    ).map { ($0, $1) }
    func useInlinePalette() {
        for index in 0..<3 {
            let weight = IconButton(frame: .zero)
            weight.imagePosition = .noImage
            weight.tag = index
            weight.target = self
            weight.action = #selector(chooseWeight(_:))
            weight.refusesFirstResponder = true
            weights.append(weight)
            addSubview(weight)
        }
        done.base = DesignTheme.blue
        done.contentTintColor = .white
        done.hover = DesignTheme.color(0x0055bf)
        for button in [done, discard] {
            button.toolTip = nil
            button.setAccessibilityHelp(button === done ? "完成输入 (↵)" : "取消输入 (Esc)")
            button.isHidden = true
            button.refusesFirstResponder = true
            button.target = self
            button.action = #selector(finishInput(_:))
            addSubview(button)
        }
        for (index, entry) in palette.enumerated() {
            let button = NSButton(title: "", target: self, action: #selector(chooseColor(_:)))
            button.isBordered = false
            button.refusesFirstResponder = true
            button.wantsLayer = true
            button.tag = index
            button.frame = CGRect(x: 11 + index * 26, y: 10, width: 18, height: 18)
            button.layer?.backgroundColor = entry.1.cgColor
            button.layer?.cornerRadius = 9
            button.layer?.borderColor = NSColor.separatorColor.cgColor
            button.layer?.borderWidth = 1
            button.setAccessibilityLabel(entry.0)
            swatches.append(button)
            addSubview(button)
        }
    }

    func shortcut(for target: NSView) -> String {
        if target === done { return "↵" }
        return target === discard ? "Esc" : ""
    }

    var preferredWidth: CGFloat {
        if router?.mode == .crop { return 172 }
        if tool == .mosaic { return 186 }
        if numbered { return 344 }
        return input == nil ? 272 : 334
    }

    @objc private func chooseColor(_ button: NSButton) {
        color.color = palette[button.tag].1
        changed()
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        color.setAccessibilityLabel("描边颜色")
        width.setAccessibilityLabel("线宽")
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
        for button in weights + [done, discard] { button.isHidden = true }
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
                let style = router.activeStroke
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
        configure("颗粒", value: Double(block), range: 4...64)
    }

    private func configure(_ title: String, value: Double, range: ClosedRange<Double>) {
        let inline = !swatches.isEmpty && tool != .mosaic
        if inline {
            color.isHidden = true
            width.frame.origin.x = 250
            for button in swatches {
                button.isHidden = false
                let selected = color.color == palette[button.tag].1
                button.layer?.borderWidth = selected ? 2 : 1
                button.layer?.borderColor = (selected ? DesignTheme.blue : DesignTheme.line).cgColor
                button.setAccessibilitySelected(selected)
            }
        }
        width.minValue = range.lowerBound
        width.maxValue = range.upperBound
        width.increment = tool == .stroke ? 0.5 : 1
        width.doubleValue = value
        width.setAccessibilityLabel(title)
        label.frame = CGRect(
            x: inline ? 162 : (color.isHidden ? 8 : 54),
            y: 6,
            width: color.isHidden && !inline ? 126 : 82,
            height: 20
        )
        label.stringValue = "\(title) \(value.formatted()) px"
        if !weights.isEmpty { configureWeights(value) }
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

extension ToolOptionsView {
    private var numbered: Bool {
        if case .number = router?.selection?.kind { return true }
        return router?.mode == .number
    }
    private var sizes: [Double] {
        if numbered { return [10, 14, 19] }
        if router?.mode == .highlighter || router?.selection?.kind.isHighlighter == true {
            return [10, 18, 30]
        }
        if tool == .text { return [16, 23, 32] }
        return tool == .mosaic ? [6, 11, 18] : [2, 4, 7]
    }
    @objc private func chooseWeight(_ button: NSButton) {
        width.doubleValue = sizes[button.tag]
        changed()
    }
    @objc private func finishInput(_ button: NSButton) {
        if button === done { _ = input?.finish() } else { input?.cancelOperation(nil) }
    }
    private func configureWeights(_ value: Double) {
        width.isHidden = true
        let active = sizes.indices.min { abs(sizes[$0] - value) < abs(sizes[$1] - value) }
        label.isHidden = !numbered && tool != .mosaic
        label.frame = CGRect(x: numbered ? 266 : 12, y: 10, width: 74, height: 18)
        label.stringValue = numbered ? "序号 \(router?.nextNumber ?? 1)" : "颗粒大小"
        label.textColor = DesignTheme.muted
        for (index, button) in weights.enumerated() {
            button.isHidden = false
            button.title = tool == .text ? "A" : "●"
            button.font = .systemFont(
                ofSize: tool == .text ? [12, 15, 18][index] : [7, 12, 17][index],
                weight: .semibold
            )
            button.frame = CGRect(
                x: (tool == .mosaic ? 83 : 171) + index * 31,
                y: 7,
                width: 24,
                height: 24
            )
            button.base = active == index ? DesignTheme.color(0x0d78ef, 0.14) : nil
            button.setAccessibilitySelected(active == index)
            let heading = numbered ? "序号大小" : width.accessibilityLabel() ?? "线宽"
            let grades = tool == .stroke && !numbered ? ["细", "中", "粗"] : ["小", "中", "大"]
            button.setAccessibilityLabel(heading + " · " + grades[index])
            button.setAccessibilityHelp(String(Int(sizes[index])) + " px")
        }
        done.isHidden = input == nil
        discard.isHidden = done.isHidden
        discard.frame = CGRect(x: 268, y: 7, width: 24, height: 24)
        done.frame = CGRect(x: 298, y: 7, width: 28, height: 24)
    }
}
