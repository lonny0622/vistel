import AppKit

@MainActor final class GuidePanel {
    private let window: GlassPanel

    init(registry: WindowRegistry) {
        window = GlassPanel(
            contentRect: .zero,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        registry.register(window, owner: .application)
    }

    func show(about: Bool, shortcut: String) {
        let size = CGSize(
            width: 454,
            height: about ? 345 : min(686, (NSScreen.main?.visibleFrame.height ?? 768) - 32)
        )
        window.setContentSize(size)
        window.title = about ? "关于屏笺" : "操作指南"
        let view = SettingsView(size: size, title: window.title)
        if about { artwork(view) } else { guide(view, key: shortcut) }
        DesignTheme.panel(window, content: view, radius: 26)
        window.center()
        NSApp.activate()
        DesignTheme.appear(window)
    }

    private func artwork(_ view: SettingsView) {
        let image = NSImageView()
        image.image = DesignTheme.artwork
        image.imageScaling = .scaleProportionallyUpOrDown
        view.place(image, frame: CGRect(x: 163, y: 68, width: 128, height: 128))
        let version =
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let texts = ["屏笺 · Snaprill", "截取屏幕，随手标注，贴在桌面。", "版本 \(version)   ·   Lucide 1.96.0"]
        for (index, text) in texts.enumerated() {
            let label = DesignTheme.label(
                text,
                size: index == 0 ? 24 : 14,
                weight: index == 0 ? .bold : .regular
            )
            label.alignment = .center
            view.place(
                label,
                frame: CGRect(x: 20, y: 206 + CGFloat(index) * 36, width: 414, height: 32)
            )
        }
    }

    private func guide(_ view: SettingsView, key: String) {
        let pairs = [
            ("开始截图", key), ("选择窗口或全屏", "单击窗口或桌面"), ("框选区域", "按住拖动"), ("荧光笔 / 序号标注", "B / N"),
            ("添加文字", "T 后单击选区"), ("文字完成 / 换行", "回车 / ⇧ 回车"), ("取消文字修改", "Esc"),
            ("移动或修改标注文字", "V 后拖动或双击"), ("识别文字", "O"), ("长截图", "S"), ("转为贴图", "I"), ("复制并保留", "⌘ C"),
            ("复制并关闭", "双击普通选区或回车"), ("缩放长图或贴图", "滚轮、捏合或 − / +"), ("移动长图或贴图", "选择工具下拖动图片"),
            ("连续缩放图片", "Control + 滚轮"), ("调节贴图不透明度", "⌘ + 滚轮"), ("全图 / 原始大小", "双击长图或贴图"),
            ("保存 PNG", "⌘ S"), ("退出截图", "Esc"),
        ]
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        view.place(scroll, frame: CGRect(x: 24, y: 70, width: 406, height: view.bounds.height - 92))
        let list = NSView(frame: CGRect(x: 0, y: 0, width: 406, height: pairs.count * 53))
        DesignTheme.surface(list, radius: 16, fill: .white.withAlphaComponent(0.71))
        for (index, pair) in pairs.reversed().enumerated() {
            let label = DesignTheme.label(pair.0, size: 15, weight: .medium)
            let value = DesignTheme.label(
                pair.1,
                size: 13,
                weight: .medium,
                color: DesignTheme.muted
            )
            value.alignment = .right
            label.frame = CGRect(x: 14, y: 16 + index * 53, width: 186, height: 22)
            value.frame = CGRect(x: 201, y: 16 + index * 53, width: 190, height: 22)
            list.addSubview(label)
            list.addSubview(value)
        }
        scroll.documentView = list
        list.scrollToVisible(CGRect(x: 0, y: list.bounds.maxY - 1, width: 1, height: 1))
    }
}
