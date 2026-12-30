import AppKit

/// One pending hover and one non-interactive bubble per editor, shared by both rows.
@MainActor final class ToolbarHints {
    let bubble = InlineHintView(frame: .zero)
    private weak var owner: NSView?
    private var delay: Task<Void, Never>?
    private var lastGap: TimeInterval?

    func cancel() {
        delay?.cancel()
        delay = nil
        owner = nil
        lastGap = nil
        bubble.isHidden = true
        bubble.layer?.removeAllAnimations()
    }

    func pointer(_ point: CGPoint, in view: EditorContentView) {
        guard NSEvent.pressedMouseButtons == 0, view.window?.attachedSheet == nil else {
            cancel()
            return
        }
        for row in [view.toolbar as NSView, view.options] where !row.isHidden {
            let local = row.convert(point, from: nil)
            guard row.bounds.contains(local) else { continue }
            if let control = row.subviews.first(where: {
                ($0 is NSButton || $0 is NSColorWell || $0 is NSStepper) && !$0.isHidden
                    && $0.frame.contains(local)
            }) {
                request(control, in: view)
            } else if row === view.toolbar, view.toolbar.floating, local.x < 23 {
                request(row, in: view)
            } else if owner != nil {
                // Crossing the small gaps between adjacent buttons should not restart the delay.
                let showing = !bubble.isHidden
                cancel()
                if showing { lastGap = ProcessInfo.processInfo.systemUptime }
            }
            return
        }
        if owner != nil || lastGap != nil { cancel() }
    }

    func focus(_ control: NSResponder?, in view: EditorContentView) {
        cancel()
        guard let target = control as? NSView,
            target.superview === view.toolbar || target.superview === view.options
        else { return }
        request(target, in: view, keyboard: true)
    }

    private func request(_ target: NSView, in view: EditorContentView, keyboard: Bool = false) {
        guard owner !== target else { return }
        let crossing = lastGap.map { ProcessInfo.processInfo.systemUptime - $0 < 0.12 } ?? false
        lastGap = nil
        delay?.cancel()
        owner = target
        if keyboard || crossing || !bubble.isHidden {
            show(target, in: view)
            return
        }
        delay = Task { @MainActor [weak self, weak view, weak target] in
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            guard let self, let view, let target, owner === target else { return }
            show(target, in: view)
        }
    }

    private func show(_ target: NSView, in view: EditorContentView) {
        guard let window = view.window, window.isVisible, window.attachedSheet == nil,
            target.window === window, !target.isHiddenOrHasHiddenAncestor,
            !target.visibleRect.isEmpty, target.isDescendant(of: view)
        else {
            cancel()
            return
        }
        let grip = target === view.toolbar
        let name = grip ? "拖动工具栏" : target.accessibilityLabel() ?? ""
        let key = view.toolbar.shortcut(for: target) ?? view.options.shortcut(for: target)
        let size = bubble.measure(name, key: key)
        guard !name.isEmpty, view.bounds.height >= size.height + 12, view.bounds.width >= 110 else {
            cancel()
            return
        }
        let rect =
            grip ? CGRect(x: 0, y: 0, width: 23, height: target.bounds.height) : target.visibleRect
        let anchor = target.convert(rect, to: view)
        let palette = target.superview === view.options
        let other = palette ? view.toolbar as NSView : view.options
        let avoid = other.isHidden ? nil : other.frame
        if bubble.superview !== view {
            view.addSubview(bubble, positioned: .above, relativeTo: nil)
        }
        position(size, at: anchor, avoiding: avoid, in: view.bounds)
    }

    private func position(
        _ size: CGSize,
        at anchor: CGRect,
        avoiding other: CGRect?,
        in bounds: CGRect
    ) {
        let safe = bounds.insetBy(dx: 8, dy: 6)
        let width = min(safe.width, size.width)
        let x = min(max(safe.minX, (anchor.midX - width / 2).rounded()), safe.maxX - width)
        let above = CGRect(x: x, y: anchor.maxY + 6, width: width, height: size.height)
        let below = CGRect(
            x: x,
            y: anchor.minY - 6 - size.height,
            width: width,
            height: size.height
        )
        let preferBelow = other.map { $0.midY > anchor.midY } ?? false
        var candidates = preferBelow ? [below, above] : [above, below]
        if let other {
            let offset = other.midY > anchor.midY ? other.maxY + 6 : other.minY - 6 - size.height
            candidates.append(CGRect(x: x, y: offset, width: width, height: size.height))
        }
        let fits = candidates.filter { safe.contains($0) }
        guard let box = fits.first(where: { other?.intersects($0) != true }) ?? fits.first else {
            cancel()
            return
        }
        bubble.present(frame: box, anchor: anchor, below: box.midY < anchor.midY)
    }
}
