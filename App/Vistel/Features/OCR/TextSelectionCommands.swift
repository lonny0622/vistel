import AppKit
import VistelCore
import VistelMacPlatform

@MainActor final class TextSelectionCommands: NSObject {
    private weak var view: OCRViewState?
    private weak var coordinator: OCRCoordinator?

    init(view: OCRViewState, coordinator: OCRCoordinator) {
        self.view = view
        self.coordinator = coordinator
    }

    func handle(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command
        else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "a": if !event.isARepeat { selectText(nil) }
        case "c": if !event.isARepeat { copyText(nil) }
        default: return false
        }
        return true
    }

    @objc func selectText(_ sender: Any?) { view?.selectAllText() }

    @objc func copyText(_ sender: Any?) {
        guard let view, let coordinator, coordinator.view === view else { return }
        do {
            let copied = try coordinator.copySelectedText(for: view.key)
            view.window?.subtitle = copied ? "已复制文字" : "请先拖动选择文字"
        } catch { view.window?.subtitle = "复制失败，请重试" }
    }

    func updateMenu(_ menu: NSMenu) -> NSMenu {
        for item in menu.items
        where item.action == #selector(copyText(_:)) || item.action == #selector(selectText(_:))
            || item.action == #selector(NSText.copy(_:))
            || item.action == #selector(NSText.selectAll(_:)) || item.keyEquivalent == "c"
            || item.keyEquivalent == "a"
        { menu.removeItem(item) }
        menu.insertItem(
            withTitle: "复制文字",
            action: #selector(copyText(_:)),
            keyEquivalent: "c",
            at: 0
        ).target = self
        menu.insertItem(
            withTitle: "全选文字",
            action: #selector(selectText(_:)),
            keyEquivalent: "a",
            at: 1
        ).target = self
        if let editor = (view?.window as? EditorWindow)?.commands,
            menu.indexOfItem(withTitle: "复制图片") < 0
        {
            menu.addItem(.separator())
            editor.addImageActions(to: menu, closeTitle: "复制图片并关闭")
        }
        return menu
    }
}
