import AppKit
import VistelCore

@MainActor final class MainPanelController: NSObject {
    let window: GlassPanel
    let panel: MainPanelView
    private let choices = NSMenu()
    private(set) var targetDisplay: DisplayID?
    private let hint = "单击选择窗口，拖动框选区域"

    init(registry: WindowRegistry, target: AnyObject, capture: Selector, settings: Selector) {
        let visible = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let frame = CGRect(origin: .zero, size: MainPanelView.size(visible: visible))
        panel = MainPanelView(frame: frame)
        window = GlassPanel(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "Vistel"
        DesignTheme.panel(window, content: panel, radius: 32)
        panel.launch.target = target
        panel.launch.action = capture
        panel.launch.tag = CaptureMode.rectangle.rawValue
        panel.settings.target = target
        panel.settings.action = settings
        panel.display.target = self
        panel.display.action = #selector(choose)
        panel.note.stringValue = hint
        window.center()
        registry.register(window, owner: .application)
    }

    func hide() {
        window.orderOut(nil)
        panel.note.stringValue = hint
    }
    func show() { DesignTheme.appear(window, duration: DesignTheme.slow) }

    func updateDisplays(_ spaces: [CaptureSpace]) {
        choices.removeAllItems()
        add("鼠标所在显示器", id: nil)
        if !spaces.contains(where: { $0.displayID == targetDisplay }) { targetDisplay = nil }
        for (index, space) in spaces.enumerated() {
            let size = space.pixelSize
            let prefix =
                CGDisplayIsBuiltin(space.displayID.rawValue) != 0 ? "内建显示器" : "显示器 \(index+1)"
            add("\(prefix)（\(size.width) × \(size.height)）", id: space.displayID)
        }
        updateChoice()
    }
    private func add(_ title: String, id: DisplayID?) {
        let item = choices.addItem(
            withTitle: title,
            action: #selector(selected(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.representedObject = id
    }
    private func updateChoice() {
        for item in choices.items {
            let selected = item.representedObject as? DisplayID == targetDisplay
            item.state = selected ? .on : .off
            item.image = Lucide.icon(item.title.hasPrefix("内建") ? "laptop" : "monitor", size: 16)
            if selected {
                panel.display.title = item.title
                panel.display.setAccessibilityValue(item.title)
            }
        }
    }
    @objc private func selected(_ item: NSMenuItem) {
        targetDisplay = item.representedObject as? DisplayID
        updateChoice()
    }
    @objc private func choose() {
        choices.minimumWidth = panel.display.bounds.width
        choices.popUp(positioning: nil, at: CGPoint(x: 0, y: -5), in: panel.display)
    }
    func showMessage(_ text: String) {
        panel.note.stringValue = text
        show()
    }
}
